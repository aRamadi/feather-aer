//
//  LocalCAKeychain.swift
//  Feather
//
//  Keeps the local root (key and certificate) in the keychain, rather than in
//  the documents directory, which is visible in the Files app.
//

import Foundation
import Security

enum LocalCAKeychain {
	private static let _query: [String: Any] = [
		kSecClass as String: kSecClassGenericPassword,
		kSecAttrService as String: "Feather.LocalCA",
		kSecAttrAccount as String: "root",
	]
	
	/// Returns the stored root, creating it on first use.
	static func root() throws -> LocalCA.Root {
		var query = _query
		query[kSecReturnData as String] = true
		
		var result: CFTypeRef?
		let status = SecItemCopyMatching(query as CFDictionary, &result)
		
		switch status {
		case errSecSuccess:
			guard let data = result as? Data else {
				throw _error(errSecDecode)
			}
			return try PropertyListDecoder().decode(LocalCA.Root.self, from: data)
		case errSecItemNotFound:
			let root = try LocalCA.makeRoot()
			var item = _query
			item[kSecValueData as String] = try PropertyListEncoder().encode(root)
			item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
			
			let addStatus = SecItemAdd(item as CFDictionary, nil)
			guard addStatus == errSecSuccess else {
				throw _error(addStatus)
			}
			return root
		default:
			// Never replace the root on a read error, the user already trusts it.
			throw _error(status)
		}
	}
	
	private static func _error(_ status: OSStatus) -> ServerInstallerError {
		let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
		return ServerInstallerError(
			description: "Could not access the local certificate in the keychain: \(message) (\(status))"
		)
	}
}
