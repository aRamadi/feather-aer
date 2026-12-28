//
//  LocalCAKeychain.swift
//  Risha
//
//  Keeps the local root (key and certificate) out of the documents directory,
//  which is visible in the Files app.
//

import Foundation
import Security

enum LocalCAKeychain {
	static let item = PrivateItem(service: "Risha.LocalCA", account: "root", oldService: OldNames.localCA)
	private static let _lock = NSLock()
	
	/// Returns the stored root, creating it on first use.
	static func root() throws -> LocalCA.Root {
		_lock.lock()
		defer { _lock.unlock() }
		
		do {
			// Never replace the root on a read error, the user already trusts it.
			if let data = try item.read() {
				return try PropertyListDecoder().decode(LocalCA.Root.self, from: data)
			}
			let root = try LocalCA.makeRoot()
			try item.write(PropertyListEncoder().encode(root))
			return root
		} catch let failure as PrivateItem.Failure {
			throw _error(failure.status)
		}
	}
	
	private static func _error(_ status: OSStatus) -> ServerInstallerError {
		let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
		return ServerInstallerError(
			description: "Could not access the local certificate: \(message) (\(status))"
		)
	}
}
