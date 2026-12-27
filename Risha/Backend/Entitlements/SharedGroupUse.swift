//
//  SharedGroupUse.swift
//  Feather
//

import Foundation

/// Which app was signed to use one of a certificate's app groups, so that another app isn't
/// given the same one and their data doesn't mix.
struct SharedGroupUse: Codable, Equatable {
	/// The app's own identifier, before it was signed.
	let identifier: String?
	let name: String?
	let group: String
	
	private static let _key = "Feather.sharedGroupUses"
	
	static var saved: [SharedGroupUse] {
		UserDefaults.standard.data(forKey: _key)
			.flatMap { try? JSONDecoder().decode([SharedGroupUse].self, from: $0) } ?? []
	}
	
	/// - Parameter allowed: The certificate's groups. What the app uses with other certificates
	///   is kept, as those have groups of their own.
	func save(replacing allowed: [String]) {
		let others = Self.saved.filter {
			!($0.isFor(identifier: identifier, name: name) && ($0.group == group || allowed.contains($0.group)))
		}
		if let data = try? JSONEncoder().encode(others + [self]) {
			UserDefaults.standard.set(data, forKey: Self._key)
		}
	}
	
	static func remove(identifier: String?, name: String?, groups: [String]) {
		let others = saved.filter { !($0.isFor(identifier: identifier, name: name) && groups.contains($0.group)) }
		UserDefaults.standard.set(try? JSONEncoder().encode(others), forKey: _key)
	}
	
	/// What a signed app uses, if its shared data was fixed.
	init?(signed app: URL) {
		guard
			let info = NSDictionary(contentsOf: app.appendingPathComponent("Info.plist")),
			let group = (info[SharedGroupsFix.infoKey] as? [String])?.first
		else {
			return nil
		}
		self.init(
			identifier: nil,
			name: info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String,
			group: group
		)
	}
	
	init(identifier: String?, name: String?, group: String) {
		self.identifier = identifier
		self.name = name
		self.group = group
	}
	
	func isFor(identifier: String?, name: String?) -> Bool {
		(identifier != nil && identifier == self.identifier) || (name != nil && name == self.name)
	}
	
	/// The group an app should use: what it had last time, as its data is there, or else one
	/// that no other app has.
	static func group(
		for identifier: String?,
		name: String?,
		allowed: [String],
		uses: [SharedGroupUse]
	) -> String? {
		let own = uses.last { $0.isFor(identifier: identifier, name: name) && allowed.contains($0.group) }
		return own?.group
			?? allowed.first { group in !uses.contains { $0.group == group } }
			?? allowed.first
	}
	
	/// An identifier that starts with the certificate's, and is the same every time for an app.
	static func uniqueIdentifier(for identifier: String?, certificate: String?) -> String? {
		guard let identifier, let certificate, !identifier.isEmpty, identifier != certificate else { return nil }
		if identifier.hasPrefix(certificate + ".") { return identifier }
		return certificate + "." + identifier.replacingOccurrences(of: ".", with: "-")
	}
}
