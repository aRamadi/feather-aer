//
//  AppleTVTunnel.swift
//  IDeviceKit
//

import Foundation
import IDevice

/// A connection to a paired Apple TV. It runs inside the app, so it needs neither
/// a VPN nor any special entitlement. Only use it from one thread at a time.
final class AppleTVTunnel {
	private(set) var adapter: OpaquePointer?
	private(set) var handshake: OpaquePointer?
	
	init(to service: AppleTVService, record: AppleTVRecord, hostName: String) throws {
		var lastError: Error = AppleTVError("It didn't give an address to connect to.")
		
		for address in service.addresses {
			var file: OpaquePointer?
			try record.pairing.withUnsafeBytes {
				try Self.check(rp_pairing_file_from_bytes($0.bindMemory(to: UInt8.self).baseAddress, UInt($0.count), &file))
			}
			defer { rp_pairing_file_free(file) }
			
			// Only called when it doesn't know us, in which case idevice tries to
			// pair again. That has to be done by the user, so let it fail.
			var isUnknown = false
			do {
				try withUnsafeMutablePointer(to: &isUnknown) { isUnknown in
					try Self.withAddress(address) { pointer, length in
						try Self.check(tunnel_create_rppairing(
							pointer, length, hostName, file,
							{ context in
								context?.assumingMemoryBound(to: Bool.self).pointee = true
								return nil
							},
							isUnknown,
							&adapter, &handshake
						))
					}
				}
				return
			} catch {
				if isUnknown {
					throw AppleTVError("\(record.name) no longer recognises this device. Forget it in Feather, then pair it again.")
				}
				lastError = error
			}
		}
		throw AppleTVError("Couldn't connect to \(record.name). Check that it's awake, then try again. (\(lastError.localizedDescription))")
	}
	
	deinit {
		if let handshake { rsd_handshake_free(handshake) }
		if let adapter { adapter_free(adapter) }
	}
	
	/// Throws, and frees, an error returned by idevice.
	static func check(_ error: UnsafeMutablePointer<IdeviceFfiError>?) throws {
		guard let error else { return }
		defer { idevice_error_free(error) }
		let message = error.pointee.message.map { String(cString: $0) } ?? ""
		throw AppleTVError(message.isEmpty ? "Error \(error.pointee.code)" : "\(message) (error \(error.pointee.code))")
	}
	
	static func withAddress<T>(_ address: Data, _ body: (UnsafePointer<sockaddr>, socklen_t) throws -> T) throws -> T {
		// Copied, because Data makes no promises about alignment.
		var storage = sockaddr_storage()
		guard address.count <= MemoryLayout<sockaddr_storage>.size else {
			throw AppleTVError("Unknown kind of address.")
		}
		_ = withUnsafeMutableBytes(of: &storage) { address.copyBytes(to: $0) }
		return try withUnsafePointer(to: &storage) {
			try $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
				try body($0, socklen_t(address.count))
			}
		}
	}
}
