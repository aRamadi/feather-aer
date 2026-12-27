//
//  SelfUpdate.swift
//  Feather
//
//  Lets Feather install a new version over itself.
//

import UIKit
import CryptoKit
import NimbleExtensions

enum SelfUpdate {
	private static let _pendingKey = "Feather.selfUpdate.pending"
	
	/// Builds of Risha have one of these IDs, or one that starts with it. The second is from before 3.3.0.
	private static let _identifiers = ["com.ramadi.risha", "thewonderofyou.Feather"]
	
	/// Whether it's the ID of a build of Risha, before it's signed.
	static func isRisha(_ identifier: String?) -> Bool {
		guard let identifier else { return false }
		return _identifiers.contains { identifier.hasPrefix($0) }
	}
	
	static func isCurrentApp(_ app: AppInfoPresentable) -> Bool {
		app.identifier == Bundle.main.bundleIdentifier
	}
	
	/// iOS only updates an app in place, and keeps its data, when the new copy is
	/// from the same team. Find out before closing, rather than after.
	static func validate(_ app: AppInfoPresentable) throws {
		guard let new = Storage.shared.getAppDirectory(for: app) else {
			throw SigningFileHandlerError.appNotFound
		}
		
		guard
			let currentIdentity = _identity(of: Bundle.main.bundleURL),
			let newIdentity = _identity(of: new)
		else {
			throw ServerInstallerError(description: .localized("Risha couldn't read which certificate it or the update was signed with."))
		}
		
		guard currentIdentity == newIdentity else {
			throw ServerInstallerError(description: .localized("The update was signed by a different team than this copy of Risha, so iOS won't replace it. Sign it again with the certificate this copy was signed with."))
		}
	}
	
	/// Whether iOS would let Feather, signed with this, replace the copy in use.
	static func canSign(with certificate: CertificatePair) -> Bool {
		guard
			let current = _identity(of: Bundle.main.bundleURL),
			let identifier = Bundle.main.bundleIdentifier,
			let profile = Storage.shared.getProvisionFileDecoded(for: certificate),
			let new = _identity(of: profile),
			let allowed = profile.Entitlements?["application-identifier"]?.value as? String
		else {
			return false
		}
		return current == new && allows(identifier, prefix: new.prefix, pattern: allowed)
	}
	
	/// - Parameter pattern: What a profile is for, like `TEAM.com.example.*`.
	static func allows(_ identifier: String, prefix: String, pattern: String) -> Bool {
		let full = "\(prefix).\(identifier)"
		return pattern.hasSuffix("*") ? full.hasPrefix(pattern.dropLast()) : full == pattern
	}
	
	/// Closes Feather, so that iOS can replace it.
	@MainActor
	static func finish(_ app: AppInfoPresentable) {
		if
			let new = Storage.shared.getAppDirectory(for: app),
			let digest = _executableDigest(of: new)
		{
			UserDefaults.standard.set(digest, forKey: _pendingKey)
		}
		UIApplication.shared.suspend()
	}
	
	/// Says whether the last update worked, the next time Feather is opened.
	@MainActor
	static func reportResult() {
		guard let expected = UserDefaults.standard.string(forKey: _pendingKey) else { return }
		UserDefaults.standard.removeObject(forKey: _pendingKey)
		
		Task { @MainActor in
			let isUpdated = await Task.detached(priority: .userInitiated) {
				_executableDigest(of: Bundle.main.bundleURL) == expected
			}.value
			
			// Give the first screen time to appear.
			try? await Task.sleep(nanoseconds: 1_000_000_000)
			guard let presenter = UIApplication.topViewController() else { return }
			
			let title: String = isUpdated
				? .localized("Risha Updated")
				: .localized("Risha Wasn't Updated")
			let message: String = isUpdated
				? .localized("The new version is installed.")
				: .localized("This is still the old version. iOS may not have finished yet, so close Risha, wait a minute, and open it again. If it hasn't changed, install the update again.")
			UIAlertController.showAlertWithOk(presenter, title: title, message: message)
		}
	}
	
	private struct Identity: Equatable {
		let team: String
		let prefix: String
	}
	
	/// Read from the signature, which is always there, or else from the profile,
	/// which might not have been included.
	private static func _identity(of app: URL) -> Identity? {
		if
			let info = NSDictionary(contentsOf: app.appendingPathComponent("Info.plist")),
			let name = info["CFBundleExecutable"] as? String,
			let data = LCGetMachOEntitlements(app.appendingPathComponent(name).path),
			let entitlements = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
			let identifier = entitlements["application-identifier"] as? String,
			let prefix = identifier.split(separator: ".").first
		{
			let team = entitlements["com.apple.developer.team-identifier"] as? String
			return Identity(team: team ?? String(prefix), prefix: String(prefix))
		}
		
		return CertificateReader(app.appendingPathComponent("embedded.mobileprovision")).decoded.flatMap { _identity(of: $0) }
	}
	
	private static func _identity(of profile: Certificate) -> Identity? {
		guard
			let team = profile.TeamIdentifier.first,
			let identifier = profile.Entitlements?["application-identifier"]?.value as? String,
			let prefix = identifier.split(separator: ".").first
		else {
			return nil
		}
		return Identity(team: team, prefix: String(prefix))
	}
	
	private static func _executableDigest(of app: URL) -> String? {
		guard
			let info = NSDictionary(contentsOf: app.appendingPathComponent("Info.plist")),
			let name = info["CFBundleExecutable"] as? String,
			let data = try? Data(contentsOf: app.appendingPathComponent(name), options: .mappedIfSafe)
		else {
			return nil
		}
		return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
	}
}
