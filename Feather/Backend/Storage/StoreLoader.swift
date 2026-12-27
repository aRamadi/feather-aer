//
//  StoreLoader.swift
//  Feather
//

import CoreData

/// Opens the database without ever deleting it by itself.
enum StoreLoader {
	struct Problem: Equatable {
		/// The file itself is broken, so trying again won't help.
		let isDamaged: Bool
		let isFull: Bool
		let message: String
	}
	
	/// - Returns: What went wrong, or `nil` if it opened. If it didn't, an empty one in memory
	///   takes its place so the rest of Feather has something to read.
	static func load(_ container: NSPersistentContainer) -> Problem? {
		var failure: Error?
		container.loadPersistentStores { _, error in
			if let error { failure = error }
		}
		guard let failure else { return nil }
		
		_ = try? container.persistentStoreCoordinator.addPersistentStore(
			ofType: NSInMemoryStoreType,
			configurationName: nil,
			at: nil
		)
		return problem(from: failure as NSError)
	}
	
	/// Tries again after `load` failed.
	static func reload(_ container: NSPersistentContainer) -> Problem? {
		container.viewContext.reset()
		let coordinator = container.persistentStoreCoordinator
		for store in coordinator.persistentStores {
			try? coordinator.remove(store)
		}
		return load(container)
	}
	
	static func problem(from error: NSError) -> Problem {
		let code = _sqliteCode(in: error)
		return Problem(
			// SQLITE_CORRUPT and SQLITE_NOTADB.
			isDamaged: code == 11 || code == 26,
			// SQLITE_FULL.
			isFull: code == 13 || (error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError),
			message: "\(error.localizedDescription) (\(error.domain) \(error.code)\(code.map { ", SQLite \($0)" } ?? ""))"
		)
	}
	
	private static func _sqliteCode(in error: NSError) -> Int? {
		if let code = (error.userInfo[NSSQLiteErrorDomain] as? NSNumber)?.intValue { return code & 0xFF }
		if error.domain == NSSQLiteErrorDomain { return error.code & 0xFF }
		return (error.userInfo[NSUnderlyingErrorKey] as? NSError).flatMap(_sqliteCode)
	}
}
