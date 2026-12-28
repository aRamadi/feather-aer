//
//  OldNames.swift
//  Risha
//

import Foundation

/// What things were called before 3.7.0. Whatever is still kept under one of these names is
/// moved to its new one, so that nothing is lost by updating or restoring an older backup.
enum OldNames {
	private static let _name = "Feather"
	
	static let appleTV = "\(_name).AppleTV"
	static let localCA = "\(_name).LocalCA"
	static let sharedGroupsKey = "\(_name)SharedGroups"
	static let identifier = "thewonderofyou.\(_name)"
	static let linkScheme = _name.lowercased()
	
	/// Has to be called before anything reads the database or settings. It can be cut off at
	/// any point, and goes on from there the next time.
	static func replace() {
		let support = URL.applicationSupportDirectory
		moveDatabase(in: support)
		movePrivateFiles(in: support.appendingPathComponent("Private"))
		
		let defaults = UserDefaults.standard
		guard let domain = Bundle.main.bundleIdentifier, let settings = defaults.persistentDomain(forName: domain) else { return }
		for (old, value) in settings {
			guard let new = newKey(for: old) else { continue }
			if settings[new] == nil { defaults.set(value, forKey: new) }
			defaults.removeObject(forKey: old)
		}
	}
	
	/// - Returns: `nil` if it isn't an old one.
	static func newKey(for key: String) -> String? {
		let prefix = "\(_name)."
		guard key.lowercased().hasPrefix(prefix.lowercased()) else { return nil }
		// Some began with a small letter.
		let start = key.hasPrefix(prefix) ? "Risha." : "risha."
		return start + key.dropFirst(prefix.count).replacingOccurrences(of: _name, with: "Risha")
	}
	
	// MARK: Database
	/// The database's file, which only has its old name if it couldn't be moved.
	static func database(in folder: URL) -> String {
		let new = "\(Storage.name).sqlite", old = "\(_name).sqlite"
		return !_exists(new, in: folder) && _exists(old, in: folder) ? old : new
	}
	
	static func moveDatabase(in folder: URL) {
		let new = "\(Storage.name).sqlite", old = "\(_name).sqlite"
		guard database(in: folder) == old else { return }
		// Recent changes can be in the others, so they always have to be next to the main file.
		// That goes last, as it says whether this is done.
		let others = ["-wal", "-shm"]
		do {
			for end in others + [""] where _exists(old + end, in: folder) {
				if _exists(new + end, in: folder) { try FileManager.default.removeItem(at: folder.appendingPathComponent(new + end)) }
				try _move(old + end, to: new + end, in: folder)
			}
		} catch {
			for end in others where _exists(new + end, in: folder) && !_exists(old + end, in: folder) {
				try? _move(new + end, to: old + end, in: folder)
			}
		}
	}
	
	// MARK: Private items
	/// Their files. `PrivateItem` finds what's only in the keychain.
	static func movePrivateFiles(in folder: URL) {
		for old in [appleTV, localCA] {
			let new = old.replacingOccurrences(of: _name, with: "Risha")
			if _exists(old, in: folder), !_exists(new, in: folder) { try? _move(old, to: new, in: folder) }
		}
	}
	
	private static func _exists(_ name: String, in folder: URL) -> Bool {
		FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path)
	}
	
	private static func _move(_ old: String, to new: String, in folder: URL) throws {
		try FileManager.default.moveItem(at: folder.appendingPathComponent(old), to: folder.appendingPathComponent(new))
	}
}
