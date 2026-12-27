//
//  TweakLibrary.swift
//  Feather
//

import Foundation
import Zip

struct SavedTweak: Identifiable, Equatable {
	enum Kind: String, CaseIterable {
		case dylib, deb, framework, bundle, appex
		/// A folder of the others.
		case group
		
		/// By its name alone, as what's picked can't always be read yet.
		init?(name: String) {
			guard
				let kind = Kind(rawValue: (name as NSString).pathExtension.lowercased()),
				kind != .group
			else {
				return nil
			}
			self = kind
		}
		
		var isFolder: Bool { self != .dylib && self != .deb }
	}
	
	let url: URL
	let kind: Kind
	let size: Int64
	
	var id: String { name }
	var name: String { url.lastPathComponent }
}

/// Which apps a tweak is added to without choosing it.
struct TweakRule: Codable, Equatable {
	/// Every iPhone and iPad app, except Risha.
	var isForEveryApp = false
	/// Names by identifier.
	var apps: [String: String] = [:]
	
	var isOff: Bool { !isForEveryApp && apps.isEmpty }
	
	func matches(_ identifier: String?, isAppleTV: Bool) -> Bool {
		guard let identifier else { return isForEveryApp && !isAppleTV }
		if apps[identifier] != nil { return true }
		return isForEveryApp && !isAppleTV && !SelfUpdate.isRisha(identifier)
	}
}

enum TweakLibraryError: LocalizedError, Equatable {
	case nothing(String)
	case sameName(String)
	case exists(String)
	
	var errorDescription: String? {
		switch self {
		case .nothing:
			return .localized("There are no .dylib, .deb, .framework, .bundle or .appex files in it.")
		case .sameName(let name):
			return .localized("It has more than one file with this name, so choose the one you need yourself:") + " \(name)"
		case .exists(let name):
			return .localized("There's already one with this name:") + " \(name)"
		}
	}
}

/// Tweaks kept in Feather, to inject without having to find them in Files every time.
/// They're plain files and folders, so they can be added and removed in Files as well.
final class TweakLibrary: ObservableObject {
	static let shared = TweakLibrary(defaults: .standard)
	private static let _rulesKey = "Feather.tweakRules"
	
	/// Only changed on the main thread.
	@Published private(set) var all: [SavedTweak] = []
	/// By the tweak's name.
	@Published private(set) var rules: [String: TweakRule] = [:]
	
	let directory: URL
	private let _defaults: UserDefaults?
	private let _fileManager = FileManager.default
	
	/// - Parameter defaults: Where the rules are kept. What's in a group has none.
	init(
		directory: URL = URL.documentsDirectory.appendingPathComponent("Tweaks", isDirectory: true),
		defaults: UserDefaults? = nil
	) {
		self.directory = directory
		self._defaults = defaults
		if let data = defaults?.data(forKey: Self._rulesKey) {
			rules = (try? JSONDecoder().decode([String: TweakRule].self, from: data)) ?? [:]
		}
		reload()
	}
	
	// MARK: Reading
	
	/// Reads the folder again, as it can be changed in Files.
	func reload() {
		let found = Self._tweaks(in: directory)
		if found != all { all = found }
	}
	
	func has(_ name: String) -> Bool {
		_fileManager.fileExists(atPath: directory.appendingPathComponent(name).path)
	}
	
	/// The tweaks a file, group or other folder is made of.
	static func files(in url: URL) -> [URL] {
		guard kind(of: url) == .group else { return kind(of: url) == nil ? [] : [url] }
		return _names(in: url).flatMap { files(in: url.appendingPathComponent($0)) }
	}
	
	static func kind(of url: URL) -> SavedTweak.Kind? {
		let type = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
		let kind = SavedTweak.Kind(name: url.lastPathComponent)
		switch type {
		case .typeRegular?: return kind?.isFolder == false ? kind : nil
		case .typeDirectory?: return kind == nil ? .group : kind?.isFolder == true ? kind : nil
		// A link could lead anywhere.
		default: return nil
		}
	}
	
	private static func _names(in folder: URL) -> [String] {
		((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
			.filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
			.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
	}
	
	private static func _tweaks(in folder: URL) -> [SavedTweak] {
		_names(in: folder).compactMap { name in
			let plain = folder.appendingPathComponent(name, isDirectory: false)
			guard let kind = kind(of: plain) else { return nil }
			let url = folder.appendingPathComponent(name, isDirectory: kind.isFolder)
			return SavedTweak(url: url, kind: kind, size: _size(of: url, isFolder: kind.isFolder))
		}
	}
	
	private static func _size(of url: URL, isFolder: Bool) -> Int64 {
		let own = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int64 ?? 0
		guard isFolder else { return own }
		var total: Int64 = 0
		let files = FileManager.default.enumerator(atPath: url.path)
		while files?.nextObject() != nil {
			guard files?.fileAttributes?[.type] as? FileAttributeType == .typeRegular else { continue }
			total += files?.fileAttributes?[.size] as? Int64 ?? 0
		}
		return total
	}
	
	// MARK: Changing
	
	/// What a file is kept as. A .zip and a folder become a group.
	static func savedName(for file: URL) -> String {
		let name = file.lastPathComponent
		return SavedTweak.Kind(name: name) == nil ? _groupName(name) : name
	}
	
	/// Without the endings that would make it look like something else, such as in "A.framework.zip".
	private static func _groupName(_ name: String) -> String {
		var name = name.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
		while SavedTweak.Kind(name: name) != nil || (name as NSString).pathExtension.lowercased() == "zip" {
			name = (name as NSString).deletingPathExtension
		}
		while name.hasPrefix(".") { name.removeFirst() }
		return name.isEmpty ? .localized("Tweaks") : name
	}
	
	/// Keeps a copy of a file. One with the same name is replaced, so that an app that already
	/// has it gets the new one instead of both.
	@discardableResult
	func add(_ file: URL) throws -> URL {
		let hasAccess = file.startAccessingSecurityScopedResource()
		defer { if hasAccess { file.stopAccessingSecurityScopedResource() } }
		
		try _fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
		let name = Self.savedName(for: file)
		let isFolder = SavedTweak.Kind(name: name)?.isFolder ?? true
		let destination = directory.appendingPathComponent(name, isDirectory: isFolder)
		guard destination.standardizedFileURL.path != file.standardizedFileURL.path else { return destination }
		
		// Copied next to it first, so the old one is only lost once the new one is there.
		let new = directory.appendingPathComponent(".\(UUID().uuidString)", isDirectory: isFolder)
		do {
			if SavedTweak.Kind(name: name) == nil {
				try _makeGroup(from: file, at: new)
			} else {
				guard Self.kind(of: file) != nil else { throw TweakLibraryError.nothing(name) }
				try _fileManager.copyItem(at: file, to: new)
			}
			if _fileManager.fileExists(atPath: destination.path) {
				_ = try _fileManager.replaceItemAt(destination, withItemAt: new)
			} else {
				try _fileManager.moveItem(at: new, to: destination)
			}
		} catch {
			try? _fileManager.removeItem(at: new)
			throw error
		}
		reload()
		return destination
	}
	
	/// Only takes the tweaks from it, wherever they are in there.
	private func _makeGroup(from file: URL, at new: URL) throws {
		let unpacked = _fileManager.temporaryDirectory.appendingPathComponent("FeatherTweak_\(UUID().uuidString)", isDirectory: true)
		defer { try? _fileManager.removeItem(at: unpacked) }
		
		var source = file
		if file.pathExtension.lowercased() == "zip" {
			try _fileManager.createDirectory(at: unpacked, withIntermediateDirectories: true)
			try Zip.unzipFile(file, destination: unpacked, overwrite: true, password: nil)
			source = unpacked
		}
		
		let files = Self.files(in: source)
		guard !files.isEmpty else { throw TweakLibraryError.nothing(file.lastPathComponent) }
		
		try _fileManager.createDirectory(at: new, withIntermediateDirectories: true)
		var names: Set<String> = []
		for item in files {
			guard names.insert(item.lastPathComponent.lowercased()).inserted else {
				throw TweakLibraryError.sameName(item.lastPathComponent)
			}
			try _fileManager.copyItem(at: item, to: new.appendingPathComponent(item.lastPathComponent))
		}
	}
	
	/// Makes an empty group, to add tweaks to.
	func addGroup(named name: String) throws {
		let name = Self._groupName(name)
		guard !has(name) else { throw TweakLibraryError.exists(name) }
		try _fileManager.createDirectory(
			at: directory.appendingPathComponent(name, isDirectory: true),
			withIntermediateDirectories: true
		)
		reload()
	}
	
	func delete(_ tweak: SavedTweak) throws {
		try _fileManager.removeItem(at: tweak.url)
		setRule(TweakRule(), for: tweak)
		reload()
	}
	
	func deleteAll() {
		try? _fileManager.removeItem(at: directory)
		rules = [:]
		_defaults?.removeObject(forKey: Self._rulesKey)
		reload()
	}
	
	// MARK: Rules
	
	func setRule(_ rule: TweakRule, for tweak: SavedTweak) {
		guard let _defaults, rules[tweak.name, default: TweakRule()] != rule else { return }
		rules[tweak.name] = rule.isOff ? nil : rule
		_defaults.set(try? JSONEncoder().encode(rules), forKey: Self._rulesKey)
	}
	
	/// The tweaks an app gets without choosing them.
	func automatic(for identifier: String?, isAppleTV: Bool) -> [URL] {
		rules
			.filter { $0.value.matches(identifier, isAppleTV: isAppleTV) }
			.keys.sorted()
			.compactMap { name in
				// It may have been deleted in Files.
				guard let kind = Self.kind(of: directory.appendingPathComponent(name, isDirectory: false)) else { return nil }
				return directory.appendingPathComponent(name, isDirectory: kind.isFolder)
			}
	}
}
