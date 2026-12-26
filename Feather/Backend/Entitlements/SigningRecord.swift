//
//  SigningRecord.swift
//  Feather
//

import Foundation

/// What an app was signed with, so it can be signed the same way again.
struct SigningRecord: Codable, Identifiable, Equatable {
	static let keychainKey = "keychain-access-groups"
	
	var id = UUID()
	var date: Date
	/// The app's identifier before it was signed, if it's known.
	var appIdentifier: String?
	var name: String?
	var version: String?
	var isAppleTV: Bool
	var certificate: String?
	
	var signedIdentifier: String?
	var keychainGroups: [String]
	var sharedGroups: [String]
	/// Whether Fix Shared App Data was on, and so it uses the first shared group.
	var isFixed: Bool
	
	func isFor(identifier: String?, name: String?, isAppleTV: Bool) -> Bool {
		isAppleTV == self.isAppleTV && (
			(identifier != nil && (identifier == appIdentifier || identifier == signedIdentifier))
				|| (name != nil && name == self.name)
		)
	}
	
	/// Whether signing it again just repeats this.
	func isSameSetup(as other: SigningRecord) -> Bool {
		isAppleTV == other.isAppleTV
			&& name == other.name
			&& certificate == other.certificate
			&& signedIdentifier == other.signedIdentifier
			&& keychainGroups == other.keychainGroups
			&& sharedGroups == other.sharedGroups
			&& isFixed == other.isFixed
	}
	
	func matches(_ search: String) -> Bool {
		let search = search.trimmingCharacters(in: .whitespacesAndNewlines)
		if search.isEmpty { return true }
		let texts = [name, appIdentifier, signedIdentifier, certificate].compactMap { $0 } + keychainGroups + sharedGroups
		return texts.contains { $0.localizedCaseInsensitiveContains(search) }
	}
	
	/// The entitlements to use this record's keychain groups with, or `nil` if they don't need
	/// changing or `profile` doesn't allow them.
	func entitlements(from current: EntitlementsFile, profile: EntitlementsFile) -> EntitlementsFile? {
		var file = current
		file.values[Self.keychainKey] = keychainGroups
		file = file.fitted(to: profile)
		guard
			!keychainGroups.isEmpty,
			file != current,
			let groups = file.values[Self.keychainKey],
			profile.allows(groups, for: Self.keychainKey)
		else {
			return nil
		}
		return file
	}
	
	/// Newest first, with each setup once.
	static func adding(_ record: SigningRecord, to all: [SigningRecord]) -> [SigningRecord] {
		let others = all.filter { !$0.isSameSetup(as: record) }
		return Array(([record] + others).sorted { $0.date > $1.date }.prefix(500))
	}
}

final class SigningHistory: ObservableObject {
	static let shared = SigningHistory()
	
	private static let _key = "Feather.signingHistory"
	
	/// Only changed on the main thread.
	@Published private(set) var all: [SigningRecord] = []
	
	private init() {
		if let data = UserDefaults.standard.data(forKey: Self._key) {
			all = (try? JSONDecoder().decode([SigningRecord].self, from: data)) ?? []
		}
	}
	
	func add(_ records: [SigningRecord]) {
		all = records.reduce(all) { SigningRecord.adding($1, to: $0) }
		_store()
	}
	
	func delete(_ record: SigningRecord) {
		all.removeAll { $0.id == record.id }
		if !all.contains(where: { $0.isFor(identifier: record.appIdentifier, name: record.name, isAppleTV: record.isAppleTV) }) {
			SharedGroupUse.remove(identifier: record.appIdentifier, name: record.name)
		}
		_store()
	}
	
	func last(identifier: String?, name: String?, isAppleTV: Bool) -> SigningRecord? {
		all.first { $0.isFor(identifier: identifier, name: name, isAppleTV: isAppleTV) }
	}
	
	private func _store() {
		UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self._key)
	}
}
