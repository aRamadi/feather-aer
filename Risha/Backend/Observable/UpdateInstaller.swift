//
//  UpdateInstaller.swift
//  Risha
//

import CoreData
import UIKit
import IDeviceSwift
import NimbleExtensions

/// Downloads an app or its new version, signs it like last time, and installs it.
@MainActor
final class UpdateInstaller: ObservableObject {
	enum State: Equatable {
		case downloading(Double)
		case waiting
		case signing(Double)
	}
	
	struct Item: Identifiable, Equatable {
		let update: AppUpdate
		var state: State
		/// The download's own ID, if it's shown somewhere else too.
		var downloadID: String?
		/// Whether it was picked in a source, rather than being an update for an app in the library.
		var isNew = false
		var id: String { update.id }
	}
	
	enum Failure: LocalizedError {
		case noCertificate
		case notFound
		
		var errorDescription: String? {
			switch self {
			case .noCertificate: .localized("None of your certificates can sign this app. Import one in Settings, then try again.")
			case .notFound: .localized("The new version couldn't be found in your Library.")
			}
		}
	}
	
	static let shared = UpdateInstaller()
	/// Whether apps from a source are also signed and installed. They're only downloaded if it isn't set.
	static let installsDownloadsKey = "Risha.installsDownloads"
	
	@Published private(set) var items: [Item] = []
	/// Apps are signed one after the other, as it takes a lot of memory.
	private var _signing: Task<Void, Never>?
	
	func start(_ update: AppUpdate) {
		_start(Item(update: update, state: .downloading(0)))
	}
	
	/// Downloads an app from a source, and does the rest too if that's turned on.
	/// - Parameter id: The download's, so that its progress can be shown.
	func get(_ url: URL, id: String, name: String, from source: SourceAppProvenance?) {
		guard
			UserDefaults.standard.bool(forKey: Self.installsDownloadsKey),
			let source,
			// Settings > Updates installs that over this copy, after checking that it can.
			!SelfUpdate.isRisha(source.sourceAppIdentifier)
		else {
			_ = DownloadManager.shared.startDownload(from: url, id: id, sourceProvenance: source)
			return
		}
		let app = AppUpdate(
			id: id,
			localUUID: "",
			localVersion: nil,
			remoteVersion: source.sourceAppVersion ?? "",
			appName: name,
			bundleIdentifier: source.sourceAppIdentifier,
			downloadURL: url,
			sourceURL: source.sourceRepositoryURL,
			sourceProvenance: source
		)
		_start(Item(update: app, state: .downloading(0), downloadID: id, isNew: true))
	}
	
	private func _start(_ item: Item) {
		guard !items.contains(where: {
			// Picking it in a source while it's being updated would sign it twice.
			$0.id == item.id || (item.isNew && $0.update.downloadURL == item.update.downloadURL)
		}) else { return }
		items.append(item)
		let update = item.update
		Task {
			defer { items.removeAll { $0.id == item.id } }
			var isDownloaded = false
			do {
				try await _run(item) { isDownloaded = true }
			} catch is CancellationError {
				return
			} catch {
				let hint: String = .localized("It's in your Library, so you can sign it there.")
				UIAlertController.showAlertWithOk(
					title: item.isNew
						? .localized("%@ Wasn't Installed", arguments: update.appName)
						: .localized("%@ Wasn't Updated", arguments: update.appName),
					message: error.localizedDescription + (item.isNew && isDownloaded ? "\n\n" + hint : "")
				)
			}
		}
	}
	
	private func _set(_ state: State, for update: AppUpdate) {
		guard let index = items.firstIndex(where: { $0.id == update.id }) else { return }
		items[index].state = state
	}
	
	// MARK: Steps
	private func _run(_ item: Item, downloaded: () -> Void) async throws {
		let update = item.update
		// Before downloading something that can't be signed.
		let old = _app(update.localUUID)
		if let old, _plan(for: old, update: update, isAppleTV: AppleTVCheck.isAppleTVApp(old)).certificate == nil {
			throw Failure.noCertificate
		}
		
		let id = try await _download(item)
		guard let new = _app(id) else { throw Failure.notFound }
		downloaded()
		
		_set(.waiting, for: update)
		let last = _signing
		let signing = Task { () -> Result<Signed?, Error> in
			await last?.value
			do { return .success(try await _sign(new, old: old, update: update)) } catch { return .failure(error) }
		}
		_signing = Task { _ = await signing.value }
		guard let signed = try await signing.value.get() else { return }
		await _install(signed)
	}
	
	private func _download(_ item: Item) async throws -> String {
		let update = item.update
		let download = DownloadManager.shared.startDownload(
			from: update.downloadURL,
			id: item.downloadID ?? "RishaManualDownload_Update_\(update.localUUID)",
			sourceProvenance: update.sourceProvenance
		)
		let progress = download.$progress.combineLatest(download.$unpackageProgress)
			.receive(on: DispatchQueue.main)
			.sink { [weak self] _ in self?._set(.downloading(download.overallProgress), for: update) }
		defer { progress.cancel() }
		return try await withCheckedThrowingContinuation { continuation in
			download.onFinish.append { continuation.resume(with: $0) }
		}
	}
	
	/// - Returns: `nil` if the user chose not to.
	private func _sign(_ app: AppInfoPresentable, old: AppInfoPresentable?, update: AppUpdate) async throws -> Signed? {
		let isAppleTV = AppleTVCheck.isAppleTVApp(app)
		let plan = _plan(for: old ?? app, update: update, isAppleTV: isAppleTV)
		guard let certificate = plan.certificate else { throw Failure.noCertificate }
		
		var notes: [String] = []
		var options: Options
		var icon: UIImage?
		let saved = plan.record.flatMap { SavedSetup.load(for: $0.id, tweaks: TweakLibrary.shared.directory) }
		if let saved {
			options = saved.options
			icon = saved.icon.flatMap { UIImage(data: $0) }
			if !saved.missingTweaks.isEmpty {
				notes.append(.localized("These tweaks can't be added again, as they aren't in Saved Tweaks: %@", arguments: saved.missingTweaks.joined(separator: ", ")))
			}
		} else {
			options = SigningSetup.options(for: app, certificate: certificate, usual: OptionsManager.shared.options)
			if let record = plan.record {
				notes.append(.localized("Risha didn't keep every option when this app was last signed. It gets the same ID, shared app data and keychain, and your usual options for the rest. If it had tweaks, sign it yourself instead."))
				if plan.isSameCertificate { try SigningSetup.use(record, in: &options, certificate: certificate) }
			}
		}
		// Otherwise it'd be installed next to the copy there is.
		if let identifier = plan.record?.signedIdentifier ?? (old?.isSigned == true ? old?.identifier : nil) {
			options.appIdentifier = identifier
		}
		if !plan.isSameCertificate {
			// Those are only right for the other certificate.
			options.appEntitlementsFile = nil
			options.sharedGroup = nil
			notes.append(.localized("The certificate it was last signed with is missing, revoked or expired, so another one is used. iOS may not install that over the copy you have."))
		}
		options.signingOption = .default
		if SigningSetup.needsSeparateKeychain(plan.record) { options.separateKeychain = true }
		if options.fixSharedGroups {
			options.sharedGroup = SigningSetup.sharedGroup(
				for: app,
				options: options,
				allowed: SigningSetup.allowedGroups(options, certificate: certificate),
				uses: SigningSetup.groupUses()
			)
		}
		
		let name = app.name ?? update.appName
		if !notes.isEmpty {
			guard await UIAlertController.confirm(
				title: .localized("%@ May Be Different", arguments: name),
				message: notes.joined(separator: "\n\n"),
				action: .localized("Continue")
			) else { return nil }
		}
		let issues = await AppCheck.issues(with: app, options: options, certificate: certificate)
		guard await AppCheck.confirm([(name, issues)]) else { return nil }
		
		_set(.signing(0), for: update)
		let before = Set(_signed().map(\.uuid))
		var notice: String?
		try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
			FR.signPackageFile(
				app,
				using: options,
				icon: icon,
				certificate: certificate,
				progress: { value in
					MainActor.assumeIsolated { self._set(.signing(value), for: update) }
				},
				notice: { notice = $0 }
			) { error in
				if let error {
					continuation.resume(throwing: error)
				} else {
					continuation.resume()
				}
			}
		}
		guard let signed = _signed().first(where: { !before.contains($0.uuid) }) else { throw Failure.notFound }
		if OptionsManager.shared.options.post_deleteAppAfterSigned { Storage.shared.deleteApp(for: app) }
		if let notice { UIAlertController.showAlertWithOk(title: name, message: notice) }
		return signed
	}
	
	private func _install(_ app: Signed) async {
		var appleTV: AppleTVRecord?
		if AppleTVCheck.isAppleTVApp(app) {
			let paired = AppleTVStore.shared.records
			guard paired.count == 1 else {
				UIAlertController.showAlertWithOk(
					title: app.name,
					message: paired.isEmpty
						? .localized("It's signed and in your Library. Pair an Apple TV in Settings > Installation to install it.")
						: .localized("It's signed and in your Library. Tap Install there to choose an Apple TV.")
				)
				return
			}
			if let problem = AppleTVCheck.problem(with: app, on: paired[0]) {
				guard await UIAlertController.confirm(
					title: app.name ?? .localized("Install"),
					message: problem,
					action: .localized("Install Anyway")
				) else { return }
			}
			appleTV = paired[0]
		}
		// iOS only shows its question while Risha is open.
		while UIApplication.shared.applicationState != .active {
			try? await Task.sleep(nanoseconds: 500_000_000)
		}
		_ = InstallManager.shared.install(app, isSharing: false, appleTV: appleTV) {}
	}
	
	// MARK: Like last time
	private struct Plan {
		var certificate: CertificatePair?
		var record: SigningRecord?
		/// Whether that's the one it was signed with. Also if it never was.
		var isSameCertificate = true
	}
	
	private func _plan(for app: AppInfoPresentable, update: AppUpdate, isAppleTV: Bool) -> Plan {
		let usable = Storage.shared.getAllCertificates().filter {
			!$0.revoked && ($0.expiration ?? .distantFuture) > Date() && (isAppleTV ? AppleTVCheck.covers($0) : !AppleTVCheck.coversOnly($0))
		}
		let own = app.isSigned ? Storage.shared.getCertificate(from: app) : nil
		let record = SigningRecord.best(
			in: SigningHistory.shared.all,
			identifiers: [app.identifier, update.bundleIdentifier].compactMap { $0 },
			signedIdentifier: app.isSigned ? app.identifier : nil,
			isAppleTV: isAppleTV,
			certificateID: own.flatMap { SigningRecord.id(of: $0) },
			certificate: own.flatMap { SigningRecord.name(of: $0) }
		)
		
		if let record {
			let same = usable.filter { record.isFrom(certificateID: SigningRecord.id(of: $0), name: SigningRecord.name(of: $0)) }
			// Several can have the same ID, such as a renewed one.
			if let certificate = same.first(where: { $0 == own }) ?? same.first(where: { $0.uuid == SelectedCertificate.id }) ?? same.first {
				return Plan(certificate: certificate, record: record)
			}
		} else if let own, usable.contains(own) {
			return Plan(certificate: own)
		}
		let other = usable.first { $0.uuid == SelectedCertificate.id } ?? usable.first
		return Plan(certificate: other, record: record, isSameCertificate: record == nil && own == nil)
	}
	
	// MARK: Library
	private func _app(_ uuid: String) -> AppInfoPresentable? {
		let imported: [Imported] = (try? Storage.shared.context.fetch(Imported.fetchRequest())) ?? []
		return _signed().first { $0.uuid == uuid } ?? imported.first { $0.uuid == uuid }
	}
	
	private func _signed() -> [Signed] {
		(try? Storage.shared.context.fetch(Signed.fetchRequest())) ?? []
	}
}
