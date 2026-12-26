//
//  AppleTVCheck.swift
//  Feather
//

import Foundation
import IDeviceSwift

/// Spots apps an Apple TV would refuse, or install and then quit.
enum AppleTVCheck {
	private static let _cache = NSCache<NSString, NSNumber>()
	
	static func isAppleTVApp(_ app: AppInfoPresentable) -> Bool {
		let key = app.uuid.map { "\($0)\(app.isSigned)" as NSString }
		if let key, let known = _cache.object(forKey: key) { return known.boolValue }
		
		guard
			let url = Storage.shared.getAppDirectory(for: app),
			let info = NSDictionary(contentsOf: url.appendingPathComponent("Info.plist"))
		else {
			return false
		}
		let result = isAppleTVApp(info)
		if let key { _cache.setObject(NSNumber(value: result), forKey: key) }
		return result
	}
	
	static func isAppleTVApp(_ info: NSDictionary) -> Bool {
		if let platforms = info["CFBundleSupportedPlatforms"] as? [String], !platforms.isEmpty {
			return platforms.contains("AppleTVOS")
		}
		if let platform = info["DTPlatformName"] as? String { return platform == "appletvos" }
		return (info["UIDeviceFamily"] as? [Int])?.contains(3) == true
	}
	
	static func covers(_ profile: Certificate) -> Bool {
		profile.Platform.contains { ["tvos", "appletvos"].contains($0.lowercased()) }
	}
	
	static func covers(_ certificate: CertificatePair) -> Bool {
		let key = certificate.uuid.map { "certificate \($0)" as NSString }
		if let key, let known = _cache.object(forKey: key) { return known.boolValue }
		
		guard let profile = Storage.shared.getProvisionFileDecoded(for: certificate) else { return false }
		let result = covers(profile)
		if let key { _cache.setObject(NSNumber(value: result), forKey: key) }
		return result
	}
	
	/// Why `app` probably won't open on `device`, or `nil` if it looks fine.
	static func problem(with app: AppInfoPresentable, on device: AppleTVRecord) -> String? {
		guard
			let url = Storage.shared.getAppDirectory(for: app),
			let profile = CertificateReader(url.appendingPathComponent("embedded.mobileprovision")).decoded
		else {
			return .localized("This app has no provisioning profile inside, so the Apple TV has nothing to check it against. Sign it again with an Apple TV certificate, with Remove Provisioning off.")
		}
		if profile.ExpirationDate < Date() {
			return .localized("The certificate this app was signed with has expired.")
		}
		if !covers(profile) {
			return .localized("This app was signed with a profile that isn't for tvOS. Apple TV needs one that is, so sign it again with an Apple TV certificate.")
		}
		if
			profile.ProvisionsAllDevices != true,
			profile.ProvisionedDevices?.contains(where: { $0.caseInsensitiveCompare(device.udid) == .orderedSame }) != true
		{
			return .localized("This Apple TV isn't registered in the profile this app was signed with. Add its UDID to the certificate, then sign the app again.")
		}
		return nil
	}
	
	/// The certificate to start with when signing `app`, by its place in the list,
	/// or -1 if it's an Apple TV app and none of them are for tvOS.
	static func certificateIndex(for app: AppInfoPresentable, default index: Int) -> Int {
		guard isAppleTVApp(app) else { return index }
		let covering = Storage.shared.getAllCertificates().enumerated().filter { covers($0.element) }
		if covering.contains(where: { $0.offset == index }) { return index }
		
		// Prefer one that still works.
		let usable = covering.first { !$0.element.revoked && ($0.element.expiration ?? .distantFuture) > Date() }
		return (usable ?? covering.first)?.offset ?? -1
	}
}
