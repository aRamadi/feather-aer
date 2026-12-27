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
		
		guard currentIdentity.isSameSigner(as: newIdentity) else {
			throw ServerInstallerError(description: .localized("The update was signed by a different team than this copy of Risha, so iOS won't replace it. Sign it again with the certificate this copy was signed with."))
		}
	}
	
	/// How well a certificate fits the copy in use.
	enum Fit: Int, Comparable {
		case unreadable, otherSigner, otherApp, allowed, same
		
		static func < (lhs: Fit, rhs: Fit) -> Bool { lhs.rawValue < rhs.rawValue }
	}
	
	/// Whether iOS would let Risha, signed with this, replace the copy in use.
	static func fit(of certificate: CertificatePair) -> Fit {
		guard
			let current = _identity(of: Bundle.main.bundleURL),
			let identifier = Bundle.main.bundleIdentifier,
			let profile = Storage.shared.getProvisionFileDecoded(for: certificate),
			let new = _identity(of: profile),
			let allowed = profile.Entitlements?["application-identifier"]?.value as? String
		else {
			return .unreadable
		}
		guard current.isSameSigner(as: new) else { return .otherSigner }
		return fit(of: identifier, signedFor: current.application, prefix: new.prefix, pattern: allowed)
	}
	
	/// A profile for a single app can sign others too, and iOS installs them. They're still
	/// signed for the profile's app then, and that's what iOS compares when it updates one.
	/// - Parameters:
	///   - application: What the copy in use is signed for, like `TEAM.com.example.app`.
	///   - pattern: What the profile is for.
	static func fit(of identifier: String, signedFor application: String, prefix: String, pattern: String) -> Fit {
		// One for several apps gets the app's own ID when it's used.
		let new = pattern.replacingOccurrences(of: "*", with: identifier)
		if new == application || pattern == application { return .same }
		return allows(identifier, prefix: prefix, pattern: pattern) ? .allowed : .otherApp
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
	
	private struct Identity {
		let team: String
		let prefix: String
		/// The app it's signed for, which can be another one than it is.
		let application: String
		
		func isSameSigner(as other: Identity) -> Bool {
			team == other.team && prefix == other.prefix
		}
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
			return Identity(team: team ?? String(prefix), prefix: String(prefix), application: identifier)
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
		return Identity(team: team, prefix: String(prefix), application: identifier)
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
