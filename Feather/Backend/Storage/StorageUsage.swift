//
//  StorageUsage.swift
//  Feather
//

import Foundation

/// How much space the things Feather keeps take.
struct StorageUsage: Equatable {
	enum Kind: CaseIterable {
		case signed, imported, archives, tweaks, certificates, caches, temporary, leftovers, other
	}
	
	/// Where everything is.
	struct Folders {
		var signed: URL
		var imported: URL
		var archives: URL
		var tweaks: URL
		var certificates: URL
		var caches: URL
		var temporary: URL
		/// The ones that all of the above are in.
		var all: [URL]
		
		static var feather: Folders {
			let files = FileManager.default
			return Folders(
				signed: files.signed,
				imported: files.unsigned,
				archives: files.archives,
				tweaks: TweakLibrary.shared.directory,
				certificates: files.certificates,
				caches: URL.cachesDirectory,
				temporary: files.temporaryDirectory,
				all: [URL.documentsDirectory, URL.libraryDirectory, files.temporaryDirectory]
			)
		}
	}
	
	var sizes: [Kind: Int64] = [:]
	/// How much each app takes, by its place in the library.
	var apps: [String: Int64] = [:]
	/// What's safe to delete now.
	var reclaimable: Int64 = 0
	
	var total: Int64 { sizes.values.reduce(0, +) }
	
	/// Anything newer could still be in use.
	static let age: TimeInterval = 3600
	
	/// - Parameter known: The apps in the library, or `nil` if it couldn't be read, as then none
	///   of them can be told from what was left behind.
	static func measure(_ folders: Folders, known: Set<String>?, now: Date = Date()) -> StorageUsage {
		var usage = StorageUsage()
		
		for (kind, folder) in [(Kind.signed, folders.signed), (.imported, folders.imported)] {
			for item in _contents(of: folder) {
				let size = size(of: item)
				if let known, !known.contains(item.lastPathComponent) {
					usage.sizes[.leftovers, default: 0] += size
				} else {
					usage.sizes[kind, default: 0] += size
					usage.apps[item.lastPathComponent] = size
				}
			}
		}
		
		usage.sizes[.archives] = size(of: folders.archives)
		usage.sizes[.tweaks] = size(of: folders.tweaks)
		usage.sizes[.certificates] = size(of: folders.certificates)
		usage.sizes[.caches] = size(of: folders.caches)
		usage.sizes[.temporary] = size(of: folders.temporary)
		
		let everything = folders.all.map(size).reduce(0, +)
		usage.sizes[.other] = max(0, everything - usage.total)
		
		usage.reclaimable = (usage.sizes[.caches] ?? 0)
			+ disposable(in: folders, known: known, now: now).map(size).reduce(0, +)
		return usage
	}
	
	/// Work files, and apps that never made it into the library, that are old enough.
	static func disposable(in folders: Folders, known: Set<String>?, now: Date = Date()) -> [URL] {
		var items = _contents(of: folders.temporary)
		if let known {
			items += (_contents(of: folders.signed) + _contents(of: folders.imported))
				.filter { !known.contains($0.lastPathComponent) }
		}
		return items.filter {
			let dates = try? $0.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
			guard let latest = [dates?.creationDate, dates?.contentModificationDate].compactMap({ $0 }).max() else { return false }
			return now.timeIntervalSince(latest) > age
		}
	}
	
	/// What a file, or everything in a folder, takes.
	static func size(of url: URL) -> Int64 {
		let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey]
		func size(_ url: URL) -> Int64 {
			guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return 0 }
			return Int64(values.totalFileAllocatedSize ?? 0)
		}
		
		var total = size(url)
		guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return total }
		for case let file as URL in files {
			autoreleasepool { total += size(file) }
		}
		return total
	}
	
	private static func _contents(of folder: URL) -> [URL] {
		(try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
	}
}
