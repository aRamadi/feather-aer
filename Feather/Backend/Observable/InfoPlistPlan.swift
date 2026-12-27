//
//  InfoPlistPlan.swift
//  Feather
//

import Foundation

/// What signing changes in an app's Info.plist. The editor shows the same.
struct InfoPlistPlan {
	enum Status: Equatable {
		/// As it is in the app.
		case original
		/// From one of the other options.
		case set
		/// By hand.
		case edited
		case removed
	}
	
	/// Changing these here would break the app, or skip what goes with changing them.
	static let lockedKeys: Set<String> = ["CFBundleIdentifier", "CFBundleExecutable", "CFBundlePackageType"]
	
	let settings: [String: Any]
	let settingRemovals: Set<String>
	private(set) var changes: [String: Any]
	private(set) var removals: Set<String>
	
	init(options: Options, isAppleTV: Bool) {
		var settings: [String: Any] = [:]
		
		if options.fileSharing { settings["UISupportsDocumentBrowser"] = true }
		if options.itunesFileSharing { settings["UIFileSharingEnabled"] = true }
		if options.proMotion { settings["CADisableMinimumFrameDurationOnPhone"] = true }
		if options.gameMode { settings["GCSupportsGameMode"] = true }
		if options.ipadFullscreen { settings["UIRequiresFullScreen"] = true }
		
		if options.appAppearance != .default {
			settings["UIUserInterfaceStyle"] = options.appAppearance.rawValue
		}
		// These are iOS versions.
		if options.minimumAppRequirement != .default, !isAppleTV {
			settings["MinimumOSVersion"] = options.minimumAppRequirement.rawValue
		}
		
		if options.experiment_disableLiquidGlass { settings["UIDesignRequiresCompatibility"] = true }
		if options.experiment_supportLiquidGlass { settings["UIDesignRequiresCompatibility"] = false }
		
		if let identifier = options.appIdentifier {
			settings["CFBundleIdentifier"] = identifier
		}
		if let name = options.appName {
			settings["CFBundleDisplayName"] = name
			settings["CFBundleName"] = name
		}
		if let version = options.appVersion {
			settings["CFBundleShortVersionString"] = version
			settings["CFBundleVersion"] = version
		}
		
		self.settings = settings
		// The first would limit the app to the devices it was made for.
		self.settingRemovals = Set(["UISupportedDevices"] + (options.removeURLScheme ? ["CFBundleURLTypes"] : []))
		
		let changes = options.infoPlistChanges
			.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
		self.changes = (changes ?? [:]).filter { !Self.lockedKeys.contains($0.key) }
		self.removals = Set(options.infoPlistRemovals ?? []).subtracting(Self.lockedKeys)
	}
	
	/// Keeps what was changed by hand.
	func save(to options: inout Options) {
		options.infoPlistChanges = changes.isEmpty
			? nil
			: try? PropertyListSerialization.data(fromPropertyList: changes, format: .binary, options: 0)
		options.infoPlistRemovals = removals.isEmpty ? nil : removals.sorted()
	}
	
	// MARK: Result
	/// What's changed by hand comes last, as that's what was asked for.
	func applied(to original: [String: Any]) -> [String: Any] {
		var result = _withSettings(original)
		result.merge(changes) { $1 }
		for key in removals { result[key] = nil }
		return result
	}
	
	private func _withSettings(_ original: [String: Any]) -> [String: Any] {
		var result = original.merging(settings) { $1 }
		for key in settingRemovals { result[key] = nil }
		return result
	}
	
	func status(of key: String, in original: [String: Any]) -> Status {
		if removals.contains(key) { return .removed }
		if changes[key] != nil { return .edited }
		if settingRemovals.contains(key) { return .removed }
		if let value = settings[key] { return Self.isSame(value, original[key]) ? .original : .set }
		return .original
	}
	
	func isEdited(_ key: String) -> Bool {
		changes[key] != nil || removals.contains(key)
	}
	
	var isEdited: Bool { !changes.isEmpty || !removals.isEmpty }
	
	// MARK: Editing
	/// - Parameter value: `nil` to remove it.
	mutating func set(_ value: Any?, for key: String, in original: [String: Any]) {
		guard !Self.lockedKeys.contains(key) else { return }
		reset(key)
		let current = _withSettings(original)[key]
		guard !Self.isSame(value, current) else { return }
		if let value {
			changes[key] = value
		} else {
			removals.insert(key)
		}
	}
	
	mutating func reset(_ key: String) {
		changes[key] = nil
		removals.remove(key)
	}
	
	mutating func resetAll() {
		changes = [:]
		removals = []
	}
	
	/// After editing all of it as text.
	mutating func replace(with values: [String: Any], in original: [String: Any]) {
		let current = applied(to: original)
		for key in Set(values.keys).union(current.keys) where !Self.isSame(values[key], current[key]) {
			set(values[key], for: key, in: original)
		}
	}
	
	/// What's different, for the log.
	static func changes(from old: [String: Any], to new: [String: Any]) -> [String] {
		Set(old.keys).union(new.keys).sorted().compactMap { key in
			guard !isSame(old[key], new[key]) else { return nil }
			switch new[key] {
			case nil: return "removed \(key)"
			case let text as String where text.count <= 80: return "\(key) is now \(text)"
			// Before numbers, as `true` is one too.
			case let number as NSNumber where CFGetTypeID(number) == CFBooleanGetTypeID(): return "\(key) is now \(number.boolValue ? "on" : "off")"
			case let number as NSNumber: return "\(key) is now \(number)"
			default: return old[key] == nil ? "added \(key)" : "changed \(key)"
			}
		}
	}
	
	/// `isEqual` says that `true` is the same as 1, but iOS may not.
	static func isSame(_ first: Any?, _ second: Any?) -> Bool {
		guard let first, let second else { return first == nil && second == nil }
		guard
			let a = try? PropertyListSerialization.data(fromPropertyList: [first], format: .xml, options: 0),
			let b = try? PropertyListSerialization.data(fromPropertyList: [second], format: .xml, options: 0)
		else {
			return false
		}
		return a == b
	}
}

// MARK: - Common entries
extension InfoPlistPlan {
	static let backgroundModesKey = "UIBackgroundModes"
	
	/// What an app can ask to do while it isn't open.
	static let backgroundModes: [(id: String, name: String)] = [
		("audio", .localized("Audio & AirPlay")),
		("location", .localized("Location")),
		("voip", .localized("Calls")),
		("fetch", .localized("Background Fetch")),
		("processing", .localized("Background Processing")),
		("remote-notification", .localized("Remote Notifications")),
		("bluetooth-central", .localized("Bluetooth Devices")),
		("bluetooth-peripheral", .localized("Act as a Bluetooth Device")),
		("external-accessory", .localized("External Accessories"))
	]
	
	static var common: [(title: String, entries: [(key: String, value: Any)])] {
		[
			(.localized("Files & Links"), [
				("LSSupportsOpeningDocumentsInPlace", true),
				("LSApplicationQueriesSchemes", [String]())
			]),
			(.localized("Network"), [
				("NSAppTransportSecurity", ["NSAllowsArbitraryLoads": true]),
				("NSLocalNetworkUsageDescription", ""),
				("NSBonjourServices", [String]())
			]),
			(.localized("Privacy"), [
				("NSCameraUsageDescription", ""),
				("NSMicrophoneUsageDescription", ""),
				("NSPhotoLibraryUsageDescription", ""),
				("NSPhotoLibraryAddUsageDescription", ""),
				("NSLocationWhenInUseUsageDescription", ""),
				("NSContactsUsageDescription", ""),
				("NSBluetoothAlwaysUsageDescription", ""),
				("NSFaceIDUsageDescription", "")
			]),
			(.localized("Display"), [
				("UIStatusBarHidden", true),
				("UIViewControllerBasedStatusBarAppearance", false),
				("UISupportedInterfaceOrientations", [
					"UIInterfaceOrientationPortrait",
					"UIInterfaceOrientationLandscapeLeft",
					"UIInterfaceOrientationLandscapeRight"
				]),
				("UIDeviceFamily", [1, 2])
			])
		]
	}
}
