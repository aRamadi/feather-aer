//
//  Backup.swift
//  Risha
//

import CoreData
import Foundation

/// Everything Risha keeps, in one file.
enum Backup {
	static let fileExtension = "rishabackup"
	static let minimumPassword = 8
	/// Only about the copy they were set in.
	static let skippedSettings = ["Risha.selfUpdate.pending", BackupRestore.resultKey, "Risha.appIcon"]
	
	struct Contents: Codable, Equatable {
		/// Imported and signed apps, and archives.
		var apps = true
		var tweaks = true
	}
	
	struct Manifest: Codable, Equatable {
		var version: String
		var identifier: String
		var date: Date
		var contents: Contents
		/// How much space it takes once it's unpacked.
		var size: Int64
	}
	
	struct Folders {
		var documents = URL.documentsDirectory
		var support = URL.applicationSupportDirectory
		/// Where a backup is unpacked.
		var work = URL.libraryDirectory
		var database = OldNames.database(in: .applicationSupportDirectory)
		
		static let apps = ["Signed", "Unsigned"]
		static let archives = "Archives"
		static let tweaks = "Tweaks"
		
		/// What isn't in a backup, out of the documents.
		static func skipped(_ contents: Contents) -> Set<String> {
			Set((contents.apps ? [] : apps + [archives]) + (contents.tweaks ? [] : [tweaks]) + ["Inbox"])
		}
	}
	
	/// - Parameters:
	///   - model: What the database is opened with. It's copied, so it can stay in use.
	///   - progress: From 0 to 1. Throw from it to stop.
	static func write(
		to file: URL,
		password: String,
		contents: Contents,
		folders: Folders = Folders(),
		model: NSManagedObjectModel,
		settings: [String: Any],
		version: String,
		identifier: String,
		rounds: UInt32 = BackupFormat.rounds,
		progress: (Double) throws -> Void = { _ in }
	) throws {
		let files = FileManager.default
		let work = files.temporaryDirectory.appendingPathComponent("Backup-\(UUID().uuidString)")
		try files.createDirectory(at: work, withIntermediateDirectories: true)
		defer { try? files.removeItem(at: work) }
		
		var items: [(BackupEntry, URL)] = []
		let skipped = Folders.skipped(contents)
		for name in try _names(in: folders.documents) where !skipped.contains(name) {
			try _collect(folders.documents.appendingPathComponent(name), as: "Documents/\(name)", into: &items)
		}
		for name in try _names(in: folders.support) where !name.hasPrefix(folders.database) {
			try _collect(folders.support.appendingPathComponent(name), as: "Support/\(name)", into: &items)
		}
		
		let database = folders.support.appendingPathComponent(folders.database)
		if files.fileExists(atPath: database.path) {
			let copy = work.appendingPathComponent(folders.database)
			try _copyDatabase(database, to: copy, model: model, keepsApps: contents.apps)
			try _collect(copy, as: "Support/\(folders.database)", into: &items)
		}
		
		let total = items.reduce(Int64(0)) { $0 + $1.0.size }
		try checkSpace(for: total, at: file.deletingLastPathComponent())
		
		let writer = try BackupWriter(file, password: password, rounds: rounds)
		do {
			let manifest = Manifest(version: version, identifier: identifier, date: Date(), contents: contents, size: total)
			try writer.add(BackupEntry(path: "manifest.json", kind: .file), data: JSONEncoder().encode(manifest))
			let settings = settings.filter { !skippedSettings.contains($0.key) }
			try writer.add(
				BackupEntry(path: "settings.plist", kind: .file),
				data: PropertyListSerialization.data(fromPropertyList: settings, format: .binary, options: 0)
			)
			
			var done: Int64 = 0
			for (entry, url) in items {
				guard entry.kind == .file else {
					try writer.add(entry)
					continue
				}
				try writer.add(entry, contentsOf: url) {
					done += $0
					try progress(min(1, Double(done) / Double(max(total, 1))))
				}
			}
			try writer.finish()
		} catch {
			writer.cancel()
			try? files.removeItem(at: file)
			throw error
		}
	}
	
	/// How much space the parts that can be left out take.
	static func sizes(in folders: Folders = Folders()) -> (apps: Int64, tweaks: Int64) {
		let apps = (Folders.apps + [Folders.archives]).map { StorageUsage.size(of: folders.documents.appendingPathComponent($0)) }
		return (apps.reduce(0, +), StorageUsage.size(of: folders.documents.appendingPathComponent(Folders.tweaks)))
	}
	
	static func checkSpace(for size: Int64, at folder: URL) throws {
		// Some to spare, as iOS and the database need a little too.
		let needed = size + 50_000_000
		let free = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
		// 0 means it couldn't tell.
		if let free, free > 0, free < needed { throw BackupFailure.noSpace(needed) }
	}
	
	// MARK: Collecting
	private static func _names(in folder: URL) throws -> [String] {
		guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
		return try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
	}
	
	private static func _collect(_ url: URL, as path: String, into items: inout [(BackupEntry, URL)]) throws {
		let files = FileManager.default
		// Doesn't follow links.
		let attributes = try files.attributesOfItem(atPath: url.path)
		let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue
		
		switch attributes[.type] as? FileAttributeType {
		case .typeDirectory?:
			items.append((BackupEntry(path: path, kind: .folder, mode: mode), url))
			for name in try _names(in: url) {
				try _collect(url.appendingPathComponent(name), as: "\(path)/\(name)", into: &items)
			}
		case .typeSymbolicLink?:
			let target = try files.destinationOfSymbolicLink(atPath: url.path)
			items.append((BackupEntry(path: path, kind: .link, target: target), url))
		case .typeRegular?:
			let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
			items.append((BackupEntry(path: path, kind: .file, size: size, mode: mode), url))
		default:
			break
		}
	}
	
	/// Copies it with what hasn't been moved into its main file yet.
	private static func _copyDatabase(_ source: URL, to copy: URL, model: NSManagedObjectModel, keepsApps: Bool) throws {
		let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
		try coordinator.replacePersistentStore(at: copy, destinationOptions: nil, withPersistentStoreFrom: source, sourceOptions: nil, ofType: NSSQLiteStoreType)
		
		// This way it's a single file.
		let store = try coordinator.addPersistentStore(
			ofType: NSSQLiteStoreType,
			configurationName: nil,
			at: copy,
			options: [
				NSSQLitePragmasOption: ["journal_mode": "DELETE"],
				NSMigratePersistentStoresAutomaticallyOption: true,
				NSInferMappingModelAutomaticallyOption: true,
			]
		)
		if !keepsApps {
			let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
			context.persistentStoreCoordinator = coordinator
			try context.performAndWait {
				// They'd be in the Library without their files.
				for entity in ["Signed", "Imported", "AppSourceMetadata"] where model.entitiesByName[entity] != nil {
					try context.fetch(NSFetchRequest<NSManagedObject>(entityName: entity)).forEach(context.delete)
				}
				try context.save()
			}
		}
		try coordinator.remove(store)
	}
}
