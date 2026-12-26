//
//  AppleTVAuthTag.swift
//  IDeviceKit
//

import Foundation

/// The `authTag` in a `_remotepairing._tcp` announcement: the first six bytes of
/// SipHash-2-4 of its identifier, reversed.
enum AppleTVAuthTag {
	static func make(key: Data, identifier: String) -> Data? {
		guard key.count == 16 else { return nil }
		let hash = _sipHash(key: [UInt8](key), message: Array(identifier.utf8))
		return Data((0..<6).map { UInt8(truncatingIfNeeded: hash >> (8 * UInt64(5 - $0))) })
	}
	
	private static func _word(_ bytes: ArraySlice<UInt8>) -> UInt64 {
		bytes.reversed().reduce(0) { $0 << 8 | UInt64($1) }
	}
	
	private static func _sipHash(key: [UInt8], message: [UInt8]) -> UInt64 {
		let k0 = _word(key[0..<8]), k1 = _word(key[8..<16])
		var v0 = k0 ^ 0x736f6d6570736575
		var v1 = k1 ^ 0x646f72616e646f6d
		var v2 = k0 ^ 0x6c7967656e657261
		var v3 = k1 ^ 0x7465646279746573
		
		func rotate(_ x: UInt64, _ n: UInt64) -> UInt64 { x << n | x >> (64 - n) }
		func round() {
			v0 = v0 &+ v1; v1 = rotate(v1, 13) ^ v0; v0 = rotate(v0, 32)
			v2 = v2 &+ v3; v3 = rotate(v3, 16) ^ v2
			v0 = v0 &+ v3; v3 = rotate(v3, 21) ^ v0
			v2 = v2 &+ v1; v1 = rotate(v1, 17) ^ v2; v2 = rotate(v2, 32)
		}
		func absorb(_ word: UInt64) {
			v3 ^= word; round(); round(); v0 ^= word
		}
		
		let whole = message.count / 8 * 8
		for start in stride(from: 0, to: whole, by: 8) {
			absorb(_word(message[start..<start + 8]))
		}
		absorb(_word(message[whole...]) | UInt64(message.count & 0xff) << 56)
		
		v2 ^= 0xff
		for _ in 0..<4 { round() }
		return v0 ^ v1 ^ v2 ^ v3
	}
}
