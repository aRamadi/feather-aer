//
//  AppExtension.swift
//  Feather
//

import Foundation

/// A widget, Top Shelf or other extension that comes inside an app.
struct AppExtension: Identifiable, Hashable {
	var id: URL { url }
	let url: URL
	let name: String
	let identifier: String
	let executable: URL?
	
	static func all(in app: URL) -> [AppExtension] {
		var bundles: [URL] = []
		for folder in ["PlugIns", "Extensions"] {
			let items = try? FileManager.default.contentsOfDirectory(
				at: app.appendingPathComponent(folder),
				includingPropertiesForKeys: nil
			)
			bundles += (items ?? []).filter { $0.pathExtension == "appex" }
		}
		bundles.sort { $0.lastPathComponent < $1.lastPathComponent }
		return bundles.map(AppExtension.init(bundle:))
	}
	
	private init(bundle: URL) {
		let info = NSDictionary(contentsOf: bundle.appendingPathComponent("Info.plist"))
		url = bundle
		name = bundle.deletingPathExtension().lastPathComponent
		identifier = info?["CFBundleIdentifier"] as? String ?? ""
		executable = (info?["CFBundleExecutable"] as? String).map { bundle.appendingPathComponent($0) }
	}
	
	/// What it's called once the app is signed as `new`, the same way signing does it.
	func identifier(replacing old: String?, with new: String?) -> String {
		guard let old, let new, !old.isEmpty else { return identifier }
		return identifier.replacingOccurrences(of: old, with: new)
	}
}
