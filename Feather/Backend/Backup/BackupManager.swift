//
//  BackupManager.swift
//  Feather
//

import CoreData
import UIKit

/// Makes and restores backups of this copy.
@MainActor
final class BackupManager: ObservableObject {
	enum State: Equatable {
		case idle, saving(Double), opening(Double)
	}
	
	private struct Stopped: Error {}
	
	/// Read from the background, to stop.
	private final class Flag: @unchecked Sendable {
		private let _lock = NSLock()
		private var _isSet = false
		var isSet: Bool {
			get { _lock.withLock { _isSet } }
			set { _lock.withLock { _isSet = newValue } }
		}
	}
	
	@Published private(set) var state: State = .idle {
		didSet { UIApplication.shared.isIdleTimerDisabled = state != .idle }
	}
	/// The last one made, until Risha closes.
	@Published private(set) var file: URL?
	/// One that's ready to take the place of what's here.
	@Published var opened: Backup.Manifest?
	@Published var problem: String?
	
	private var _flag = Flag()
	
	private static var _version: String {
		Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
	}
	
	// MARK: Launch
	/// Before anything else is read.
	nonisolated static func restoreIfNeeded() {
		guard let identifier = Bundle.main.bundleIdentifier else { return }
		let didWork = BackupRestore().finish { settings in
			UserDefaults.standard.setPersistentDomain(settings, forName: identifier)
		}
		if let didWork { UserDefaults.standard.set(didWork, forKey: BackupRestore.resultKey) }
	}
	
	static func reportResult() {
		guard let didWork = UserDefaults.standard.object(forKey: BackupRestore.resultKey) as? Bool else { return }
		UserDefaults.standard.removeObject(forKey: BackupRestore.resultKey)
		UIAlertController.showAlertWithOk(
			title: didWork ? .localized("Backup Restored") : .localized("Backup Not Restored"),
			message: didWork
				? .localized("Everything from the backup is here. You can delete the backup file once you've checked.")
				: .localized("Something went wrong, so what was here before was put back.")
		)
	}
	
	// MARK: Saving
	func save(password: String, contents: Backup.Contents) async {
		guard state == .idle, _isFree() else { return }
		state = .saving(0)
		defer { state = .idle }
		
		do {
			// They could only be in the keychain, from before they were also kept in a file.
			for item in [LocalCAKeychain.item, AppleTVStore.item] { _ = try item.read() }
			if Storage.shared.context.hasChanges { try Storage.shared.context.save() }
			InstallLogs.shared.flush()
			InstallLogs.signing.flush()
			
			if let file { try? FileManager.default.removeItem(at: file) }
			file = nil
			
			let formatter = DateFormatter()
			formatter.locale = Locale(identifier: "en_US_POSIX")
			formatter.dateFormat = "yyyy-MM-dd HH.mm"
			let new = FileManager.default.temporaryDirectory
				.appendingPathComponent("Risha \(formatter.string(from: Date()))")
				.appendingPathExtension(Backup.fileExtension)
			let identifier = Bundle.main.bundleIdentifier ?? ""
			let settings = UserDefaults.standard.persistentDomain(forName: identifier) ?? [:]
			let model = Storage.shared.container.managedObjectModel
			let version = Self._version
			let progress = _progress { .saving($0) }
			
			try await Task.detached(priority: .userInitiated) {
				try Backup.write(
					to: new,
					password: password,
					contents: contents,
					model: model,
					settings: settings,
					version: version,
					identifier: identifier,
					progress: progress
				)
			}.value
			file = new
			share()
		} catch is Stopped {
		} catch {
			problem = error.localizedDescription
		}
	}
	
	func share() {
		guard let file else { return }
		UIActivityViewController.show(activityItems: [file])
	}
	
	// MARK: Restoring
	/// Unpacks and checks it. Nothing is changed until `replace`.
	func open(_ url: URL, password: String) async {
		guard state == .idle, _isFree() else { return }
		state = .opening(0)
		defer { state = .idle }
		
		do {
			let version = Self._version
			let progress = _progress { .opening($0) }
			opened = try await Task.detached(priority: .userInitiated) {
				try BackupRestore().unpack(url, password: password, version: version, progress: progress)
			}.value
			// The picker made a copy, which isn't needed any more.
			forget(url)
		} catch is Stopped {
			forget(url)
		} catch {
			problem = error.localizedDescription
			// To try another password without choosing it again.
			if error as? BackupFailure != .wrongPassword { forget(url) }
		}
	}
	
	func replace() {
		guard _isFree() else { return discard() }
		do {
			try BackupRestore().confirm()
			UIApplication.shared.suspendAndReopen()
		} catch {
			discard()
			problem = error.localizedDescription
		}
	}
	
	func discard() {
		opened = nil
		Task.detached(priority: .utility) { BackupRestore().discard() }
	}
	
	func stop() {
		_flag.isSet = true
	}
	
	/// Deletes the picker's copy, and never the file it was made from.
	func forget(_ url: URL) {
		let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
		guard url.resolvingSymlinksInPath().path.hasPrefix(temporary) else { return }
		try? FileManager.default.removeItem(at: url)
	}
	
	private func _isFree() -> Bool {
		guard StorageMeter().isInUse else { return true }
		problem = .localized("Wait for your downloads and installs to finish, then try again.")
		return false
	}
	
	/// Shows each percent once.
	private func _progress(_ state: @escaping @Sendable (Double) -> State) -> (Double) throws -> Void {
		let flag = Flag()
		_flag = flag
		var last = 0
		return { [weak self] value in
			if flag.isSet { throw Stopped() }
			let percent = Int(value * 100)
			guard percent > last else { return }
			last = percent
			DispatchQueue.main.async {
				// It could arrive after it's done.
				guard let self, self.state != .idle else { return }
				self.state = state(value)
			}
		}
	}
}
