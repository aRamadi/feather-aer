//
//  EntitlementsFile.swift
//  Feather
//

import Foundation

/// The entitlements an app is signed with.
struct EntitlementsFile: Equatable {
	enum Failure: LocalizedError {
		case unreadable(String?)
		
		var errorDescription: String? {
			switch self {
			case .unreadable(let reason): reason ?? "This isn't a valid entitlements file."
			}
		}
	}
	
	/// These say which app and team it is, so they always have to come from the certificate.
	static let identityKeys = ["application-identifier", "com.apple.developer.team-identifier"]
	
	var values: [String: Any]
	
	static func == (lhs: Self, rhs: Self) -> Bool {
		NSDictionary(dictionary: lhs.values).isEqual(to: rhs.values)
	}
	
	// MARK: Reading and writing
	init(_ values: [String: Any]) {
		self.values = values
	}
	
	init(data: Data) throws {
		do {
			guard let values = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
				throw Failure.unreadable(nil)
			}
			self.values = values
		} catch let error as Failure {
			throw error
		} catch {
			throw Failure.unreadable((error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String)
		}
	}
	
	/// What a provisioning profile allows.
	init?(profile data: Data) {
		guard
			let start = data.range(of: Data("<?xml".utf8)),
			let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
			let profile = try? Self(data: data.subdata(in: start.lowerBound..<end.upperBound)),
			let values = profile.values["Entitlements"] as? [String: Any]
		else {
			return nil
		}
		self.values = values
	}
	
	func xml() throws -> Data {
		try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
	}
	
	// MARK: Matching a certificate
	/// The part before the first dot of its identifier, which names the team.
	private var _team: String? {
		(values["application-identifier"] as? String)?.split(separator: ".").first.map(String.init)
			?? values["com.apple.developer.team-identifier"] as? String
	}
	
	/// The same entitlements for the team and app `profile` is for.
	func fitted(to profile: EntitlementsFile) -> EntitlementsFile {
		var result = self
		if let old = _team, let new = profile._team, old != new {
			result.values = values.mapValues { Self._replacing(old + ".", with: new + ".", in: $0) }
		}
		for key in Self.identityKeys {
			result.values[key] = profile.values[key]
		}
		return result
	}
	
	private static func _replacing(_ old: String, with new: String, in value: Any) -> Any {
		switch value {
		case let text as String: text.hasPrefix(old) ? new + text.dropFirst(old.count) : text
		case let list as [Any]: list.map { _replacing(old, with: new, in: $0) }
		case let values as [String: Any]: values.mapValues { _replacing(old, with: new, in: $0) }
		default: value
		}
	}
	
	/// The ones `profile` doesn't allow. An app with any of these won't install.
	func refused(by profile: EntitlementsFile) -> [String] {
		values.keys.filter { !Self._allows(profile.values[$0], values[$0]!) }.sorted()
	}
	
	/// Leaves out what `profile` doesn't allow, keeping the allowed parts of lists.
	func removingRefused(by profile: EntitlementsFile) -> EntitlementsFile {
		var result = self
		for key in refused(by: profile) {
			let kept = (values[key] as? [Any])?.filter { Self._allows(profile.values[key], $0) } ?? []
			result.values[key] = kept.isEmpty ? nil : kept
		}
		return result
	}
	
	func allows(_ value: Any, for key: String) -> Bool {
		Self._allows(values[key], value)
	}
	
	private static func _allows(_ allowed: Any?, _ value: Any) -> Bool {
		guard let allowed else { return false }
		
		if let list = value as? [Any] {
			return list.allSatisfy { _allows(allowed, $0) }
		}
		if let list = allowed as? [Any] {
			return list.contains { _allows($0, value) }
		}
		if let allowed = allowed as? String, let value = value as? String {
			return allowed.hasSuffix("*") ? value.hasPrefix(allowed.dropLast()) : value == allowed
		}
		if isSwitch(allowed), isSwitch(value) {
			// Something that's allowed can still be off.
			return allowed as? Bool == true || value as? Bool == false
		}
		return (allowed as AnyObject).isEqual(value)
	}
	
	/// `as? Bool` also accepts the numbers 0 and 1.
	static func isSwitch(_ value: Any) -> Bool {
		CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID()
	}
}
