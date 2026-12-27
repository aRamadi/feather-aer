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
	/// The `application-identifier` the certificate's profile is for. Unlike its name, it's the
	/// same after renewing or importing it again, and it decides what data the app can reach.
	var certificateID: String?
	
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
	
	/// Whether it was signed with this certificate. Older records only have its name.
	func isFrom(certificateID: String?, name: String?) -> Bool {
		if let own = self.certificateID, let certificateID { return own == certificateID }
		return certificate != nil && certificate == name
	}
	
	/// Whether signing it again just repeats this.
	func isSameSetup(as other: SigningRecord) -> Bool {
		isAppleTV == other.isAppleTV
			&& name == other.name
			&& hasSameCertificate(as: other)
			&& signedIdentifier == other.signedIdentifier
			&& keychainGroups == other.keychainGroups
			&& sharedGroups == other.sharedGroups
			&& isFixed == other.isFixed
	}
	
	func hasSameCertificate(as other: SigningRecord) -> Bool {
		(certificateID == nil && other.certificateID == nil && certificate == other.certificate)
			|| isFrom(certificateID: other.certificateID, name: other.certificate)
	}
	
	/// How to sign an app's next version. Unlike a name, which another app could have too, the
	/// identifier has to match.
	/// - Parameters:
	///   - all: Newest first.
	///   - signedIdentifier: What the copy that's being updated was signed as, if it's known.
	static func best(
		in all: [SigningRecord],
		identifiers: [String],
		signedIdentifier: String?,
		isAppleTV: Bool,
		certificateID: String?,
		certificate: String?
	) -> SigningRecord? {
		func score(_ record: SigningRecord) -> Int {
			(signedIdentifier != nil && record.signedIdentifier == signedIdentifier ? 2 : 0)
				+ (record.isFrom(certificateID: certificateID, name: certificate) ? 1 : 0)
		}
		let fitting = all.filter { record in
			record.isAppleTV == isAppleTV && identifiers.contains { $0 == record.appIdentifier || $0 == record.signedIdentifier }
		}
		guard let best = fitting.map(score).max() else { return nil }
		return fitting.first { score($0) == best }
	}
	
	/// Those of each certificate together, in the order they come in.
	static func grouped(_ all: [SigningRecord]) -> [[SigningRecord]] {
		all.reduce(into: []) { groups, record in
			if let index = groups.firstIndex(where: { $0[0].hasSameCertificate(as: record) }) {
				groups[index].append(record)
			} else {
				groups.append([record])
			}
		}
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
		let kept = all
			.filter { $0.isFor(identifier: record.appIdentifier, name: record.name, isAppleTV: record.isAppleTV) }
			.flatMap(\.sharedGroups)
		SharedGroupUse.remove(
			identifier: record.appIdentifier,
			name: record.name,
			groups: record.sharedGroups.filter { !kept.contains($0) }
		)
		_store()
	}
	
	/// How an app was last signed with a certificate.
	func last(
		identifier: String?,
		name: String?,
		isAppleTV: Bool,
		certificateID: String?,
		certificate: String?
	) -> SigningRecord? {
		all.first {
			$0.isFor(identifier: identifier, name: name, isAppleTV: isAppleTV)
				&& $0.isFrom(certificateID: certificateID, name: certificate)
		}
	}
	
	/// Adds the ID to records from before it was kept.
	/// - Parameter certificates: The ID and name of each certificate.
	func fillCertificateIDs(from certificates: [(id: String, name: String)]) {
		let filled = all.map { record in
			let ids = Set(certificates.filter { $0.name == record.certificate }.map(\.id))
			guard record.certificateID == nil, ids.count == 1 else { return record }
			var record = record
			record.certificateID = ids.first
			return record
		}
		guard filled != all else { return }
		all = filled
		_store()
	}
	
	private func _store() {
		SavedSetup.keep(only: Set(all.map(\.id)))
		UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self._key)
	}
}
