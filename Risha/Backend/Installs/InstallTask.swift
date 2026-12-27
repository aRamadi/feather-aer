//
//  InstallTask.swift
//  Feather
//
//  One app being installed or archived. It's owned by `InstallManager` rather
//  than by the sheet showing it, so it carries on when that's closed.
//

import SwiftUI
import Combine
import SafariServices
import IDeviceSwift
import NimbleExtensions

@MainActor
final class InstallTask: ObservableObject, Identifiable {
	let id = UUID()
	let app: AppInfoPresentable
	let name: String
	let identifier: String
	let isSharing: Bool
	let isSelfUpdate: Bool
	/// Where it's going, if not to this device.
	let appleTV: AppleTVRecord?
	let viewModel: InstallerStatusViewModel
	
	/// Nothing is left to show, so the sheet should close.
	@Published private(set) var isFinished = false
	/// Nothing has happened for a while. It may still finish.
	@Published private(set) var isStalled = false
	/// Archiving an app isn't logged.
	let logID: UUID?
	
	private let _isIdevice: Bool
	private let _serverMethod: Int
	private let _useShareSheet: Bool
	
	private var _installer: ServerInstaller?
	private var _workDirectory: URL?
	private var _work: Task<Void, Never>?
	private var _polling: Task<Void, Never>?
	private var _promptTimeout: Task<Void, Never>?
	private var _status: AnyCancellable?
	private var _watching: Task<Void, Never>?
	private var _loggedStatus: String?
	private var _hasExplained = false
	private weak var _webview: SFSafariViewController?
	
	init(app: AppInfoPresentable, isSharing: Bool, appleTV: AppleTVRecord? = nil) {
		let defaults = UserDefaults.standard
		self.app = app
		self.name = app.name ?? .localized("Unknown")
		self.identifier = app.identifier ?? ""
		self.isSharing = isSharing
		self.appleTV = appleTV
		self._isIdevice = appleTV == nil && defaults.integer(forKey: "Feather.installationMethod") == 1
		self._serverMethod = defaults.integer(forKey: "Feather.serverMethod")
		self._useShareSheet = defaults.bool(forKey: "Feather.useShareSheetForArchiving")
		self.isSelfUpdate = appleTV == nil && !isSharing && !_isIdevice && SelfUpdate.isCurrentApp(app)
		self.viewModel = InstallerStatusViewModel(isIdevice: _isIdevice || appleTV != nil)
		self.logID = isSharing ? nil : UUID()
	}
	
	/// Whether iOS, or we, are still working on it.
	var isActive: Bool {
		switch viewModel.status {
		case .completed, .broken: false
		default: !isFinished
		}
	}
	
	/// Waiting on Apple's prompt, which doesn't tell us if it was cancelled.
	var isWaitingForPrompt: Bool {
		switch viewModel.status {
		case .ready, .sendingManifest: true
		default: false
		}
	}
	
	// MARK: Start
	func start() {
		_startLog()
		
		guard isSelfUpdate else {
			_run()
			return
		}
		
		#if targetEnvironment(macCatalyst)
		_fail(.localized("You cannot update ‘%@‘ with itself, please use an alternative tool to update it.", arguments: Bundle.main.name))
		#else
		do {
			try SelfUpdate.validate(app)
		} catch {
			_fail(String(describing: error))
			return
		}
		
		UIAlertController.showAlert(
			title: .localized("Update Risha"),
			message: .localized("This replaces the copy of Risha you're using. Tap Install when iOS asks, then keep Risha open. It closes by itself once iOS has the update, and your apps and certificates stay."),
			actions: [
				UIAlertAction(title: .localized("Update"), style: .default) { [weak self] _ in
					self?._run()
				},
				UIAlertAction(title: .localized("Cancel"), style: .cancel) { [weak self] _ in
					self?.stop()
				}
			]
		)
		#endif
	}
	
	private func _run() {
		_status = viewModel.$status.sink { [weak self] status in
			// Published before it's set, so handle it once it has been.
			DispatchQueue.main.async { self?._statusChanged(status) }
		}
		
		_watch()
		
		_work = Task { [weak self] in
			do {
				try await self?._install()
			} catch {
				guard !Task.isCancelled else { return }
				self?._fail(String(describing: error))
			}
		}
	}
	
	private func _install() async throws {
		let handler = ArchiveHandler(app: app, viewModel: viewModel)
		_workDirectory = handler.directory
		try await handler.move()
		
		// iOS downloads it from us, so there's usually no need to write a package first.
		if !isSharing, appleTV == nil, !_isIdevice {
			let package = UserDefaults.standard.bool(forKey: ServerInstaller.compatibleKey)
				? try await LivePackage(file: handler.archive())
				: try await handler.livePackage()
			try Task.checkCancellation()
			try _serve(package)
			return
		}
		
		let packageUrl = try await handler.archive()
		try Task.checkCancellation()
		
		if isSharing {
			let package = try await handler.moveToArchive(packageUrl, shouldOpen: !_useShareSheet)
			
			if _useShareSheet {
				// Let the sheet close first, as it can't present this while it does.
				Task { @MainActor in
					try? await Task.sleep(nanoseconds: 700_000_000)
					UIActivityViewController.show(activityItems: [package])
				}
			}
			stop()
		} else if let appleTV {
			try await _install(packageUrl, on: appleTV)
		} else if _isIdevice {
			let proxy = InstallationProxy(viewModel: viewModel)
			try await proxy.install(at: packageUrl, suspend: SelfUpdate.isCurrentApp(app))
		}
	}
	
	private func _serve(_ package: LivePackage) throws {
		let installer = try _makeInstaller()
		try installer.checkReady()
		installer.package = package
		
		if isSelfUpdate {
			let app = app
			installer.selfUpdate = SelfUpdateHandOff(size: package.size) {
				SelfUpdate.finish(app)
			}
		}
		
		_installer = installer
		viewModel.status = .ready
	}
	
	private func _install(_ package: URL, on appleTV: AppleTVRecord) async throws {
		viewModel.status = .connecting
		
		let logID = logID
		let size = (try? package.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
		_log("The package is \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))")
		
		let installer = AppleTVInstaller { [weak viewModel = self.viewModel] progress in
			DispatchQueue.main.async {
				if case .step(let text) = progress {
					InstallLogs.shared.add(text, to: logID)
					return
				}
				guard let viewModel, !viewModel.isCompleted else { return }
				switch progress {
				case .sending(let value):
					if case .connecting = viewModel.status { viewModel.status = .sendingPayload }
					if Int(value * 4) > Int(viewModel.uploadProgress * 4) {
						InstallLogs.shared.add("Sent \(Int(value * 100))%", to: logID)
					}
					viewModel.uploadProgress = value
				case .installing(let value):
					if case .sendingPayload = viewModel.status { viewModel.status = .installing }
					if value != viewModel.installProgress {
						InstallLogs.shared.add("The Apple TV says it's \(Int(value * 100))% done", to: logID)
					}
					viewModel.installProgress = value
				case .step:
					break
				}
			}
		}
		do {
			try await installer.install(package, on: appleTV, hostName: AppleTVStore.shared.hostName)
		} catch {
			// It carries on by itself after being stopped here.
			if isFinished, !(error is CancellationError) { _log("After it was stopped: \(error)") }
			throw error
		}
		if isFinished { _log("After it was stopped, the Apple TV said it's installed") }
		
		viewModel.installProgress = 1
		viewModel.status = .completed(.success(()))
	}
	
	/// Ports are picked at random, so with several installs one may be in use.
	private func _makeInstaller() throws -> ServerInstaller {
		for _ in 0..<4 {
			if let installer = try? ServerInstaller(app: app, viewModel: viewModel) {
				return installer
			}
		}
		return try ServerInstaller(app: app, viewModel: viewModel)
	}
	
	// MARK: Status
	private func _statusChanged(_ status: InstallerStatusViewModel.InstallerStatus) {
		guard !isFinished else { return }
		
		let label = viewModel.statusLabel
		if label != _loggedStatus {
			_loggedStatus = label
			switch status {
			case .completed: InstallLogs.shared.finish(.installed, "Installed", id: logID)
			case .broken(let error):
				InstallLogs.shared.finish(.failed, "Error: \(error)", id: logID)
				_explain("\(error)")
			default: _log("\(label)…")
			}
		}
		
		switch status {
		case .ready:
			_openPrompt()
		case .sendingPayload:
			_promptTimeout?.cancel()
			_closeWebview()
		case .installing where !_isIdevice && appleTV == nil:
			_pollProgress()
		case .completed, .broken:
			isStalled = false
			_polling?.cancel()
		default:
			break
		}
		
		InstallManager.shared.statusChanged(of: self)
	}
	
	private func _openPrompt() {
		guard !_isIdevice, let _installer else { return }
		
		if _serverMethod == 1 {
			InstallManager.shared.closePrompts(except: self)
			let webview = SFSafariViewController(url: _installer.pageEndpoint)
			webview.modalPresentationStyle = .pageSheet
			UIApplication.topViewController()?.present(webview, animated: true)
			_webview = webview
		} else if let url = URL(string: _installer.iTunesLink) {
			UIApplication.shared.open(url)
		}
		
		// Cancelling Apple's prompt looks the same as not having answered it, so
		// give up eventually rather than keep running in the background.
		_promptTimeout = Task { [weak self] in
			try? await Task.sleep(nanoseconds: 180 * 1_000_000_000)
			guard !Task.isCancelled, let self, self.isWaitingForPrompt else { return }
			self._log("Nobody answered iOS's Install prompt")
			self.stop()
		}
	}
	
	func closePrompt() {
		_closeWebview()
	}
	
	private func _closeWebview() {
		_webview?.dismiss(animated: true)
		_webview = nil
	}
	
	private func _pollProgress() {
		guard _polling == nil else { return }
		
		_polling = Task { [weak self, identifier] in
			let started = Date()
			var hasStarted = false
			
			while !Task.isCancelled {
				let progress = UIApplication.installProgress(for: identifier) ?? 0
				
				if progress > 0 {
					hasStarted = true
					self?.viewModel.installProgress = min(1, max(0, (progress - 0.6) / 0.3))
				} else if hasStarted {
					self?.viewModel.installProgress = 1
					self?.viewModel.status = .completed(.success(()))
					return
				} else if Date().timeIntervalSince(started) > 300 {
					// iOS never reported any progress, so there's nothing to show.
					self?._log("iOS never reported any progress")
					self?.stop()
					return
				}
				
				try? await Task.sleep(nanoseconds: 100_000_000)
			}
		}
	}
	
	// MARK: Log
	private func _log(_ text: String) {
		InstallLogs.shared.add(text, to: logID)
	}
	
	private func _explain(_ error: String) {
		guard !_hasExplained, let problem = InstallProblem(error: error) else { return }
		_hasExplained = true
		InstallLogs.shared.add("\(problem.title). \(problem.advice(isAppleTV: appleTV != nil))", level: .warning, to: logID)
	}
	
	private func _startLog() {
		guard let logID else { return }
		
		InstallLogs.shared.start(InstallLog(
			id: logID,
			date: Date(),
			name: name,
			identifier: identifier,
			version: app.version,
			isAppleTV: appleTV != nil,
			privateName: appleTV?.name
		))
		
		let method = appleTV != nil ? "Apple TV" : _isIdevice ? "idevice" : "server \(_serverMethod)"
		_log("Risha \(Bundle.main.version), iOS \(UIDevice.current.systemVersion), method: \(method)")
		
		guard let url = Storage.shared.getAppDirectory(for: app) else {
			_log("The app's files weren't found")
			return
		}
		Task {
			let signature = await Task.detached(priority: .userInitiated) { Self._signature(of: url) }.value
			signature.forEach { _log($0) }
		}
	}
	
	/// What the app was really signed with.
	nonisolated private static func _signature(of app: URL) -> [String] {
		guard
			let info = NSDictionary(contentsOf: app.appendingPathComponent("Info.plist")),
			let executable = info["CFBundleExecutable"] as? String,
			let data = LCGetMachOEntitlements(app.appendingPathComponent(executable).path),
			let file = try? EntitlementsFile(data: data)
		else {
			return ["Its signature couldn't be read"]
		}
		func list(_ key: String) -> String {
			let values = file.values[key] as? [String] ?? []
			return values.isEmpty ? "none" : values.joined(separator: ", ")
		}
		return [
			"Bundle ID: \(info["CFBundleIdentifier"] as? String ?? "none")",
			"Signed for: \(file.values["application-identifier"] as? String ?? "none")",
			"Shared groups: \(list(SharedGroups.key))",
			"Keychain groups: \(list(SigningRecord.keychainKey))",
			"Fix Shared App Data: \(info[SharedGroupsFix.infoKey] != nil ? "on" : "off")"
		]
	}
	
	func showLog() {
		let view = NavigationStack { InstallLogView(id: logID, isSheet: true) }
		UIApplication.topViewController()?.present(UIHostingController(rootView: view), animated: true)
	}
	
	// MARK: Stalls
	/// Neither iOS nor an Apple TV has to say that it gave up, so notice when nothing happens.
	private func _watch() {
		guard !isSharing else { return }
		
		_watching = Task { [weak self] in
			var watch = StallWatch()
			
			while !Task.isCancelled {
				guard let self, self.isActive else { return }
				
				switch watch.check(self.isWaitingForPrompt ? nil : self._progress) {
				case .none:
					break
				case .paused(let seconds):
					self._log("iOS paused Risha for \(seconds) seconds")
				case .resumed:
					self._log("It's making progress again")
				case .stalled:
					self._log("Nothing has happened for \(Int(watch.limit)) seconds")
					self._warnAboutStall(minutes: Int(watch.limit / 60))
				}
				if self.isStalled != watch.isStalled { self.isStalled = watch.isStalled }
				
				try? await Task.sleep(nanoseconds: 5_000_000_000)
			}
		}
	}
	
	private var _progress: String {
		"\(viewModel.statusLabel) \(viewModel.packageProgress) \(viewModel.uploadProgress) \(viewModel.installProgress)"
	}
	
	private func _warnAboutStall(minutes: Int) {
		// Something else is being asked, and the install shows a warning too.
		guard let top = UIApplication.topViewController(), !(top is UIAlertController) else { return }
		
		let advice: String = appleTV != nil
			? .localized("It may still finish, so check if the app is on your Apple TV. If it isn't, stop this, restart the Apple TV and try again.")
			: .localized("It may still finish, so check your Home Screen. If the app isn't there, stop this and try again.")
		
		UIAlertController.showAlert(
			title: .localized("%@ Hasn't Made Progress", arguments: name),
			message: .localized("Nothing has happened for %lld minutes.", arguments: minutes) + " " + advice,
			actions: [
				UIAlertAction(title: .localized("View Log"), style: .default) { [weak self] _ in
					// Once the alert is gone, as it can't be shown on top of it.
					DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.showLog() }
				},
				UIAlertAction(title: .localized("Stop"), style: .destructive) { [weak self] _ in
					self?.stop()
				},
				UIAlertAction(title: .localized("Keep Waiting"), style: .cancel)
			]
		)
	}
	
	// MARK: End
	private func _fail(_ message: String) {
		InstallLogs.shared.finish(.failed, "Error: \(message)", id: logID)
		_explain(message)
		viewModel.status = .broken(ServerInstallerError(description: message))
		InstallManager.shared.statusChanged(of: self)
		
		let problem = InstallProblem(error: message)
		UIAlertController.showAlertWithOk(
			title: problem.map { "\(name): \($0.title)" } ?? name,
			message: problem.map { $0.advice(isAppleTV: appleTV != nil) + "\n\n" + message } ?? message,
			action: { [weak self] in
				if self?._isIdevice == true {
					HeartbeatManager.shared.start(true)
				}
				self?.stop()
			}
		)
	}
	
	/// Ends it, and shuts down the server iOS would be installing from.
	func stop() {
		guard !isFinished else { return }
		isFinished = true
		
		InstallLogs.shared.finish(.stopped, "Stopped", id: logID)
		_watching?.cancel()
		_work?.cancel()
		_polling?.cancel()
		_promptTimeout?.cancel()
		_status = nil
		_closeWebview()
		_installer = nil
		
		if !isSharing, let directory = _workDirectory {
			try? FileManager.default.removeItem(at: directory)
		}
		
		InstallManager.shared.remove(self)
	}
}
