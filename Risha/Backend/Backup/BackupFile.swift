//
//  BackupFile.swift
//  Feather
//

import CommonCrypto
import CryptoKit
import Foundation

enum BackupFailure: LocalizedError, Equatable {
	case notABackup, wrongPassword, damaged, newerVersion(String), noSpace(Int64), unreadable(String)
	
	var errorDescription: String? {
		switch self {
		case .notABackup: .localized("This isn't a Risha backup.")
		case .wrongPassword: .localized("The password is wrong.")
		case .damaged: .localized("The backup is damaged or incomplete, so nothing was restored.")
		case .newerVersion(let version): .localized("This backup is from Risha %@. Update this copy first.", arguments: version)
		case .noSpace(let size): .localized("There isn't enough free space. It needs about %@.", arguments: ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
		case .unreadable(let name): .localized("%@ couldn't be read, so no backup was made.", arguments: name)
		}
	}
}

/// How a backup is written: a list of files, compressed and encrypted a piece at a time, so
/// that one of several gigabytes doesn't have to fit in memory.
///
/// Each piece is numbered and the last one is marked, so none can be changed, moved, or cut off
/// without it being noticed. The key comes from the password and a salt that's new every time.
enum BackupFormat {
	static let magic = Data("RISHABK1".utf8)
	static let saltSize = 16
	static let headerSize = 8 + 16 + 4
	static let rounds: UInt32 = 600_000
	static let pieceSize = 1 << 20
	static let tagSize = 16
	
	static func key(password: String, salt: Data, rounds: UInt32) throws -> SymmetricKey {
		// The same letters can be typed in more than one way.
		let password = Array(password.precomposedStringWithCompatibilityMapping.utf8).map { CChar(bitPattern: $0) }
		var key = [UInt8](repeating: 0, count: 32)
		let status = CCKeyDerivationPBKDF(
			CCPBKDFAlgorithm(kCCPBKDF2),
			password, password.count,
			Array(salt), salt.count,
			CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
			&key, key.count
		)
		guard status == kCCSuccess else { throw BackupFailure.damaged }
		return SymmetricKey(data: key)
	}
	
	static func nonce(_ number: UInt64, isLast: Bool) throws -> AES.GCM.Nonce {
		try AES.GCM.Nonce(data: Data([isLast ? 1 : 0, 0, 0, 0]) + bytes(number))
	}
	
	static func bytes<T: FixedWidthInteger>(_ value: T) -> Data {
		withUnsafeBytes(of: value.bigEndian) { Data($0) }
	}
	
	static func number(_ data: Data) -> UInt32 {
		data.reduce(0) { $0 << 8 | UInt32($1) }
	}
}

struct BackupEntry: Codable, Equatable {
	enum Kind: String, Codable { case file, folder, link }
	
	var path: String
	var kind: Kind
	var size: Int64 = 0
	var mode: Int?
	/// Where a link goes.
	var target: String?
}

// MARK: - Writing
final class BackupWriter {
	private let _handle: FileHandle
	private let _key: SymmetricKey
	private let _header: Data
	private var _buffer = Data()
	private var _number: UInt64 = 0
	
	init(_ url: URL, password: String, rounds: UInt32 = BackupFormat.rounds) throws {
		var salt = Data(count: BackupFormat.saltSize)
		let status = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!) }
		guard status == errSecSuccess else { throw CocoaError(.fileWriteUnknown) }
		
		_header = BackupFormat.magic + salt + BackupFormat.bytes(rounds)
		_key = try BackupFormat.key(password: password, salt: salt, rounds: rounds)
		try _header.write(to: url)
		_handle = try FileHandle(forWritingTo: url)
		try _handle.seekToEnd()
	}
	
	func add(_ entry: BackupEntry, data: Data = Data()) throws {
		var entry = entry
		entry.size = Int64(data.count)
		try _begin(entry)
		try _write(data)
	}
	
	/// - Parameter onRead: Gets how much was read each time.
	func add(_ entry: BackupEntry, contentsOf file: URL, onRead: (Int64) throws -> Void = { _ in }) throws {
		let source: FileHandle
		do {
			source = try FileHandle(forReadingFrom: file)
		} catch {
			throw BackupFailure.unreadable(file.lastPathComponent)
		}
		defer { try? source.close() }
		
		var entry = entry
		entry.size = Int64(try source.seekToEnd())
		try source.seek(toOffset: 0)
		try _begin(entry)
		
		var left = entry.size
		while left > 0 {
			try autoreleasepool {
				let count = Int(min(left, Int64(BackupFormat.pieceSize)))
				// It got shorter in the meantime.
				guard let data = try source.read(upToCount: count), !data.isEmpty else {
					throw BackupFailure.unreadable(file.lastPathComponent)
				}
				try _write(data)
				left -= Int64(data.count)
				try onRead(Int64(data.count))
			}
		}
	}
	
	func finish() throws {
		try _write(BackupFormat.bytes(UInt32(0)))
		try _seal(isLast: true)
		try _handle.synchronize()
		try _handle.close()
	}
	
	func cancel() {
		try? _handle.close()
	}
	
	private func _begin(_ entry: BackupEntry) throws {
		let data = try JSONEncoder().encode(entry)
		try _write(BackupFormat.bytes(UInt32(data.count)) + data)
	}
	
	private func _write(_ data: Data) throws {
		_buffer.append(data)
		while _buffer.count > BackupFormat.pieceSize { try _seal(isLast: false) }
	}
	
	private func _seal(isLast: Bool) throws {
		try autoreleasepool {
			let plain = Data(_buffer.prefix(BackupFormat.pieceSize))
			_buffer = Data(_buffer.dropFirst(BackupFormat.pieceSize))
			
			var piece = Data([0]) + plain
			if !plain.isEmpty, let small = try? (plain as NSData).compressed(using: .lzfse), small.length < plain.count {
				piece = Data([1]) + (small as Data)
			}
			let sealed = try AES.GCM.seal(piece, using: _key, nonce: BackupFormat.nonce(_number, isLast: isLast), authenticating: _header)
			_number += 1
			try _handle.write(contentsOf: BackupFormat.bytes(UInt32(sealed.ciphertext.count)) + sealed.ciphertext + sealed.tag)
		}
	}
}

// MARK: - Reading
final class BackupReader {
	/// How much of the file was read, from 0 to 1.
	var progress: Double { _size > 0 ? Double(_read) / Double(_size) : 0 }
	
	private let _handle: FileHandle
	private let _key: SymmetricKey
	private let _header: Data
	private let _size: UInt64
	private var _read: UInt64
	private var _buffer = Data()
	private var _number: UInt64 = 0
	private var _isDone = false
	
	init(_ url: URL, password: String) throws {
		_handle = try FileHandle(forReadingFrom: url)
		_size = try _handle.seekToEnd()
		try _handle.seek(toOffset: 0)
		
		_header = try _handle.read(upToCount: BackupFormat.headerSize) ?? Data()
		_read = UInt64(_header.count)
		guard _header.count == BackupFormat.headerSize, _header.prefix(8) == BackupFormat.magic else { throw BackupFailure.notABackup }
		
		let rounds = BackupFormat.number(_header.suffix(4))
		guard (1...10_000_000).contains(rounds) else { throw BackupFailure.damaged }
		_key = try BackupFormat.key(password: password, salt: Data(_header.dropFirst(8).prefix(BackupFormat.saltSize)), rounds: rounds)
		try _open()
	}
	
	deinit { try? _handle.close() }
	
	/// The next file, or `nil` once everything was read and is known to be complete. What's in
	/// it has to be read before going on.
	func next() throws -> BackupEntry? {
		let size = BackupFormat.number(try read(4))
		guard size > 0 else {
			while !_isDone { try _open() }
			guard _buffer.isEmpty, _read == _size else { throw BackupFailure.damaged }
			return nil
		}
		guard size < 1 << 20, let entry = try? JSONDecoder().decode(BackupEntry.self, from: read(Int(size))), entry.size >= 0 else {
			throw BackupFailure.damaged
		}
		return entry
	}
	
	func read(_ count: Int) throws -> Data {
		while _buffer.count < count {
			guard !_isDone else { throw BackupFailure.damaged }
			try _open()
		}
		let data = Data(_buffer.prefix(count))
		_buffer = Data(_buffer.dropFirst(count))
		return data
	}
	
	private func _open() throws {
		try autoreleasepool {
			guard let length = try _handle.read(upToCount: 4), length.count == 4 else { throw BackupFailure.damaged }
			let count = Int(BackupFormat.number(length))
			guard count > 0, count <= BackupFormat.pieceSize + 1 else { throw BackupFailure.damaged }
			guard let sealed = try _handle.read(upToCount: count + BackupFormat.tagSize), sealed.count == count + BackupFormat.tagSize else {
				throw BackupFailure.damaged
			}
			_read += UInt64(4 + sealed.count)
			
			let isLast = _read == _size
			guard
				let box = try? AES.GCM.SealedBox(
					nonce: BackupFormat.nonce(_number, isLast: isLast),
					ciphertext: sealed.prefix(count),
					tag: sealed.suffix(BackupFormat.tagSize)
				),
				let piece = try? AES.GCM.open(box, using: _key, authenticating: _header)
			else {
				// With the wrong password not even the first one opens.
				throw _number == 0 ? BackupFailure.wrongPassword : BackupFailure.damaged
			}
			_number += 1
			_isDone = isLast
			
			let content = Data(piece.dropFirst())
			if piece.first == 1 {
				guard let plain = try? (content as NSData).decompressed(using: .lzfse) else { throw BackupFailure.damaged }
				_buffer.append(plain as Data)
			} else {
				_buffer.append(content)
			}
		}
	}
}
