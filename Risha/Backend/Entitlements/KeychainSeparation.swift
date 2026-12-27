//
//  KeychainSeparation.swift
//  Feather
//

import Foundation

/// Gives an app a keychain group of its own. Profiles allow any group of their team, such as
/// `TEAM.*`, and apps signed with just that all keep their passwords in the same place.
enum KeychainSeparation {
	enum Failure: LocalizedError {
		case notAllowed
		
		var errorDescription: String? {
			"Your certificate doesn't allow a separate keychain for this app. Turn off Separate Keychain to sign it."
		}
	}
	
	/// - Parameters:
	///   - current: The groups it would be signed with.
	///   - own: The ones it came with.
	///   - original: Its identifier before signing.
	///   - signed: Its identifier after, which the group is named after. That way it's the same
	///     for every update, and another for a copy with a different identifier.
	/// - Returns: `nil` if there's nothing to change, as none are for any app.
	static func groups(current: [String], own: [String], original: String?, signed: String) -> [String]? {
		guard !signed.isEmpty, let wildcard = current.first(where: { $0.hasSuffix(".*") }) else { return nil }
		let prefix = String(wildcard.dropLast())
		
		// The first is where new items go.
		var groups = [prefix + signed]
		// Some apps, such as LiveContainer, have more that are named after them.
		if let original, !original.isEmpty {
			for group in own {
				guard let dot = group.firstIndex(of: ".") else { continue }
				let name = group[group.index(after: dot)...]
				guard name.hasPrefix(original + "."), !name.contains("*") else { continue }
				let renamed = prefix + signed + String(name.dropFirst(original.count))
				if !groups.contains(renamed) { groups.append(renamed) }
			}
		}
		return groups
	}
	
	/// Whether an app that was signed as `identifier` had its own.
	static func isSeparate(_ groups: [String], identifier: String?) -> Bool {
		guard let first = groups.first, let identifier, !identifier.isEmpty else { return false }
		return first.hasSuffix("." + identifier) && !groups.contains { $0.contains("*") }
	}
}
