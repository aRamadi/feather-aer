//
//  TweakLibrary.swift
//  Feather
//

import Foundation

struct SavedTweak: Identifiable, Equatable {
	let url: URL
	let size: Int64
	
	var id: String { name }
	var name: String { url.lastPathComponent }
}

/// Tweaks kept in Feather, to inject without having to find them in Files every time.
/// They're plain files in a folder, so they can be added and removed in Files as well.
final class TweakLibrary: ObservableObject {
	static let shared = TweakLibrary()
	static let extensions = ["dylib", "deb"]
	
	/// Only changed on the main thread.
	@Published private(set) var all: [SavedTweak] = []
	
	let directory: URL
	private let _fileManager = FileManager.default
	
	init(directory: URL = URL.documentsDirectory.appendingPathComponent("Tweaks", isDirectory: true)) {
		self.directory = directory
		reload()
	}
	
	/// Reads the folder again, as it can be changed in Files.
	func reload() {
		let names = (try? _fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
		let found = names
			.filter { !$0.hasPrefix(".") && Self.extensions.contains(($0 as NSString).pathExtension.lowercased()) }
			.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
			.map { name -> SavedTweak in
				let url = directory.appendingPathComponent(name, isDirectory: false)
				let size = (try? _fileManager.attributesOfItem(atPath: url.path))?[.size] as? Int64
				return SavedTweak(url: url, size: size ?? 0)
			}
		if found != all { all = found }
	}
	
	func has(_ name: String) -> Bool {
		_fileManager.fileExists(atPath: directory.appendingPathComponent(name).path)
	}
	
	/// Keeps a copy of a file. One with the same name is replaced, so that an app that already
	/// has it gets the new one instead of both.
	@discardableResult
	func add(_ file: URL) throws -> URL {
		let hasAccess = file.startAccessingSecurityScopedResource()
		defer { if hasAccess { file.stopAccessingSecurityScopedResource() } }
		
		try _fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
		let destination = directory.appendingPathComponent(file.lastPathComponent, isDirectory: false)
		guard destination.standardizedFileURL != file.standardizedFileURL else { return destination }
		
		// Copied next to it first, so the old one is only lost once the new one is there.
		let new = directory.appendingPathComponent(".\(UUID().uuidString)")
		do {
			try _fileManager.copyItem(at: file, to: new)
			if _fileManager.fileExists(atPath: destination.path) {
				_ = try _fileManager.replaceItemAt(destination, withItemAt: new)
			} else {
				try _fileManager.moveItem(at: new, to: destination)
			}
		} catch {
			try? _fileManager.removeItem(at: new)
			throw error
		}
		reload()
		return destination
	}
	
	func delete(_ tweak: SavedTweak) throws {
		try _fileManager.removeItem(at: tweak.url)
		reload()
	}
	
	func deleteAll() {
		try? _fileManager.removeItem(at: directory)
		reload()
	}
}
