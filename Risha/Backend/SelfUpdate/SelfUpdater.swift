//
//  SelfUpdater.swift
//  Risha
//

import Foundation
import CoreData
import AltSourceKit

/// A version of Risha that can be installed.
struct RishaRelease: Identifiable, Equatable {
	enum Change {
		case update, reinstall, downgrade
	}
	
	let version: String
	let date: Date?
	let notes: String?
	let url: URL
	let size: Int64?
	
	var id: String { version }
	
	/// What installing it over `current` would be.
	func change(from current: String) -> Change {
		switch version.compare(current, options: .numeric) {
		case .orderedDescending: .update
		case .orderedSame: .reinstall
		case .orderedAscending: .downgrade
		}
	}
	
	/// Before 3.7.0, everything was kept under other names, which those versions still look for.
	var canReadData: Bool {
		version.compare("3.7.0", options: .numeric) != .orderedAscending
	}
	
	/// Newest first.
	static func all(in repository: ASRepository) -> [RishaRelease] {
		(repository.apps.first?.versions ?? [])
			.compactMap { version in
				version.downloadURL.map {
					RishaRelease(
						version: version.version,
						date: version.date?.date,
						notes: version.localizedDescription,
						url: $0,
						size: version.size.map(Int64.init)
					)
				}
			}
			.sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
	}
}

/// Finds new versions of Risha, then downloads and signs them.
@MainActor
final class SelfUpdater: ObservableObject {
	enum State: Equatable {
		case idle
		case downloading(Double)
		case importing
		case signing(Double)
	}
	
	enum Failure: LocalizedError {
		case unavailable
		case noCertificate
		case wrongApp
		
		var errorDescription: String? {
			switch self {
			case .unavailable:
				.localized("The list of versions couldn't be loaded. Try again later.")
			case .noCertificate:
				.localized("None of your certificates can update this copy of Risha. Import the one it was signed with, then try again.")
			case .wrongApp:
				.localized("The download isn't the version of Risha it should be, so it wasn't installed.")
			}
		}
	}
	
	static let shared = SelfUpdater()
	static let source = URL(string: "https://raw.githubusercontent.com/aRamadi/risha/refs/heads/main/source.json")!
	/// Off unless it's turned on.
	static let checksKey = "Risha.updates.checksRisha"
	static let checksAppsKey = "Risha.updates.checksApps"
	private static let _skippedKey = "Risha.updates.skipped"
	
	@Published private(set) var releases: [RishaRelease] = []
	@Published private(set) var isChecking = false
	@Published private(set) var problem: String?
	@Published private(set) var state = State.idle
	@Published private(set) var skipped = UserDefaults.standard.string(forKey: SelfUpdater._skippedKey)
	
	let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
	private var _progress: NSKeyValueObservation?
	
	var newest: RishaRelease? {
		releases.first.flatMap { $0.change(from: current) == .update ? $0 : nil }
	}
	
	/// Whether to point out that there's an update.
	var hasNews: Bool {
		newest.map { $0.version != skipped } ?? false
	}
	
	func setSkipped(_ version: String?) {
		skipped = version
		UserDefaults.standard.set(version, forKey: Self._skippedKey)
	}
	
	// MARK: Checking
	func checkOnLaunch() {
		if UserDefaults.standard.bool(forKey: Self.checksKey) {
			Task { await check() }
		}
		if UserDefaults.standard.bool(forKey: Self.checksAppsKey), Storage.shared.problem == nil {
			Task {
				let signed: [Signed] = (try? Storage.shared.context.fetch(Signed.fetchRequest())) ?? []
				let imported: [Imported] = (try? Storage.shared.context.fetch(Imported.fetchRequest())) ?? []
				await UpdateManager.shared.checkForUpdates(
					sources: Storage.shared.getSources(),
					localApps: signed.map { $0 as AppInfoPresentable } + imported.map { $0 as AppInfoPresentable }
				)
			}
		}
	}
	
	func check() async {
		guard !isChecking else { return }
		isChecking = true
		problem = nil
		defer { isChecking = false }
		
		do {
			let request = URLRequest(url: Self.source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
			let (data, response) = try await URLSession.shared.data(for: request)
			guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.unavailable }
			let found = RishaRelease.all(in: try JSONDecoder().decode(ASRepository.self, from: data))
			guard !found.isEmpty else { throw Failure.unavailable }
			releases = found
		} catch is DecodingError {
			problem = Failure.unavailable.localizedDescription
		} catch {
			problem = error.localizedDescription
		}
	}
	
	// MARK: Installing
	/// The ones that can update this copy. Those that sign it just like it is now come first,
	/// and then the selected one.
	static func certificates() -> [CertificatePair] {
		let usable = Storage.shared.getAllCertificates()
			.filter { !$0.revoked && !_isExpired($0) }
			.map { (certificate: $0, fit: SelfUpdate.fit(of: $0)) }
			.filter { $0.fit >= .allowed }
		return [SelfUpdate.Fit.same, .allowed].flatMap { fit in
			let fitting = usable.filter { $0.fit == fit }.map(\.certificate)
			return fitting.filter { $0.uuid == SelectedCertificate.id } + fitting.filter { $0.uuid != SelectedCertificate.id }
		}
	}
	
	/// Why a certificate can't update this copy, or `nil` if it can.
	static func problem(with certificate: CertificatePair) -> String? {
		if certificate.revoked { return .localized("It's revoked.") }
		if _isExpired(certificate) { return .localized("It has expired.") }
		switch SelfUpdate.fit(of: certificate) {
		case .unreadable: return .localized("Its profile, or this copy's signature, couldn't be read.")
		case .otherSigner: return .localized("It's from another team than the one that signed this copy.")
		case .otherApp: return .localized("Its profile is for another app than the one this copy was signed with.")
		case .allowed, .same: return nil
		}
	}
	
	private static func _isExpired(_ certificate: CertificatePair) -> Bool {
		(certificate.expiration ?? .distantFuture) <= Date()
	}
	
	/// Downloads and signs a version, ready to install over this one.
	func prepare(_ release: RishaRelease, certificate id: String?) async throws -> Signed? {
		guard state == .idle else { return nil }
		defer {
			state = .idle
			_progress = nil
		}
		
		let certificates = Self.certificates()
		guard let certificate = certificates.first(where: { $0.uuid == id }) ?? certificates.first else {
			throw Failure.noCertificate
		}
		
		state = .downloading(0)
		let file = try await _download(release.url)
		defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
		
		state = .importing
		let before = Set(_all(Imported.self).map(\.uuid))
		try await _wait { FR.handlePackageFile(file, completion: $0) }
		guard let imported = _all(Imported.self).first(where: { !before.contains($0.uuid) && $0.version == release.version }) else {
			throw Failure.wrongApp
		}
		// Only what's signed is needed.
		defer { Storage.shared.deleteApp(for: imported) }
		guard SelfUpdate.isRisha(imported.identifier) else { throw Failure.wrongApp }
		
		state = .signing(0)
		var options = Options.defaultOptions
		options.appIdentifier = Bundle.main.bundleIdentifier
		options.separateKeychain = SigningSetup.needsSeparateKeychain(SigningSetup.lastRecord(for: imported, certificate: certificate))
		let signedBefore = Set(_all(Signed.self).map(\.uuid))
		try await _wait { done in
			FR.signPackageFile(
				imported,
				using: options,
				icon: nil,
				certificate: certificate,
				progress: { value in
					MainActor.assumeIsolated {
						// It could arrive after it's done.
						if case .signing(let now) = self.state { self.state = .signing(max(now, value)) }
					}
				},
				completion: done
			)
		}
		return _all(Signed.self).first { !signedBefore.contains($0.uuid) && $0.identifier == Bundle.main.bundleIdentifier }
	}
	
	private func _all<T: NSManagedObject>(_ type: T.Type) -> [T] {
		let request = NSFetchRequest<T>(entityName: String(describing: type))
		return (try? Storage.shared.context.fetch(request)) ?? []
	}
	
	private func _wait(_ start: (@escaping (Error?) -> Void) -> Void) async throws {
		try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
			start { error in
				if let error {
					continuation.resume(throwing: error)
				} else {
					continuation.resume()
				}
			}
		}
	}
	
	/// - Returns: A file in a folder of its own.
	private func _download(_ url: URL) async throws -> URL {
		try await withCheckedThrowingContinuation { continuation in
			let task = URLSession.shared.downloadTask(with: url) { location, response, error in
				continuation.resume(with: Result {
					if let error { throw error }
					guard let location, (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.unavailable }
					// It's deleted as soon as this returns.
					let folder = FileManager.default.temporaryDirectory
						.appendingPathComponent("RishaUpdate-\(UUID().uuidString)", isDirectory: true)
					try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
					let file = folder.appendingPathComponent("Risha.ipa")
					try FileManager.default.moveItem(at: location, to: file)
					return file
				})
			}
			_progress = task.progress.observe(\.fractionCompleted) { progress, _ in
				let value = progress.fractionCompleted
				DispatchQueue.main.async {
					if case .downloading = self.state { self.state = .downloading(value) }
				}
			}
			task.resume()
		}
	}
}
