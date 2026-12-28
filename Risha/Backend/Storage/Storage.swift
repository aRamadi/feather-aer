//
//  Persistence.swift
//  Risha
//
//  Created by samara on 10.04.2025.
//

import CoreData
import Foundation

// MARK: - Storage
final class Storage: ObservableObject {
	static let shared = Storage()
	let container: NSPersistentContainer
	
	static let name = "Risha"
	
	/// Why the database couldn't be opened. Nothing is saved until it is.
	@Published private(set) var problem: StoreLoader.Problem?

	init(inMemory: Bool = false) {
		container = NSPersistentContainer(name: Self.name)

		if inMemory {
			container.persistentStoreDescriptions.first?.url =
				URL(fileURLWithPath: "/dev/null")
		} else if let store = container.persistentStoreDescriptions.first, let folder = store.url?.deletingLastPathComponent() {
			store.url = folder.appendingPathComponent(OldNames.database(in: folder))
		}
		
		container.persistentStoreDescriptions.first?.shouldMigrateStoreAutomatically = true
		container.persistentStoreDescriptions.first?.shouldInferMappingModelAutomatically = true

		_opened(StoreLoader.load(container))
		container.viewContext.automaticallyMergesChangesFromParent = true
		container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
	}

	var context: NSManagedObjectContext {
		container.viewContext
	}
	
	func saveContext() {
		DispatchQueue.main.async {
			if self.context.hasChanges {
				try? self.context.save()
			}
		}
	}
	
	func clearContext<T: NSManagedObject>(request: NSFetchRequest<T>) {
		let deleteRequest = NSBatchDeleteRequest(fetchRequest: (request as? NSFetchRequest<NSFetchRequestResult>)!)
		_ = try? context.execute(deleteRequest)
	}
	
	func countContent<T: NSManagedObject>(for type: T.Type) -> String {
		let request = T.fetchRequest()
		return "\((try? context.count(for: request)) ?? 0)"
	}

	func retry() {
		guard problem != nil else { return }
		_opened(StoreLoader.reload(container))
	}
	
	/// Deletes the database and everything in it. Only when asked to.
	func startOver() {
		guard problem != nil else { return }
		_destroyStore(at: container.persistentStoreDescriptions.first?.url)
		_opened(StoreLoader.reload(container))
	}
	
	private func _opened(_ result: StoreLoader.Problem?) {
		if problem != result { problem = result }
		if result == nil { SelectedCertificate.migrate(from: getAllCertificates().map(\.uuid)) }
	}

	private func _destroyStore(at url: URL?) {
		guard let url else { return }

		let base = url.deletingPathExtension()
		let fm = FileManager.default

		let files = [
			base.appendingPathExtension("sqlite"),
			base.appendingPathExtension("sqlite-wal"),
			base.appendingPathExtension("sqlite-shm")
		]

		for file in files {
			try? fm.removeItem(at: file)
		}
		
		try? FileManager.default.removeFileIfNeeded(at: FileManager.default.signed)
		try? FileManager.default.removeFileIfNeeded(at: FileManager.default.unsigned)
		try? FileManager.default.removeFileIfNeeded(at: FileManager.default.certificates)
		SelectedCertificate.id = nil
	}
}
