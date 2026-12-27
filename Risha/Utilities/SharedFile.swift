//
//  SharedFile.swift
//  Feather
//

import Foundation

/// A file another app shared with Feather, or opened in it.
enum SharedFile {
	static func isPackage(_ url: URL) -> Bool {
		url.isFileURL && ["ipa", "tipa"].contains(url.pathExtension.lowercased())
	}
	
	/// Makes a copy of its own right away, as the file can still be in the other app's
	/// storage, and the system only lets it be read for a while.
	/// - Returns: The copy, in a folder of its own.
	static func copy(_ url: URL, to directory: URL = FileManager.default.temporaryDirectory) throws -> URL {
		// This is `false` for files that don't need it, so only copying can tell if it works.
		let hasAccess = url.startAccessingSecurityScopedResource()
		defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
		
		let folder = directory.appendingPathComponent("FeatherShared_\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		let destination = folder
			.appendingPathComponent(url.deletingPathExtension().lastPathComponent)
			.appendingPathExtension(url.pathExtension.lowercased())
		
		// Waits for files that are in the cloud.
		var result: Result<Void, Error>?
		var coordinationError: NSError?
		NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { readable in
			result = Result { try FileManager.default.copyItem(at: readable, to: destination) }
		}
		
		do {
			if let result {
				try result.get()
			} else {
				throw coordinationError ?? CocoaError(.fileReadUnknown)
			}
		} catch {
			try? FileManager.default.removeItem(at: folder)
			throw error
		}
		return destination
	}
	
	/// The system's own copies are in a folder with this at the end of its name.
	static let inboxSuffix = "Inbox"
	
	/// Deletes a copy the system made for Feather. Never the other app's file.
	static func removeFromInbox(_ url: URL, home: URL = URL(fileURLWithPath: NSHomeDirectory())) {
		let folder = url.deletingLastPathComponent().resolvingSymlinksInPath()
		guard
			folder.lastPathComponent.hasSuffix(inboxSuffix),
			folder.path.hasPrefix(home.resolvingSymlinksInPath().path + "/")
		else {
			return
		}
		try? FileManager.default.removeItem(at: url)
	}
}
