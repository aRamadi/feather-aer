//
//  PrivateItem.swift
//  Risha
//

import Foundation
import Security

/// Something private kept both in the app's own files and in the keychain.
///
/// iOS picks which keychain items an app can see by how it was signed, so signing
/// an update another way can hide them. The files stay through an update. They're
/// in Application Support, which the Files app doesn't show.
struct PrivateItem {
	struct Failure: Error {
		let status: OSStatus
	}
	
	let service: String
	let account: String
	/// What it was saved as before.
	var oldService: String?
	var directory = URL.applicationSupportDirectory.appendingPathComponent("Private")
	
	private var _file: URL { directory.appendingPathComponent(service) }
	
	private var _query: [String: Any] {
		[
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: service,
			kSecAttrAccount as String: account,
		]
	}
	
	/// The saved data, or `nil` if there isn't any. Throws if there may be some that
	/// can't be read right now, so that it isn't mistaken for there being none.
	func read() throws -> Data? {
		let old = oldService.map { PrivateItem(service: $0, account: account, directory: directory) }
		if let data = try _read() {
			old?._delete()
			return data
		}
		guard let old, let data = try old.read() else { return nil }
		// Only once it's saved again.
		if (try? write(data)) != nil { old._delete() }
		return data
	}
	
	private func _read() throws -> Data? {
		// The file comes first, as a keychain item from an earlier signing can be old.
		if let data = try? Data(contentsOf: _file) {
			if (try? _readKeychain()) != data { try? _writeKeychain(data) }
			return data
		}
		
		if let data = try _readKeychain() {
			try? _writeFile(data)
			return data
		}
		
		guard !FileManager.default.fileExists(atPath: _file.path) else {
			throw Failure(status: errSecInteractionNotAllowed)
		}
		return nil
	}
	
	/// Saves to both. One of them is enough, as either can be read back.
	func write(_ data: Data) throws {
		do {
			try _writeFile(data)
			try? _writeKeychain(data)
		} catch {
			// An older file would be read instead of the keychain.
			if FileManager.default.fileExists(atPath: _file.path) {
				try FileManager.default.removeItem(at: _file)
			}
			try _writeKeychain(data)
		}
	}
	
	private func _delete() {
		try? FileManager.default.removeItem(at: _file)
		SecItemDelete(_query as CFDictionary)
	}
	
	// MARK: File
	private func _writeFile(_ data: Data) throws {
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		try data.write(to: _file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
		
		// Like the keychain item, this is only for this device.
		var file = _file
		var values = URLResourceValues()
		values.isExcludedFromBackup = true
		try? file.setResourceValues(values)
	}
	
	// MARK: Keychain
	private func _readKeychain() throws -> Data? {
		var query = _query
		query[kSecReturnData as String] = true
		
		var result: CFTypeRef?
		let status = SecItemCopyMatching(query as CFDictionary, &result)
		if status == errSecItemNotFound { return nil }
		guard status == errSecSuccess else { throw Failure(status: status) }
		guard let data = result as? Data else { throw Failure(status: errSecDecode) }
		return data
	}
	
	private func _writeKeychain(_ data: Data) throws {
		let values: [String: Any] = [
			kSecValueData as String: data,
			kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
		]
		var status = SecItemUpdate(_query as CFDictionary, values as CFDictionary)
		if status == errSecItemNotFound {
			status = SecItemAdd(_query.merging(values) { $1 } as CFDictionary, nil)
		}
		guard status == errSecSuccess else { throw Failure(status: status) }
	}
}
