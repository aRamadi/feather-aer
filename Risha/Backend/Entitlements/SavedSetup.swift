//
//  SavedSetup.swift
//  Feather
//

import Foundation

/// Every option an app was last signed with, to sign its next version the same way.
/// Each belongs to a record in the signing history, and is deleted along with it.
struct SavedSetup {
	var options: Options
	var icon: Data?
	/// Tweaks that weren't in Saved Tweaks, or aren't anymore, so they can't be added again.
	var missingTweaks: [String] = []
	
	static let folder = URL.applicationSupportDirectory.appendingPathComponent("SigningSetups", isDirectory: true)
	
	private struct Extras: Codable {
		var tweaks: [String]
		var otherTweaks: [String]
	}
	
	// MARK: Saving
	/// - Parameter tweaks: Where Saved Tweaks are. Where Risha's files are changes with updates, so only names are kept.
	static func save(_ options: Options, icon: Data?, for id: UUID, tweaks: URL, in folder: URL = folder) throws {
		let isSaved: (URL) -> Bool = { $0.deletingLastPathComponent().standardizedFileURL.path == tweaks.standardizedFileURL.path }
		let extras = Extras(
			tweaks: options.injectionFiles.filter(isSaved).map(\.lastPathComponent),
			otherTweaks: options.injectionFiles.filter { !isSaved($0) }.map(\.lastPathComponent)
		)
		let entitlements = try options.appEntitlementsFile.map { try Data(contentsOf: $0) }
		var options = options
		options.injectionFiles = []
		options.appEntitlementsFile = nil
		// These are about one version.
		options.appVersion = nil
		options.infoPlistChanges = _withoutVersion(options.infoPlistChanges)
		
		let own = folder.appendingPathComponent(id.uuidString, isDirectory: true)
		try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
		try JSONEncoder().encode(extras).write(to: own.appendingPathComponent("extras.json"), options: .atomic)
		try entitlements?.write(to: own.appendingPathComponent("app.entitlements"), options: .atomic)
		try icon?.write(to: own.appendingPathComponent("icon.png"), options: .atomic)
		// Last, as there's nothing to load without it.
		try JSONEncoder().encode(options).write(to: own.appendingPathComponent("options.json"), options: .atomic)
	}
	
	private static func _withoutVersion(_ changes: Data?) -> Data? {
		guard
			let changes,
			var values = try? PropertyListSerialization.propertyList(from: changes, format: nil) as? [String: Any]
		else {
			return changes
		}
		values["CFBundleShortVersionString"] = nil
		values["CFBundleVersion"] = nil
		return values.isEmpty ? nil : try? PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
	}
	
	// MARK: Loading
	static func load(for id: UUID, tweaks: URL, in folder: URL = folder) -> SavedSetup? {
		let own = folder.appendingPathComponent(id.uuidString, isDirectory: true)
		guard
			let data = try? Data(contentsOf: own.appendingPathComponent("options.json")),
			var options = try? Options.reading(data)
		else {
			return nil
		}
		let extras = (try? Data(contentsOf: own.appendingPathComponent("extras.json")))
			.flatMap { try? JSONDecoder().decode(Extras.self, from: $0) }
		let files = (extras?.tweaks ?? []).map { tweaks.appendingPathComponent($0) }
		options.injectionFiles = files.filter { FileManager.default.fileExists(atPath: $0.path) }
		let entitlements = own.appendingPathComponent("app.entitlements")
		if FileManager.default.fileExists(atPath: entitlements.path) { options.appEntitlementsFile = entitlements }
		
		return SavedSetup(
			options: options,
			icon: try? Data(contentsOf: own.appendingPathComponent("icon.png")),
			missingTweaks: files.filter { !options.injectionFiles.contains($0) }.map(\.lastPathComponent) + (extras?.otherTweaks ?? [])
		)
	}
	
	/// Deletes those whose record is gone.
	static func keep(only ids: Set<UUID>, in folder: URL = folder) {
		let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
		for name in names {
			guard let id = UUID(uuidString: name), !ids.contains(id) else { continue }
			try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
		}
	}
}
