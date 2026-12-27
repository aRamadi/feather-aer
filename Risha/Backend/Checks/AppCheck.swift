//
//  AppCheck.swift
//  Feather
//

import Foundation

/// Finds what would keep an app from installing or opening, before it's signed.
enum AppCheck {
	enum Issue: Equatable {
		case encrypted
		case needsNewerIOS(String)
		case iPadOnly
		case noSpace(needed: Int64, free: Int64)
		case certificateRevoked
		case certificateExpired
		case notInProfile
		
		var message: String {
			switch self {
			case .encrypted:
				.localized("It's still encrypted by the App Store, so it won't open. Use a decrypted copy.")
			case .needsNewerIOS(let version):
				.localized("It needs iOS %@ or later, which is newer than what this device has.", arguments: version)
			case .iPadOnly:
				.localized("It's made for iPad only.")
			case .noSpace(let needed, let free):
				.localized("Signing and installing it takes about %@, and only %@ is free.", arguments: _text(needed), _text(free))
			case .certificateRevoked:
				.localized("The certificate is revoked, so iOS won't open it.")
			case .certificateExpired:
				.localized("The certificate has expired, so iOS won't open it.")
			case .notInProfile:
				.localized("This device isn't in the certificate's profile, so iOS won't install it. Add its UDID to the profile, or use another certificate.")
			}
		}
		
		private func _text(_ size: Int64) -> String {
			ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
		}
	}
	
	/// What's known about this device.
	struct Device {
		var version: String
		var isPhone: Bool
		var free: Int64?
	}
	
	// MARK: App
	/// - Parameter minimum: The iOS version it's going to be changed to need, if it is.
	static func issues(with app: URL, isAppleTV: Bool, minimum: String?, device: Device, size: Int64) -> [Issue] {
		var issues: [Issue] = []
		let info = NSDictionary(contentsOf: app.appendingPathComponent("Info.plist"))
		
		if let name = info?["CFBundleExecutable"] as? String, isEncrypted(app.appendingPathComponent(name)) {
			issues.append(.encrypted)
		}
		if !isAppleTV {
			if
				let needed = minimum ?? info?["MinimumOSVersion"] as? String,
				device.version.compare(needed, options: .numeric) == .orderedAscending,
				!_isSame(needed, device.version)
			{
				issues.append(.needsNewerIOS(needed))
			}
			if device.isPhone, let families = info?["UIDeviceFamily"] as? [Int], !families.isEmpty, !families.contains(1) {
				issues.append(.iPadOnly)
			}
		}
		// The signed copy, and then the one that's installed.
		let needed = size * 2 + 50_000_000
		// 0 means it couldn't tell.
		if let free = device.free, free > 0, free < needed {
			issues.append(.noSpace(needed: needed, free: free))
		}
		return issues
	}
	
	/// 18 and 18.0 are the same.
	private static func _isSame(_ a: String, _ b: String) -> Bool {
		func parts(_ version: String) -> [Int] {
			var parts = version.split(separator: ".").map { Int($0) ?? 0 }
			while parts.last == 0 { parts.removeLast() }
			return parts
		}
		return parts(a) == parts(b)
	}
	
	// MARK: Device
	/// iOS doesn't tell apps which device they're on. But this one has to be in the profile Risha
	/// itself was signed with, so it can't be in another that has none of the same devices.
	/// - Parameters:
	///   - own: The devices in Risha's own profile, or `nil` if it doesn't say.
	///   - udid: This device's, if there's a pairing file.
	///   - others: Those that are known to be something else.
	///   - profile: The devices in the certificate's profile, or `nil` if it's for all.
	static func isLeftOut(own: [String]?, udid: String?, others: [String], profile: [String]?) -> Bool {
		guard let profile, !profile.isEmpty else { return false }
		let listed = Set(profile.map { $0.uppercased() })
		var possible = Set((own ?? []).map { $0.uppercased() }).subtracting(others.map { $0.uppercased() })
		if let udid = udid?.uppercased(), possible.isEmpty || possible.contains(udid) {
			// A pairing file could also be from an earlier device.
			possible = [udid]
		}
		return !possible.isEmpty && possible.isDisjoint(with: listed)
	}
	
	// MARK: Encryption
	/// Whether the code in an executable is still encrypted.
	static func isEncrypted(_ executable: URL) -> Bool {
		guard let data = try? Data(contentsOf: executable, options: .mappedIfSafe) else { return false }
		
		func number(_ offset: Int, bigEndian: Bool = false) -> Int? {
			guard offset >= 0, offset <= data.count - 4 else { return nil }
			let bytes = (0..<4).map { UInt32(data[data.startIndex + offset + $0]) }
			let value = (bigEndian ? bytes : bytes.reversed()).reduce(UInt32(0)) { $0 << 8 | $1 }
			return Int(value)
		}
		
		func isEncrypted(at start: Int) -> Bool {
			let header: Int
			switch number(start) {
			case 0xfeedfacf: header = 32
			case 0xfeedface: header = 28
			default: return false
			}
			guard let count = number(start + 16) else { return false }
			var offset = start + header
			for _ in 0..<min(count, 10_000) {
				guard let command = number(offset), let size = number(offset + 4), size >= 8 else { return false }
				// LC_ENCRYPTION_INFO and LC_ENCRYPTION_INFO_64, which say how with the last number.
				if command == 0x21 || command == 0x2c { return (number(offset + 16) ?? 0) != 0 }
				offset += size
			}
			return false
		}
		
		// One for several kinds of processor starts with a list of them.
		let kind = number(0, bigEndian: true)
		guard kind == 0xcafebabe || kind == 0xcafebabf else { return isEncrypted(at: 0) }
		let isLarge = kind == 0xcafebabf
		return (0..<min(number(4, bigEndian: true) ?? 0, 32)).contains { index in
			// The larger kind has 8 byte offsets, of which the first half is only used over 4 GB.
			let entry = 8 + index * (isLarge ? 32 : 20)
			return number(entry + (isLarge ? 12 : 8), bigEndian: true).map(isEncrypted) ?? false
		}
	}
}
