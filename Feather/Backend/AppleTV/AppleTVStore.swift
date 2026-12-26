//
//  AppleTVStore.swift
//  Feather
//
//  The Apple TVs that have been paired. Kept in the keychain, as a pairing
//  includes a private key, and the documents directory is visible in Files.
//

import Combine
import Foundation
import Security
import UIKit
import IDeviceSwift

@MainActor
final class AppleTVStore: ObservableObject {
	static let shared = AppleTVStore()
	
	@Published private(set) var records: [AppleTVRecord] = []
	
	private static let _query: [String: Any] = [
		kSecClass as String: kSecClassGenericPassword,
		kSecAttrService as String: "Feather.AppleTV",
		kSecAttrAccount as String: "paired",
	]
	private static let _hostNameKey = "Feather.appleTV.hostName"
	
	private init() {
		records = (try? Self._read()) ?? []
	}
	
	/// What an Apple TV lists this device as. Pairing again under the same name
	/// replaces the last one, so it can't be shared with someone else's device.
	var hostName: String {
		if let name = UserDefaults.standard.string(forKey: Self._hostNameKey) { return name }
		let name = "Feather on \(UIDevice.current.model) \(UUID().uuidString.prefix(4))"
		UserDefaults.standard.set(name, forKey: Self._hostNameKey)
		return name
	}
	
	func add(_ record: AppleTVRecord) throws {
		// Read again, so that a failed read earlier can't wipe the others.
		try _write(Self._read().filter { $0.id != record.id } + [record])
	}
	
	func forget(_ record: AppleTVRecord) throws {
		try _write(Self._read().filter { $0.id != record.id })
	}
	
	private static func _read() throws -> [AppleTVRecord] {
		var query = _query
		query[kSecReturnData as String] = true
		
		var result: CFTypeRef?
		let status = SecItemCopyMatching(query as CFDictionary, &result)
		if status == errSecItemNotFound { return [] }
		guard status == errSecSuccess, let data = result as? Data else { throw _error(status) }
		return try JSONDecoder().decode([AppleTVRecord].self, from: data)
	}
	
	private func _write(_ new: [AppleTVRecord]) throws {
		let values: [String: Any] = [
			kSecValueData as String: try JSONEncoder().encode(new),
			kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
		]
		var status = SecItemUpdate(Self._query as CFDictionary, values as CFDictionary)
		if status == errSecItemNotFound {
			status = SecItemAdd(Self._query.merging(values) { $1 } as CFDictionary, nil)
		}
		guard status == errSecSuccess else { throw Self._error(status) }
		records = new
	}
	
	private static func _error(_ status: OSStatus) -> AppleTVError {
		let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
		return AppleTVError("Couldn't access the paired Apple TVs in the keychain: \(message) (\(status))")
	}
}
