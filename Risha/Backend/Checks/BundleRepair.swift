//
//  BundleRepair.swift
//  Risha
//

import Foundation

/// Fills in what iOS wants every app and extension to have. Some extensions leave it out,
/// and then iOS refuses the whole app.
enum BundleRepair {
	private static let _build = "CFBundleVersion"
	private static let _version = "CFBundleShortVersionString"
	private static let _name = "CFBundleName"
	private static let _displayName = "CFBundleDisplayName"
	
	/// Nothing that's there already is changed.
	/// - Returns: What was added, for the log.
	@discardableResult
	static func repair(_ app: URL) throws -> [String] {
		var added: [String] = []
		// Extensions get the same version as the app they're in.
		let main = try _repair(app, like: nil, added: &added)
		
		let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: [.isDirectoryKey])
		while let url = files?.nextObject() as? URL {
			guard
				["app", "appex"].contains(url.pathExtension.lowercased()),
				(try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
			else { continue }
			try _repair(url, like: main, added: &added)
		}
		return added
	}
	
	@discardableResult
	private static func _repair(_ bundle: URL, like app: [String: Any]?, added: inout [String]) throws -> [String: Any]? {
		let url = bundle.appendingPathComponent("Info.plist")
		var format = PropertyListSerialization.PropertyListFormat.binary
		guard
			let data = try? Data(contentsOf: url),
			var info = (try? PropertyListSerialization.propertyList(from: data, format: &format)) as? [String: Any]
		else { return nil }
		
		let count = added.count
		func add(_ key: String, _ value: String) {
			info[key] = value
			added.append("\(bundle.lastPathComponent) had no \(key), so it's now \(value)")
		}
		
		let build = _text(info[_build]), version = _text(info[_version])
		if build == nil { add(_build, _text(app?[_build]) ?? version ?? "1") }
		if version == nil { add(_version, _text(app?[_version]) ?? _text(info[_build]) ?? "1") }
		
		// The app itself always has a name, from its file if nothing else.
		if app != nil {
			let name = _text(info[_name]), displayName = _text(info[_displayName])
			let usual = bundle.deletingPathExtension().lastPathComponent
			if name == nil { add(_name, displayName ?? usual) }
			if displayName == nil { add(_displayName, name ?? usual) }
		}
		
		if added.count > count {
			// Only XML and binary can be written.
			try PropertyListSerialization
				.data(fromPropertyList: info, format: format == .xml ? .xml : .binary, options: 0)
				.write(to: url, options: .atomic)
		}
		return info
	}
	
	/// Some are numbers rather than text, which iOS doesn't take either.
	private static func _text(_ value: Any?) -> String? {
		guard let text = value as? String, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
		return text
	}
}
