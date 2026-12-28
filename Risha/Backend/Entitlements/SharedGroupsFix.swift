//
//  SharedGroupsFix.swift
//  Risha
//

import Foundation
import Zsign

/// Lets an app share data with its extensions when the certificate doesn't allow its app
/// group, by using one that's allowed instead. Some apps have its name in a property list,
/// which is changed. For names in their code, this adds a library that changes what they
/// ask the system for. See `SharedGroupsFix.m`.
enum SharedGroupsFix {
	enum Failure: LocalizedError {
		case noAllowedGroup
		case missingLibrary
		case notAdded(String)
		
		var errorDescription: String? {
			switch self {
			case .noAllowedGroup:
				"Your certificate doesn't allow any shared groups, so the app's shared data can't be fixed. Turn off Fix Shared App Data to sign it."
			case .missingLibrary:
				"The library for Fix Shared App Data is missing from Risha."
			case .notAdded(let name):
				"Fix Shared App Data couldn't be added to \(name), which may not have room for it. Turn it off to sign the app."
			}
		}
	}
	
	private static let _infoKey = "RishaSharedGroups"
	/// Short, as programs can have very little room for another library.
	private static let _name = "FSG.dylib"
	
	/// The groups an app that was fixed uses, or `nil` if it wasn't.
	static func groups(in info: NSDictionary) -> [String]? {
		(info[_infoKey] ?? info[OldNames.sharedGroupsKey]) as? [String]
	}
	
	/// The groups in some entitlements that an app can ask for by name.
	static func usableGroups(in entitlements: [String: Any]) -> [String] {
		(entitlements[SharedGroups.key] as? [String] ?? []).filter {
			$0.hasPrefix("group.") && !$0.contains("*")
		}
	}
	
	/// The groups to sign an app with: the allowed one to use in place of its own, then any
	/// of its own that are allowed. No others, as some apps use whichever they find.
	/// - Returns: `nil` if all of its own are allowed, so there's nothing to fix.
	static func groups(for names: [String], allowed: [String]) throws -> [String]? {
		guard let group = allowed.first else { throw Failure.noAllowedGroup }
		let kept = names.filter(allowed.contains)
		if !names.isEmpty, kept.count == names.count { return nil }
		return [group] + kept.filter { $0 != group }
	}
	
	/// - Parameters:
	///   - library: The compressed library, for the system the app is for.
	///   - names: The app's own groups.
	///   - groups: The ones it's going to be signed with. The first is used in place of others.
	static func add(to app: URL, library: URL?, names: [String], groups: [String]) throws {
		guard let group = groups.first else { throw Failure.noAllowedGroup }
		guard let data = AddedLibrary.data(from: library) else { throw Failure.missingLibrary }
		
		try _replace(Set(names).subtracting(groups), with: group, in: app)
		for bundle in [app] + AppExtension.all(in: app).map(\.url) {
			try _add(data, to: bundle, groups: groups)
		}
	}
	
	/// In every property list that has one.
	private static func _replace(_ names: Set<String>, with group: String, in app: URL) throws {
		guard !names.isEmpty, let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil) else { return }
		
		for case let url as URL in files where url.pathExtension == "plist" {
			var format = PropertyListSerialization.PropertyListFormat.xml
			guard
				let data = try? Data(contentsOf: url),
				let values = try? PropertyListSerialization.propertyList(from: data, format: &format)
			else {
				continue
			}
			
			var isChanged = false
			let changed = SharedGroups.replacing(in: values) { text in
				guard names.contains(text) else { return text }
				isChanged = true
				return group
			}
			if isChanged {
				try PropertyListSerialization.data(fromPropertyList: changed, format: format == .openStep ? .xml : format, options: 0)
					.write(to: url)
			}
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
		info[OldNames.sharedGroupsKey] = nil
		info[_infoKey] = groups
		try info.write(to: infoURL)
	}
}
