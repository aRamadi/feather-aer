//
//  LivePackage.swift
//  Feather
//

import Foundation
import zlib

/// An IPA that's never written out: its contents are read from the app's own files
/// as they're asked for. Nothing in it is compressed, so where everything goes is
/// known from the start, and any part can be read on its own.
final class LivePackage: @unchecked Sendable {
	struct Failure: LocalizedError {
		let errorDescription: String?
	}
	
	private enum Content {
		case bytes([UInt8])
		case file(String)
	}
	
	private struct Part {
		let start: Int
		let size: Int
		let content: Content
	}
	
	private struct Entry {
		let name: [UInt8]
		let path: String
		let mode: UInt16
		let time: UInt32
		let size: Int
		/// Folders and links, which don't have a file to read.
		let bytes: [UInt8]?
		var crc: UInt32 = 0
	}
	
	/// Anything from here up doesn't fit where a plain zip would keep it.
	private static let _limit32 = 0xFFFF_FFFF
	private static let _limit16 = 0xFFFF
	
	private var _parts: [Part] = []
	/// The size of the whole IPA.
	private(set) var size = 0
	
	/// - Parameter folder: The `Payload` folder. It must not change while this is used.
	init(folder: URL, progress: @escaping (Double) -> Void = { _ in }) throws {
		var entries = try Self._entries(in: folder)
		let total = entries.reduce(0) { $0 + $1.size }
		
		if let entry = entries.first(where: { $0.size >= Self._limit32 }) {
			throw Failure(errorDescription: "\((entry.path as NSString).lastPathComponent) is over 4 GB, which is too big to package.")
		}
		
		try Self._addChecksums(to: &entries, total: total, progress: progress)
		_layOut(entries)
	}
	
	/// One that has been written out already.
	init(file: URL) throws {
		let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
		size = (attributes[.size] as? NSNumber)?.intValue ?? 0
		_parts = [Part(start: 0, size: size, content: .file(file.path))]
	}
	
	// MARK: Reading
	/// Fills `buffer` with what's at `offset`.
	func read(into buffer: UnsafeMutableRawBufferPointer, at offset: Int) throws {
		guard offset >= 0, offset + buffer.count <= size else {
			throw Failure(errorDescription: "Read past the end of the package.")
		}
		
		// Find the last part starting at or before `offset`.
		var low = 0, high = _parts.count
		while high - low > 1 {
			let middle = (low + high) / 2
			if _parts[middle].start <= offset { low = middle } else { high = middle }
		}
		
		var done = 0
		var index = low
		while done < buffer.count {
			let part = _parts[index]
			let skip = offset + done - part.start
			let count = min(part.size - skip, buffer.count - done)
			if count > 0 {
				let target = UnsafeMutableRawBufferPointer(rebasing: buffer[done..<(done + count)])
				switch part.content {
				case .bytes(let bytes):
					bytes.withUnsafeBytes { target.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0[skip..<(skip + count)])) }
				case .file(let path):
					try Self._withFile(path) { try Self._read($0, path, into: target, at: skip) }
				}
				done += count
			}
			index += 1
		}
	}
	
	private static func _withFile<T>(_ path: String, _ body: (Int32) throws -> T) throws -> T {
		let file = open(path, O_RDONLY)
		guard file >= 0 else {
			throw Failure(errorDescription: "Couldn't open \((path as NSString).lastPathComponent): \(String(cString: strerror(errno)))")
		}
		defer { close(file) }
		return try body(file)
	}
	
	private static func _read(_ file: Int32, _ path: String, into buffer: UnsafeMutableRawBufferPointer, at offset: Int) throws {
		var done = 0
		while done < buffer.count {
			let count = pread(file, buffer.baseAddress! + done, buffer.count - done, off_t(offset + done))
			if count < 0, errno == EINTR { continue }
			guard count > 0 else {
				throw Failure(errorDescription: "Couldn't read \((path as NSString).lastPathComponent).")
			}
			done += count
		}
	}
	
	// MARK: Listing
	private static func _entries(in folder: URL) throws -> [Entry] {
		let base = folder.deletingLastPathComponent().path
		var entries: [Entry] = []
		
		func add(_ name: String) throws {
			let path = base + "/" + name
			var info = stat()
			guard lstat(path, &info) == 0 else {
				throw Failure(errorDescription: "Couldn't look at \(name).")
			}
			let time = _dosTime(info.st_mtimespec.tv_sec)
			
			switch info.st_mode & S_IFMT {
			case S_IFDIR:
				entries.append(Entry(name: Array((name + "/").utf8), path: path, mode: info.st_mode, time: time, size: 0, bytes: []))
				for item in try FileManager.default.contentsOfDirectory(atPath: path).sorted() {
					try add(name + "/" + item)
				}
			case S_IFLNK:
				let target = Array(try FileManager.default.destinationOfSymbolicLink(atPath: path).utf8)
				entries.append(Entry(name: Array(name.utf8), path: path, mode: info.st_mode, time: time, size: target.count, bytes: target))
			case S_IFREG:
				entries.append(Entry(name: Array(name.utf8), path: path, mode: info.st_mode, time: time, size: Int(info.st_size), bytes: nil))
			default:
				break
			}
		}
		try add(folder.lastPathComponent)
		return entries
	}
	
	/// A zip lists the checksum of every file, so they're worked out first, on every core.
	private static func _addChecksums(to entries: inout [Entry], total: Int, progress: @escaping (Double) -> Void) throws {
		let list = entries
		let lock = NSLock()
		var checksums = [UInt32](repeating: 0, count: list.count)
		var failure: Error?
		var done = 0
		var reported = 0.0
		
		DispatchQueue.concurrentPerform(iterations: list.count) { index in
			lock.lock()
			let stop = failure != nil
			lock.unlock()
			if stop { return }
			
			let entry = list[index]
			do {
				let checksum = try _checksum(of: entry)
				lock.lock()
				defer { lock.unlock() }
				checksums[index] = checksum
				done += entry.size
				let value = total > 0 ? Double(done) / Double(total) : 1
				if value - reported >= 0.01 || done == total {
					reported = value
					progress(value)
				}
			} catch {
				lock.lock()
				failure = failure ?? error
				lock.unlock()
			}
		}
		
		if let failure { throw failure }
		for index in entries.indices { entries[index].crc = checksums[index] }
	}
	
	private static func _checksum(of entry: Entry) throws -> UInt32 {
		var checksum = crc32(0, nil, 0)
		if let bytes = entry.bytes {
			checksum = crc32(checksum, bytes, uInt(bytes.count))
		} else if entry.size > 0 {
			let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: min(entry.size, 1 << 20), alignment: 16)
			defer { buffer.deallocate() }
			try _withFile(entry.path) { file in
				var offset = 0
				while offset < entry.size {
					let part = UnsafeMutableRawBufferPointer(rebasing: buffer[0..<min(buffer.count, entry.size - offset)])
					try _read(file, entry.path, into: part, at: offset)
					checksum = crc32(checksum, part.bindMemory(to: Bytef.self).baseAddress, uInt(part.count))
					offset += part.count
				}
			}
		}
		return UInt32(truncatingIfNeeded: checksum)
	}
	
	// MARK: Layout
	private func _layOut(_ entries: [Entry]) {
		var directory: [UInt8] = []
		
		func add(_ content: Content, _ count: Int) {
			guard count > 0 else { return }
			_parts.append(Part(start: size, size: count, content: content))
			size += count
		}
		
		for entry in entries {
			// What the entry's own header and its line in the list at the end share.
			var common: [UInt8] = []
			common.add16(entry.name.last == UInt8(ascii: "/") ? 20 : 10) // version needed
			common.add16(1 << 11) // names are UTF-8
			common.add16(0) // not compressed
			common.add32(entry.time)
			common.add32(entry.crc)
			common.add32(UInt32(entry.size))
			common.add32(UInt32(entry.size))
			common.add16(UInt16(entry.name.count))
			
			let isFar = size >= Self._limit32
			var extra: [UInt8] = []
			if isFar {
				extra.add16(1)
				extra.add16(8)
				extra.add64(UInt64(size))
			}
			
			directory.add32(0x0201_4B50)
			directory.add16(3 << 8 | 45) // made on Unix, so that permissions are kept
			directory += common
			directory.add16(UInt16(extra.count))
			directory.add16(0) // no comment
			directory.add16(0)
			directory.add16(0)
			directory.add32(UInt32(entry.mode) << 16 | (entry.mode & S_IFMT == S_IFDIR ? 0x10 : 0))
			directory.add32(UInt32(isFar ? Self._limit32 : size))
			directory += entry.name
			directory += extra
			
			var header: [UInt8] = []
			header.add32(0x0403_4B50)
			header += common
			header.add16(0) // no extra fields
			header += entry.name
			add(.bytes(header), header.count)
			add(entry.bytes.map { .bytes($0) } ?? .file(entry.path), entry.size)
		}
		
		let directoryStart = size
		let directorySize = directory.count
		
		if entries.count >= Self._limit16 || directoryStart >= Self._limit32 || directorySize >= Self._limit32 {
			directory.add32(0x0606_4B50)
			directory.add64(44) // size of the rest of this
			directory.add16(3 << 8 | 45)
			directory.add16(45)
			directory.add32(0)
			directory.add32(0)
			directory.add64(UInt64(entries.count))
			directory.add64(UInt64(entries.count))
			directory.add64(UInt64(directorySize))
			directory.add64(UInt64(directoryStart))
			
			directory.add32(0x0706_4B50) // where to find it
			directory.add32(0)
			directory.add64(UInt64(directoryStart + directorySize))
			directory.add32(1)
		}
		
		directory.add32(0x0605_4B50)
		directory.add16(0)
		directory.add16(0)
		directory.add16(UInt16(min(entries.count, Self._limit16)))
		directory.add16(UInt16(min(entries.count, Self._limit16)))
		directory.add32(UInt32(min(directorySize, Self._limit32)))
		directory.add32(UInt32(min(directoryStart, Self._limit32)))
		directory.add16(0)
		add(.bytes(directory), directory.count)
	}
	
	private static func _dosTime(_ seconds: Int) -> UInt32 {
		var time = time_t(seconds), date = tm()
		localtime_r(&time, &date)
		let year = min(max(Int(date.tm_year) + 1900, 1980), 2107) - 1980
		let day = UInt32(year) << 9 | UInt32(date.tm_mon + 1) << 5 | UInt32(date.tm_mday)
		let clock = UInt32(date.tm_hour) << 11 | UInt32(date.tm_min) << 5 | UInt32(date.tm_sec) / 2
		return day << 16 | clock
	}
}

private extension Array where Element == UInt8 {
	mutating func add16(_ value: UInt16) {
		append(UInt8(truncatingIfNeeded: value))
		append(UInt8(truncatingIfNeeded: value >> 8))
	}
	
	mutating func add32(_ value: UInt32) {
		add16(UInt16(truncatingIfNeeded: value))
		add16(UInt16(truncatingIfNeeded: value >> 16))
	}
	
	mutating func add64(_ value: UInt64) {
		add32(UInt32(truncatingIfNeeded: value))
		add32(UInt32(truncatingIfNeeded: value >> 32))
	}
}
