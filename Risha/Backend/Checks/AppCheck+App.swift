//
//  AppCheck+App.swift
//  Feather
//

import UIKit
import IDeviceSwift
import NimbleExtensions

extension AppCheck {
	/// Everything to know before signing an app from the library.
	@MainActor
	static func issues(with app: AppInfoPresentable, options: Options, certificate: CertificatePair?) async -> [Issue] {
		guard let url = Storage.shared.getAppDirectory(for: app) else { return [] }
		let isAppleTV = AppleTVCheck.isAppleTVApp(app)
		let minimum = options.minimumAppRequirement == .default ? nil : options.minimumAppRequirement.rawValue
		let free = try? URL(fileURLWithPath: NSHomeDirectory())
			.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
			.volumeAvailableCapacityForImportantUsage
		let device = Device(
			version: UIDevice.current.systemVersion,
			isPhone: UIDevice.current.userInterfaceIdiom == .phone,
			free: free
		)
		
		var issues: [Issue] = []
		if options.signingOption == .default, let certificate {
			if certificate.revoked { issues.append(.certificateRevoked) }
			if let expiration = certificate.expiration, expiration <= Date() { issues.append(.certificateExpired) }
			if !isAppleTV, _isLeftOut(of: certificate) { issues.append(.notInProfile) }
		}
		return await Task.detached(priority: .userInitiated) {
			self.issues(with: url, isAppleTV: isAppleTV, minimum: minimum, device: device, size: StorageUsage.size(of: url))
		}.value + issues
	}
	
	@MainActor
	private static func _isLeftOut(of certificate: CertificatePair) -> Bool {
		#if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
		return false
		#else
		guard let profile = Storage.shared.getProvisionFileDecoded(for: certificate) else { return false }
		let own = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { CertificateReader($0).decoded }
		let pairing = NSDictionary(contentsOfFile: HeartbeatManager.pairingFile())
		return isLeftOut(
			own: own?.ProvisionsAllDevices == true ? nil : own?.ProvisionedDevices,
			udid: pairing?["UDID"] as? String,
			others: AppleTVStore.shared.records.map(\.udid),
			profile: profile.ProvisionsAllDevices == true ? nil : profile.ProvisionedDevices
		)
		#endif
	}
	
	/// Asks whether to sign them anyway. If there's nothing wrong, it doesn't ask.
	/// - Parameter found: Each app's name, and what was found.
	@MainActor
	static func confirm(_ found: [(name: String, issues: [Issue])]) async -> Bool {
		let found = found.filter { !$0.issues.isEmpty }
		guard let first = found.first else { return true }
		
		let messages = found.count == 1
			? first.issues.map(\.message)
			: found.prefix(6).map { "\($0.name): " + $0.issues.map(\.message).joined(separator: " ") }
				+ (found.count > 6 ? [.localized("And %lld more.", arguments: found.count - 6)] : [])
		return await UIAlertController.confirm(
			title: found.count == 1
				? .localized("%@ Might Not Work", arguments: first.name)
				: .localized("Some Apps Might Not Work"),
			message: messages.joined(separator: "\n\n"),
			action: .localized("Sign Anyway")
		)
	}
}

extension UIAlertController {
	/// Asks something, and waits for the answer.
	@MainActor
	static func confirm(title: String, message: String, action: String) async -> Bool {
		// Another question may still be open.
		while UIApplication.topViewController() == nil || UIApplication.topViewController() is UIAlertController {
			try? await Task.sleep(nanoseconds: 400_000_000)
			if Task.isCancelled { return false }
		}
		return await withCheckedContinuation { continuation in
			showAlert(title: title, message: message, actions: [
				UIAlertAction(title: action, style: .default) { _ in continuation.resume(returning: true) },
				UIAlertAction(title: .localized("Cancel"), style: .cancel) { _ in continuation.resume(returning: false) }
			])
		}
	}
}
