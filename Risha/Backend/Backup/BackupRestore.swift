//
//  BackupRestore.swift
//  Feather
//

import Foundation

/// Restores a backup in two steps. It's unpacked and checked completely while Risha is in use,
/// without changing anything. Then it takes the place of what's there the next time Risha
/// opens, before anything reads it. What was there is only deleted once that's done, and is
/// put back if it fails.
struct BackupRestore {
	/// Set after restoring, to tell how it went.
	static let resultKey = "Feather.backup.result"
	
	var folders = Backup.Folders()
	
	private var _files: FileManager { .default }
	private var _work: URL { folders.work.appendingPathComponent("Restore") }
	private var _new: URL { _work.appendingPathComponent("New") }
	private var _old: URL { _work.appendingPathComponent("Old") }
	private var _ready: URL { _work.appendingPathComponent("ready") }
	private static let _trashPrefix = "Restore-old-"
	
	private var _places: [(name: String, folder: URL)] {
		[("Documents", folders.documents), ("Support", folders.support)]
	}
	
	// MARK: Unpacking
	/// - Parameter version: This copy's, as an older one may not be able to read it.
	func unpack(_ file: URL, password: String, version: String, progress: (Double) throws -> Void = { _ in }) throws -> Backup.Manifest {
		discard()
		do {
			return try _unpack(file, password: password, version: version, progress: progress)
		} catch {
			discard()
			throw error
		}
	}
	
	private func _unpack(_ file: URL, password: String, version: String, progress: (Double) throws -> Void) throws -> Backup.Manifest {
		let reader = try BackupReader(file, password: password)
		guard
			let first = try reader.next(), first.path == "manifest.json", first.size < 1 << 20,
			let manifest = try? JSONDecoder().decode(Backup.Manifest.self, from: reader.read(Int(first.size)))
		else {
			throw BackupFailure.damaged
		}
		guard manifest.version.compare(version, options: .numeric) != .orderedDescending else {
			throw BackupFailure.newerVersion(manifest.version)
		}
		
		try _files.createDirectory(at: _new, withIntermediateDirectories: true)
		var work = _work
		var values = URLResourceValues()
		values.isExcludedFromBackup = true
		try? work.setResourceValues(values)
		try Backup.checkSpace(for: manifest.size, at: _work)
		
		for place in _places {
			try _files.createDirectory(at: _new.appendingPathComponent(place.name), withIntermediateDirectories: true)
		}
		try JSONEncoder().encode(manifest).write(to: _new.appendingPathComponent("manifest.json"))
		
		// Made last, so that nothing is written through one.
		var links: [(URL, String)] = []
		var modes: [(URL, Int)] = []
		while let entry = try reader.next() {
			let url = try _place(for: entry.path)
			switch entry.kind {
			case .folder:
				try _files.createDirectory(at: url, withIntermediateDirectories: true)
				if let mode = entry.mode { modes.append((url, mode | 0o700)) }
			case .link:
				guard let target = entry.target else { throw BackupFailure.damaged }
				links.append((url, target))
			case .file:
				try _write(entry, from: reader, to: url)
				if let mode = entry.mode { modes.append((url, mode)) }
			}
			try progress(reader.progress)
		}
		for (url, target) in links {
			try _files.createSymbolicLink(atPath: url.path, withDestinationPath: target)
		}
		for (url, mode) in modes.reversed() {
			// Risha always has to be able to move and delete them.
			try _files.setAttributes([.posixPermissions: mode & 0o777 | 0o600], ofItemAtPath: url.path)
		}
		guard _files.fileExists(atPath: _new.appendingPathComponent("settings.plist").path) else { throw BackupFailure.damaged }
		return manifest
	}
	
	private func _place(for path: String) throws -> URL {
		let parts = path.split(separator: "/", omittingEmptySubsequences: false)
		let isKnown = path == "settings.plist" || (parts.count > 1 && _places.contains { $0.name == parts[0] })
		guard isKnown, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." || $0.contains("\0") }) else {
			throw BackupFailure.damaged
		}
		return _new.appendingPathComponent(path)
	}
	
	private func _write(_ entry: BackupEntry, from reader: BackupReader, to url: URL) throws {
		guard !_files.fileExists(atPath: url.path), _files.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
		let handle = try FileHandle(forWritingTo: url)
		defer { try? handle.close() }
		var left = entry.size
		while left > 0 {
			try autoreleasepool {
				let data = try reader.read(Int(min(left, Int64(BackupFormat.pieceSize))))
				try handle.write(contentsOf: data)
				left -= Int64(data.count)
			}
		}
	}
	
	/// Has it take the place of what's there the next time Risha opens.
	func confirm() throws {
		try Data().write(to: _ready)
	}
	
	/// Deletes what was unpacked.
	func discard() {
		guard _files.fileExists(atPath: _work.path) else { return }
		// It's not confirmed any more, even if deleting the rest is cut off.
		try? _files.removeItem(at: _ready)
		try? _files.removeItem(at: _work)
	}
	
	// MARK: Restoring
	/// Has to be called before anything else is read. It can be cut off at any point, and goes
	/// on from there the next time.
	/// - Parameter apply: Gets the settings.
	/// - Returns: Whether it worked, or `nil` if there was nothing to restore.
	func finish(apply: ([String: Any]) -> Void) -> Bool? {
		defer { _emptyTrash() }
		guard _files.fileExists(atPath: _work.path) else { return nil }
		guard _files.fileExists(atPath: _ready.path) else {
			_throwAway()
			return nil
		}
		
		let settings: [String: Any]
		var kept: Set<String> = []
		do {
			let manifest = try JSONDecoder().decode(Backup.Manifest.self, from: Data(contentsOf: _new.appendingPathComponent("manifest.json")))
			let data = try Data(contentsOf: _new.appendingPathComponent("settings.plist"))
			settings = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] ?? [:]
			// What it doesn't have stays. Apps can't, as the database that lists them is replaced.
			kept = Backup.Folders.skipped(manifest.contents).subtracting(Backup.Folders.apps)
			for place in _places { try _replace(place, keeping: kept) }
		} catch {
			for place in _places { _putBack(place, keeping: kept) }
			_rescue()
			_throwAway()
			return false
		}
		
		_keepOnDevice(folders.support.appendingPathComponent("Private"))
		apply(settings)
		_throwAway()
		return true
	}
	
	private func _isMoved(_ name: String) -> URL { _work.appendingPathComponent("moved-\(name)") }
	
	private func _replace(_ place: (name: String, folder: URL), keeping kept: Set<String>) throws {
		let old = _old.appendingPathComponent(place.name), new = _new.appendingPathComponent(place.name)
		try _files.createDirectory(at: place.folder, withIntermediateDirectories: true)
		
		if !_files.fileExists(atPath: _isMoved(place.name).path) {
			try _files.createDirectory(at: old, withIntermediateDirectories: true)
			for name in try _files.contentsOfDirectory(atPath: place.folder.path) where !kept.contains(name) {
				try _files.moveItem(at: place.folder.appendingPathComponent(name), to: old.appendingPathComponent(name))
			}
			try Data().write(to: _isMoved(place.name))
		}
		for name in try _files.contentsOfDirectory(atPath: new.path) {
			let destination = place.folder.appendingPathComponent(name)
			if _files.fileExists(atPath: destination.path) { try _files.removeItem(at: destination) }
			try _files.moveItem(at: new.appendingPathComponent(name), to: destination)
		}
	}
	
	private func _putBack(_ place: (name: String, folder: URL), keeping kept: Set<String>) {
		let old = _old.appendingPathComponent(place.name)
		if _files.fileExists(atPath: _isMoved(place.name).path) {
			for name in (try? _files.contentsOfDirectory(atPath: place.folder.path)) ?? [] where !kept.contains(name) {
				try? _files.removeItem(at: place.folder.appendingPathComponent(name))
			}
		}
		for name in (try? _files.contentsOfDirectory(atPath: old.path)) ?? [] {
			try? _files.moveItem(at: old.appendingPathComponent(name), to: place.folder.appendingPathComponent(name))
		}
	}
	
	/// Whatever couldn't be put back is kept where it can be found in Files.
	private func _rescue() {
		let left = _places.map { _old.appendingPathComponent($0.name) }
			.filter { !((try? _files.contentsOfDirectory(atPath: $0.path)) ?? []).isEmpty }
		guard !left.isEmpty else { return }
		try? _files.moveItem(at: _old, to: folders.documents.appendingPathComponent("Before Restore \(UUID().uuidString.prefix(8))"))
	}
	
	/// Like when they were first saved, they stay out of the device's own backups.
	private func _keepOnDevice(_ folder: URL) {
		for name in (try? _files.contentsOfDirectory(atPath: folder.path)) ?? [] {
			var file = folder.appendingPathComponent(name)
			var values = URLResourceValues()
			values.isExcludedFromBackup = true
			try? file.setResourceValues(values)
		}
	}
	
	/// Moves it out of the way at once. Deleting all of it could take long enough for iOS to
	/// think Risha is stuck.
	private func _throwAway() {
		try? _files.removeItem(at: _ready)
		try? _files.moveItem(at: _work, to: folders.work.appendingPathComponent(Self._trashPrefix + UUID().uuidString))
	}
	
	private func _emptyTrash() {
		let names = ((try? _files.contentsOfDirectory(atPath: folders.work.path)) ?? []).filter { $0.hasPrefix(Self._trashPrefix) }
		guard !names.isEmpty else { return }
		let work = folders.work
		DispatchQueue.global(qos: .utility).async {
			names.forEach { try? FileManager.default.removeItem(at: work.appendingPathComponent($0)) }
		}
	}
}
