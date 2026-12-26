//
//  SharedGroupsFix.swift
//  Feather
//

import Foundation
import Zsign

/// Lets an app share data with its extensions when the certificate doesn't allow its app
/// group, by adding a library that uses one that's allowed. See `SharedGroupsFix.m`.
enum SharedGroupsFix {
	enum Failure: LocalizedError {
		case noAllowedGroup
		case noGroupFound
		case missingLibrary
		case notAdded(String)
		
		var errorDescription: String? {
			switch self {
			case .noAllowedGroup:
				"Your certificate doesn't allow any shared groups, so the app's shared data can't be fixed. Turn off Fix Shared App Data to sign it."
			case .noGroupFound:
				"No shared group was found in the app. Turn off Force the App's Shared Groups to sign it."
			case .missingLibrary:
				"The library for Fix Shared App Data is missing from Feather."
			case .notAdded(let name):
				"Fix Shared App Data couldn't be added to \(name), which may not have room for it. Turn it off to sign the app."
			}
		}
	}
	
	static let infoKey = "FeatherSharedGroups"
	/// Short, as programs can have very little room for another library.
	private static let _name = "FSG.dylib"
	
	/// The groups in some entitlements that an app can ask for by name.
	static func usableGroups(in entitlements: [String: Any]) -> [String] {
		(entitlements[SharedGroups.key] as? [String] ?? []).filter {
			$0.hasPrefix("group.") && !$0.contains("*")
		}
	}
	
	/// - Parameters:
	///   - library: The compressed library, for the system the app is for.
	///   - groups: The ones it's going to be signed with.
	static func add(to app: URL, library: URL?, groups: [String]) throws {
		guard !groups.isEmpty else { throw Failure.noAllowedGroup }
		guard
			let library,
			let compressed = NSData(contentsOf: library),
			let data = (try? compressed.decompressed(using: .zlib)) as Data?
		else {
			throw Failure.missingLibrary
		}
		
		for bundle in [app] + AppExtension.all(in: app).map(\.url) {
			try _add(data, to: bundle, groups: groups)
		}
	}
	
	private static func _add(_ library: Data, to bundle: URL, groups: [String]) throws {
		let infoURL = bundle.appendingPathComponent("Info.plist")
		guard
			let info = NSMutableDictionary(contentsOf: infoURL),
			let executable = info["CFBundleExecutable"] as? String,
			Zsign.injectDyLib(
				appExecutable: bundle.appendingPathComponent(executable).path,
				with: "@loader_path/\(_name)"
			)
		else {
			throw Failure.notAdded(bundle.lastPathComponent)
		}
		try library.write(to: bundle.appendingPathComponent(_name))
		info[infoKey] = groups
		try info.write(to: infoURL)
	}
}
