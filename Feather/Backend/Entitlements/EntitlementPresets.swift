//
//  EntitlementPresets.swift
//  Feather
//

import Foundation

struct EntitlementPreset: Codable, Identifiable, Equatable {
	var id = UUID()
	var name: String
	var data: Data
}

/// Entitlements saved to use again with other apps.
final class EntitlementPresets: ObservableObject {
	static let shared = EntitlementPresets()
	
	private static let _key = "Feather.entitlementPresets"
	
	@Published private(set) var all: [EntitlementPreset] = []
	
	private init() {
		if let data = UserDefaults.standard.data(forKey: Self._key) {
			all = (try? JSONDecoder().decode([EntitlementPreset].self, from: data)) ?? []
		}
	}
	
	/// Replaces the one with the same name, if there is one.
	func save(_ file: EntitlementsFile, as name: String) throws {
		let data = try file.xml()
		if let index = all.firstIndex(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
			all[index].name = name
			all[index].data = data
		} else {
			all.append(EntitlementPreset(name: name, data: data))
			all.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
		}
		_store()
	}
	
	func delete(_ preset: EntitlementPreset) {
		all.removeAll { $0.id == preset.id }
		_store()
	}
	
	private func _store() {
		UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self._key)
	}
}
