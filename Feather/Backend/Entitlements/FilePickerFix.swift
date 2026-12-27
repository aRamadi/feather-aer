//
//  FilePickerFix.swift
//  Feather
//

import Foundation
import Zsign

/// A library Feather comes with and adds to apps. It's compressed so that it isn't seen
/// as part of Feather's own code.
enum AddedLibrary {
	static func data(from url: URL?) -> Data? {
		guard let url, let compressed = NSData(contentsOf: url) else { return nil }
		return (try? compressed.decompressed(using: .zlib)) as Data?
	}
}

/// Lets an app read the files picked in it, by giving it copies. See `FilePickerFix.m`.
enum FilePickerFix {
	enum Failure: LocalizedError {
		case missingLibrary
		case notAdded(String)
		
		var errorDescription: String? {
			switch self {
			case .missingLibrary:
				"The library for Fix File Picker is missing from Feather."
			case .notAdded(let name):
				"Fix File Picker couldn't be added to \(name), which may not have room for it. Turn it off to sign the app."
			}
		}
	}
	
	/// Short, as programs can have very little room for another library.
	private static let _name = "FPF.dylib"
	
	/// - Returns: The extensions it couldn't be added to.
	static func add(to app: URL, library: URL?, includingExtensions: Bool) throws -> [String] {
		guard let data = AddedLibrary.data(from: library) else { throw Failure.missingLibrary }
		guard try _add(data, to: app) else { throw Failure.notAdded(app.lastPathComponent) }
		guard includingExtensions else { return [] }
		return try AppExtension.all(in: app).map(\.url)
			.filter { try !_add(data, to: $0) }
			.map(\.lastPathComponent)
	}
	
	private static func _add(_ library: Data, to bundle: URL) throws -> Bool {
		guard
			let info = NSDictionary(contentsOf: bundle.appendingPathComponent("Info.plist")),
			let executable = info["CFBundleExecutable"] as? String,
			Zsign.injectDyLib(
				appExecutable: bundle.appendingPathComponent(executable).path,
				with: "@loader_path/\(_name)"
			)
		else {
			return false
		}
		try library.write(to: bundle.appendingPathComponent(_name))
		return true
	}
}
