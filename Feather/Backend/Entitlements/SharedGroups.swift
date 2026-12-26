//
//  SharedGroups.swift
//  Feather
//

import Foundation

/// Finds the app groups an app shares its data through.
enum SharedGroups {
	struct Group: Identifiable, Hashable {
		var id: String { name }
		let name: String
		/// Whether it was only found in the app's code, as its signature doesn't list any.
		let isFromCode: Bool
	}
	
	static let key = "com.apple.security.application-groups"
	
	/// The groups an app and its extensions were signed with or, if there aren't any,
	/// names in their code that look like one. That's slow for large apps.
	static func find(in app: URL, entitlements: (URL) -> [String: Any]?) -> [Group] {
		let executables = _executables(in: app)
		
		let signed = Set(executables.flatMap { entitlements($0)?[key] as? [String] ?? [] })
		if !signed.isEmpty {
			return signed.sorted().map { Group(name: $0, isFromCode: false) }
		}
		
		let named = executables.reduce(into: Set<String>()) { names, url in
			guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return }
			names.formUnion(self.names(in: data))
		}
		return named.sorted().map { Group(name: $0, isFromCode: true) }
	}
	
	private static func _executables(in app: URL) -> [URL] {
		let bundles = [app] + ["PlugIns", "Extensions"].flatMap { folder in
			(try? FileManager.default.contentsOfDirectory(
				at: app.appendingPathComponent(folder),
				includingPropertiesForKeys: nil
			)) ?? []
		}.filter { $0.pathExtension == "appex" }
		
		return bundles.compactMap { bundle in
			guard
				let info = NSDictionary(contentsOf: bundle.appendingPathComponent("Info.plist")),
				let name = info["CFBundleExecutable"] as? String
			else {
				return nil
			}
			return bundle.appendingPathComponent(name)
		}
	}
	
	/// Whole strings such as `group.com.example.app`.
	static func names(in data: Data) -> Set<String> {
		let start = Data("group.".utf8)
		var names = Set<String>()
		var position = data.startIndex
		
		while let found = data.range(of: start, in: position..<data.endIndex) {
			position = found.upperBound
			
			// Not the end of another word, nor part of a sentence.
			if found.lowerBound > data.startIndex, (0x20..<0x7F).contains(data[found.lowerBound - 1]) { continue }
			
			let limit = min(position + 150, data.endIndex)
			guard let end = data[position..<limit].firstIndex(of: 0) else { continue }
			let rest = data[position..<end]
			
			let isName = rest.allSatisfy { byte in
				switch byte {
				case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
				     UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "."), UInt8(ascii: "-"), UInt8(ascii: "_"):
					true
				default:
					false
				}
			}
			// Apple's own aren't the app's.
			if
				isName, rest.contains(UInt8(ascii: ".")), rest.last != UInt8(ascii: "."),
				!rest.starts(with: Data("com.apple.".utf8))
			{
				names.insert("group." + String(decoding: rest, as: UTF8.self))
			}
		}
		return names
	}
}
