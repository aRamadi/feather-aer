//
//  AppleTVPairing.swift
//  IDeviceKit
//

import Foundation
import IDevice

/// Pairs with an Apple TV, using the code it shows on screen.
public final class AppleTVPairing: @unchecked Sendable {
	/// The Apple TV is now showing its code, so ask for it and call `submit`.
	private let _onCodeNeeded: @Sendable () -> Void
	private let _answered = DispatchSemaphore(value: 0)
	private let _lock = NSLock()
	private var _code: UnsafeMutablePointer<CChar>?
	private var _wasAsked = false
	private var _isCancelled = false
	
	public init(onCodeNeeded: @escaping @Sendable () -> Void) {
		self._onCodeNeeded = onCodeNeeded
	}
	
	deinit {
		free(_code)
	}
	
	/// - Returns: Whether that's a possible code. idevice crashes on short ones.
	public func submit(_ code: String) -> Bool {
		let digits = code.filter { ("0"..."9").contains($0) }
		guard digits.count == 6 else { return false }
		_answer(digits, isCancelled: false)
		return true
	}
	
	public func cancel() {
		_answer(nil, isCancelled: true)
	}
	
	private func _answer(_ code: String?, isCancelled: Bool) {
		_lock.lock()
		defer { _lock.unlock() }
		guard _code == nil, !_isCancelled else { return }
		_code = code.flatMap { strdup($0) }
		_isCancelled = isCancelled
		_answered.signal()
	}
	
	/// - Parameter hostName: What the Apple TV lists this device as. It replaces an
	///   earlier pairing with the same name, so it should be unique to this device.
	public func pair(with service: AppleTVService, hostName: String) async throws -> AppleTVRecord {
		try await withCheckedThrowingContinuation { continuation in
			// This waits for someone to type the code, so it needs its own thread.
			Thread.detachNewThread {
				continuation.resume(with: Result { try self._pair(with: service, hostName: hostName) })
			}
		}
	}
	
	private func _pair(with service: AppleTVService, hostName: String) throws -> AppleTVRecord {
		var file: OpaquePointer?
		try AppleTVTunnel.check(rp_pairing_file_generate(hostName, &file))
		defer { rp_pairing_file_free(file) }
		
		var lastError: Error = AppleTVError("The Apple TV didn't give an address to connect to.")
		for address in service.addresses {
			var peer: UnsafeMutablePointer<RpPairingPeerDeviceC>?
			do {
				try AppleTVTunnel.withAddress(address) { pointer, length in
					try AppleTVTunnel.check(rppairing_pair_network(
						pointer, length, hostName, file,
						Self._codeCallback, Unmanaged.passUnretained(self).toOpaque(),
						&peer
					))
				}
			} catch {
				if _state.isCancelled { throw CancellationError() }
				if _state.wasAsked {
					throw AppleTVError("The Apple TV didn't accept the code. Try again with the new one it shows. (\(error.localizedDescription))")
				}
				lastError = error
				continue
			}
			
			defer { rppairing_peer_device_free(peer) }
			guard let device = peer?.pointee else {
				throw AppleTVError("The Apple TV paired, but didn't say which one it is.")
			}
			
			func string(_ value: UnsafeMutablePointer<CChar>?) -> String {
				value.map { String(cString: $0) } ?? ""
			}
			return AppleTVRecord(
				udid: string(device.udid),
				name: string(device.name),
				model: string(device.model),
				hostName: service.hostName,
				identityKey: withUnsafeBytes(of: device.alt_irk) { Data($0) },
				pairing: try _data(of: file)
			)
		}
		throw AppleTVError("Couldn't connect to the Apple TV. Keep it on the Remote App and Devices screen, then try again. (\(lastError.localizedDescription))")
	}
	
	private func _data(of file: OpaquePointer?) throws -> Data {
		var bytes: UnsafeMutablePointer<UInt8>?
		var count: UInt = 0
		try AppleTVTunnel.check(rp_pairing_file_to_bytes(file, &bytes, &count))
		guard let bytes else { throw AppleTVError("Couldn't save the pairing.") }
		defer { idevice_data_free(bytes, count) }
		return Data(bytes: bytes, count: Int(count))
	}
	
	private var _state: (wasAsked: Bool, isCancelled: Bool) {
		_lock.lock()
		defer { _lock.unlock() }
		return (_wasAsked, _isCancelled)
	}
	
	private static let _codeCallback: @convention(c) (UnsafeMutableRawPointer?) -> UnsafePointer<CChar>? = { context in
		guard let context else { return nil }
		return Unmanaged<AppleTVPairing>.fromOpaque(context).takeUnretainedValue()._waitForCode()
	}
	
	private func _waitForCode() -> UnsafePointer<CChar>? {
		_lock.lock()
		_wasAsked = true
		_lock.unlock()
		
		_onCodeNeeded()
		if _answered.wait(timeout: .now() + 180) == .timedOut { cancel() }
		
		_lock.lock()
		defer { _lock.unlock() }
		// Without a code idevice tries 000000, which fails, and so ends it.
		return _code.map { UnsafePointer($0) }
	}
}
