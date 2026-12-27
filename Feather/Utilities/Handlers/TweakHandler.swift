//
//  DylibHandler.swift
//  feather
//
//  Created by samara on 8/17/24.
//  Copyright (c) 2024 Samara M (khcrysalis)
//

import Foundation
import Zsign
import OSLog

class TweakHandler {
	private let _fileManager = FileManager.default
	private var _urlsToInject: [URL] = []
	private var _directoriesToCheck: [URL] = []
	/// Which .deb each folder in there came from.
	private var _debs: [URL: String] = [:]
	private var _injectedDylibNames: [String] = []
	/// Extensions a tweak couldn't be added to. The app itself still works without it there.
	private(set) var skippedExtensions: [String] = []

	/// Called with what happens, for the log.
	var log: (String, InstallLog.Level) -> Void = { _, _ in }

	private let _app: URL
	private var _options: Options
	private var _urls: [URL]

	init(
		app: URL,
		options: Options = OptionsManager.shared.options
	) {
		self._app = app
		self._options = options
		self._urls = options.injectionFiles
	}
	
	private func _checkEllekit() async throws {
		let frameworksPath = _app.appendingPathComponent("Frameworks").appendingPathComponent("CydiaSubstrate.framework")

		func addEllekit() async throws {
			if let ellekitURL = Bundle.main.url(forResource: "ellekit", withExtension: "deb") {
				self._urls.insert(ellekitURL, at: 0)
				log("Adding ElleKit, which most tweaks need", .step)
			} else {
				log("ElleKit is missing from Risha, so tweaks that need it won't work", .warning)
			}
			
			try _fileManager.createDirectoryIfNeeded(at: _app.appendingPathComponent("Frameworks"))
		}
		// we should check if CydiaSubstrate.framework exists, if it doesn't
		// just add ellekit
		// experiment_replaceSubstrateWithEllekit:
		// 	for this version, we need to replace CydiaSubstrate.framework with
		//	our own version containing ElleKit
		// other:
		// 	just return if it exists, should work fine
		if _fileManager.fileExists(atPath: frameworksPath.path) {
			if _options.experiment_replaceSubstrateWithEllekit {
				log("Replacing the app's CydiaSubstrate with ElleKit", .step)
				try _fileManager.removeFileIfNeeded(at: frameworksPath)
				try await addEllekit()
			} else {
				log("The app already has CydiaSubstrate, so ElleKit isn't added", .detail)
				return
			}
		} else {
			// Resources and extensions don't need it.
			guard _urls.contains(where: { !["bundle", "appex"].contains($0.pathExtension.lowercased()) }) else { return }
			try await addEllekit()
		}
	}

	public func getInputFiles() async throws {
		Logger.misc.info("Attempting to inject")
		
		_urls = _urls.flatMap { url -> [URL] in
			guard TweakLibrary.kind(of: url) == .group else { return [url] }
			let files = TweakLibrary.files(in: url)
			if files.isEmpty {
				log("\(url.lastPathComponent) is empty, so there's nothing to add from it", .warning)
			} else {
				log("\(url.lastPathComponent) has \(files.map(\.lastPathComponent).joined(separator: ", "))", .detail)
			}
			return files
		}
		
		if !_options.experiment_replaceSubstrateWithEllekit {
			guard !_urls.isEmpty else { return }
		}

		try await _checkEllekit()

		let baseTmpDir = _fileManager.temporaryDirectory.appendingPathComponent("FeatherTweak_\(UUID().uuidString)")
		try _fileManager.createDirectoryIfNeeded(at: baseTmpDir)
		defer { try? _fileManager.removeItem(at: baseTmpDir) }
		
		// check for appropriate files, if theres debs
		// it will extract then add a url, if theres no url, i.e.
		// you haven't added a deb, it will skip
		for url in _urls {
			log("Tweak: \(url.lastPathComponent)", .step)
			switch url.pathExtension.lowercased() {
			case "framework" where url.lastPathComponent == "CydiaSubstrate.framework":
				// Tweaks often come with one, which doesn't work without a jailbreak.
				log("Left out \(url.lastPathComponent), as ElleKit takes its place", .detail)
			case "dylib", "framework", "bundle", "appex":
				// It's moved into the app, and this one is kept for other apps.
				let folder = baseTmpDir.appendingPathComponent(UUID().uuidString)
				try _fileManager.createDirectoryIfNeeded(at: folder)
				let copy = folder.appendingPathComponent(url.lastPathComponent)
				try _fileManager.copyItem(at: url, to: copy)
				try await _handleExtractedDirectoryContents(at: [copy], isChosen: true)
			case "deb":
				try await _handleDeb(at: url, baseTmpDir: baseTmpDir)
			default:
				throw TweakError.unsupported(url.lastPathComponent)
			}
		}
		
		// check contents of data.tar's extracted from debs
		if !_directoriesToCheck.isEmpty {
			try await _handleDirectories(at: _directoriesToCheck)
			if !_urlsToInject.isEmpty {
				try await _handleExtractedDirectoryContents(at: _urlsToInject)
			}
		}

		// inject into all extensions if enabled
		if _options.injectIntoExtensions && !_injectedDylibNames.isEmpty {
			_injectIntoAllExtensions(dylibNames: _injectedDylibNames)
		}
	}
	
	// finally, handle extracted contents
	/// - Parameter isChosen: Whether they were chosen themselves, and so take the place of what the app has.
	private func _handleExtractedDirectoryContents(at urls: [URL], isChosen: Bool = false) async throws {
		for url in urls {
			switch url.pathExtension.lowercased() {
			case "dylib":
				try await _handleDylib(at: url)
			case "framework":
				guard !isChosen || Bundle(url: url)?.executableURL != nil else {
					throw TweakError.empty(url.lastPathComponent)
				}
				let destinationURL = _app.appendingPathComponent("Frameworks").appendingPathComponent(url.lastPathComponent)
				try _place(url, at: destinationURL, isReplacing: isChosen)
				try await _handleDylib(framework: destinationURL)
			case "bundle":
				let destinationURL = _app.appendingPathComponent(url.lastPathComponent)
				try _place(url, at: destinationURL, isReplacing: isChosen)
				log("Added \(url.lastPathComponent)", isChosen ? .success : .detail)
			case "appex":
				try _handleExtension(at: url)
			default:
				log("Skipped \(url.lastPathComponent), which isn't something Risha can add", .warning)
			}
		}
	}
	
	private func _place(_ url: URL, at destination: URL, isReplacing: Bool) throws {
		try _fileManager.createDirectoryIfNeeded(at: destination.deletingLastPathComponent())
		if _fileManager.fileExists(atPath: destination.path) {
			guard isReplacing else {
				log("The app already has \(url.lastPathComponent), so its own is kept", .detail)
				return
			}
			try _fileManager.removeItem(at: destination)
			log("Replacing the \(url.lastPathComponent) the app already has", .detail)
		}
		try _fileManager.moveItem(at: url, to: destination)
	}
	
	/// Adds an extension. iOS only installs it if its ID starts with the app's.
	private func _handleExtension(at url: URL) throws {
		let infoURL = url.appendingPathComponent("Info.plist")
		guard
			let info = NSDictionary(contentsOf: infoURL)?.mutableCopy() as? NSMutableDictionary,
			let name = info["CFBundleExecutable"] as? String,
			_fileManager.fileExists(atPath: url.appendingPathComponent(name).path)
		else {
			throw TweakError.empty(url.lastPathComponent)
		}
		guard
			let app = NSDictionary(contentsOf: _app.appendingPathComponent("Info.plist"))?["CFBundleIdentifier"] as? String,
			!app.isEmpty
		else {
			throw TweakError.notInjected(url.lastPathComponent)
		}
		
		let destination = _app.appendingPathComponent("PlugIns").appendingPathComponent(url.lastPathComponent)
		let taken = Set(_discoverAppExtensions()
			.filter { $0.lastPathComponent != url.lastPathComponent }
			.compactMap { NSDictionary(contentsOf: $0.appendingPathComponent("Info.plist"))?["CFBundleIdentifier"] as? String })
		
		let old = info["CFBundleIdentifier"] as? String ?? ""
		var identifier = old
		if !old.hasPrefix(app + ".") {
			let last = old.split(separator: ".").last.map(String.init) ?? url.deletingPathExtension().lastPathComponent
			let allowed = last.unicodeScalars.filter { $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil || $0 == "-") }
			let suffix = String(String.UnicodeScalarView(allowed))
			identifier = "\(app).\(suffix.isEmpty ? "extension" : suffix)"
		}
		let base = identifier
		var number = 2
		while taken.contains(identifier) {
			identifier = "\(base)\(number)"
			number += 1
		}
		info["CFBundleIdentifier"] = identifier
		guard info.write(to: infoURL, atomically: true) else {
			throw TweakError.notInjected(url.lastPathComponent)
		}
		// Which a .zip doesn't always keep.
		try _fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.appendingPathComponent(name).path)
		
		try _place(url, at: destination, isReplacing: true)
		log("Added \(url.lastPathComponent) as \(identifier)", .success)
	}
	
	// Inject imported dylib file
	private func _handleDylib(at url: URL) async throws {
		var destinationURL = _app
		var injectFolder = _options.injectFolder
		
		// check for "/Frameworks/", then append the destinationUrl
		if _options.injectFolder == .frameworks {
			destinationURL = destinationURL.appendingPathComponent("Frameworks")
		}
		
		// We check for "@rpath" and "/Frameworks/", if they're both enabled force
		// the inject folder to be root "/" instead, as the @rpath is already in
		// frameworks
		if
			_options.injectPath == .rpath && _options.injectFolder == .frameworks
		{
			injectFolder = .root
		}
		
		destinationURL = destinationURL.appendingPathComponent(url.lastPathComponent)
		
		
		// The app has an older one if it was signed with it before.
		try _fileManager.removeFileIfNeeded(at: destinationURL)
		try _fileManager.moveFileIfNeeded(from: url, to: destinationURL)
		
		guard let appexe = Bundle(url: _app)?.executableURL else {
			throw TweakError.notInjected(url.lastPathComponent)
		}
		
		// change paths because some tweaks hardlink, which is not ideal.
		// this is not a good solution, at most this would work for basic tweaks
		// we recommend you use newer theos to compile, and make sure it works
		// using the ellekit framework
		_ = Zsign.changeDylibPath(
			appExecutable: destinationURL.path,
			for: "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
			with: "@rpath/CydiaSubstrate.framework/CydiaSubstrate"
		)
		// inject if there's a valid app main executable
		guard _inject(
			into: appexe,
			path: "\(_options.injectPath.rawValue)\(injectFolder.rawValue)\(destinationURL.lastPathComponent)"
		) else {
			throw TweakError.notInjected(url.lastPathComponent)
		}

		log("Added \(url.lastPathComponent), and the app loads it", .success)
		_injectedDylibNames.append(destinationURL.lastPathComponent)
	}
	
	/// Makes a program load a library, and logs why if it can't.
	private func _inject(into executable: URL, path: String, failure: InstallLog.Level = .error) -> Bool {
		var reasons: [String] = []
		let isAdded = Zsign.logging { isError, message in
			guard isError else { return }
			reasons += SignerMessage.lines(from: message, isError: true).map(\.text)
		} _: {
			Zsign.injectDyLib(appExecutable: executable.path, with: path)
		}
		if !isAdded {
			let reason = reasons.first ?? "The program couldn't be changed."
			log("\(executable.lastPathComponent) can't load \(path): \(reason)", failure)
		}
		return isAdded
	}
	
	// Inject imported framework dir
	private func _handleDylib(framework: URL) async throws {
		guard
			let fexe = Bundle(url: framework)?.executableURL,
			let appexe = Bundle(url: _app)?.executableURL
		else {
			throw TweakError.notInjected(framework.lastPathComponent)
		}
		
		// change paths because some tweaks hardlink, which is not ideal.
		// this is not a good solution, at most this would work for basic tweaks
		// we recommend you use newer theos to compile, and make sure it works
		// using the ellekit framework
		_ = Zsign.changeDylibPath(
			appExecutable: fexe.path,
			for: "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
			with: "@rpath/CydiaSubstrate.framework/CydiaSubstrate"
		)
		// inject if there's a valid app main executable
		guard _inject(
			into: appexe,
			path: "@executable_path/Frameworks/\(framework.lastPathComponent)/\(fexe.lastPathComponent)"
		) else {
			throw TweakError.notInjected(framework.lastPathComponent)
		}
		log("Added \(framework.lastPathComponent), and the app loads it", .success)
	}
	
	// Extracy imported deb file
	private func _handleDeb(at url: URL, baseTmpDir: URL) async throws {
		let uniqueSubDir = baseTmpDir.appendingPathComponent(UUID().uuidString)
		try _fileManager.createDirectoryIfNeeded(at: uniqueSubDir)
		
		// I don't particularly like this code
		// but it somehow works well enough,
		// do note large lzma's are slow as hell
		
		let handler = AR(with: url)
		let arFiles = try await handler.extract()
		
		let checked = _directoriesToCheck.count
		for arFile in arFiles {
			let outputPath = uniqueSubDir.appendingPathComponent(arFile.name)
			try arFile.content.write(to: outputPath)
			
			if ["data.tar.lzma", "data.tar.gz", "data.tar.xz", "data.tar.bz2"].contains(arFile.name) {
				var fileToProcess = outputPath
				try extractFile(at: &fileToProcess)
				try extractFile(at: &fileToProcess)
				_directoriesToCheck.append(fileToProcess)
				_debs[fileToProcess] = url.lastPathComponent
			}
		}
		if _directoriesToCheck.count == checked {
			throw TweakError.empty(url.lastPathComponent)
		}
	}
	
	// Read extracted deb file, locate all neccessary contents to copy over to the .app
	private func _handleDirectories(at urls: [URL]) async throws {
		enum DirectoryType: String {
			case frameworks = "Frameworks"
			case dynamicLibraries = "MobileSubstrate/DynamicLibraries"
			case applicationSupport = "Application Support"
		}
		
		let directoryPaths: [DirectoryType: [String]] = [
			.frameworks: ["Library/Frameworks/", "var/jb/Library/Frameworks/"],
			.dynamicLibraries: ["Library/MobileSubstrate/DynamicLibraries/", "var/jb/Library/MobileSubstrate/DynamicLibraries/"],
			.applicationSupport: ["Library/Application Support/", "var/jb/Library/Application Support/"]
		]
				
		for baseURL in urls {
			let found = _urlsToInject.count
			for (directoryType, paths) in directoryPaths {
				for path in paths {
					let directoryURL = baseURL.appendingPathComponent(path)
					
					guard _fileManager.fileExists(atPath: directoryURL.path) else {
						Logger.misc.warning("Directory does not exist: \(directoryURL.path). Skipping.")
						continue
					}
					
					switch directoryType {
					case .dynamicLibraries:
						let dylibFiles = try await _locateDylibFiles(in: directoryURL)
						_urlsToInject.append(contentsOf: dylibFiles)
						
					case .frameworks:
						let frameworkDirectories = try await _locateFrameworkDirectories(in: directoryURL)
						_urlsToInject.append(contentsOf: frameworkDirectories)
						
					case .applicationSupport:
						try await _searchForBundles(in: directoryURL)
					}
				}
			}
			if _urlsToInject.count == found, let name = _debs[baseURL] {
				throw TweakError.empty(name)
			} else if let name = _debs[baseURL] {
				let files = _urlsToInject[found...].map(\.lastPathComponent).joined(separator: ", ")
				log("\(name) has \(files)", .detail)
			}
		}
	}

	// Discovers all .appex bundles in the app's PlugIns and Extensions directories
	private func _discoverAppExtensions() -> [URL] {
		var extensions: [URL] = []
		
		let plugInsPath = _app.appendingPathComponent("PlugIns")
		let extensionsPath = _app.appendingPathComponent("Extensions")
		
		for directory in [plugInsPath, extensionsPath] {
			guard _fileManager.fileExists(atPath: directory.path) else { continue }
			
			do {
				let contents = try _fileManager.contentsOfDirectory(
					at: directory,
					includingPropertiesForKeys: nil,
					options: [.skipsHiddenFiles]
				)
				
				let appexBundles = contents.filter { url in
					url.pathExtension.lowercased() == "appex" && url.hasDirectoryPath
				}
				
				extensions.append(contentsOf: appexBundles)
			} catch {
				Logger.misc.warning("Failed to enumerate \(directory.path): \(error.localizedDescription)")
			}
		}
		
		return extensions
	}

	// Injects a dylib into an extension's executable
	private func _injectIntoExtension(extensionURL: URL, dylibName: String) {
		guard 
			let extensionBundle = Bundle(url: extensionURL),
			let extensionExecutable = extensionBundle.executableURL 
		else {
			log("Skipped \(extensionURL.lastPathComponent), which couldn't be read", .warning)
			return
		}
		
		var injectFolder = _options.injectFolder
		if _options.injectPath == .rpath && _options.injectFolder == .frameworks {
			injectFolder = .root
		}
		
		let injectPath: String
		if _options.injectPath == .rpath {
			injectPath = "@rpath/\(dylibName)"
		} else {
			if injectFolder == .frameworks {
				injectPath = "@executable_path/../../Frameworks/\(dylibName)"
			} else {
				injectPath = "@executable_path/../../\(dylibName)"
			}
		}
		
		let success = _inject(into: extensionExecutable, path: injectPath, failure: .warning)
		
		if success {
			log("\(extensionURL.lastPathComponent) loads \(dylibName) too", .detail)
		} else {
			log("\(dylibName) couldn't be added to \(extensionURL.lastPathComponent)", .warning)
			if !skippedExtensions.contains(extensionURL.lastPathComponent) {
				skippedExtensions.append(extensionURL.lastPathComponent)
			}
		}
	}

	// Injects all dylibs into all discovered extensions
	private func _injectIntoAllExtensions(dylibNames: [String]) {
		let extensions = _discoverAppExtensions()

		guard !extensions.isEmpty else {
			Logger.misc.info("No app extensions found for injection")
			return
		}

		Logger.misc.info("Found \(extensions.count) app extension(s) for injection")

		for extensionURL in extensions {
			for dylibName in dylibNames {
				_injectIntoExtension(extensionURL: extensionURL, dylibName: dylibName)
			}
		}
	}
}

// MARK: - Find correct files in debs
extension TweakHandler {
	private func _searchForBundles(in directory: URL) async throws {
		let fileManager = FileManager.default
		let allFiles = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])

		let bundleDirectories = allFiles.filter { url in
			let attributes = try? fileManager.attributesOfItem(atPath: url.path)
			let isSymlink = attributes?[.type] as? FileAttributeType == .typeSymbolicLink
			return url.pathExtension.lowercased() == "bundle" && url.hasDirectoryPath && !isSymlink
		}
		
		for bundleURL in bundleDirectories {
			_urlsToInject.append(bundleURL)
		}
		
		let directoriesToSearch = allFiles.filter { url in
			let attributes = try? fileManager.attributesOfItem(atPath: url.path)
			let isSymlink = attributes?[.type] as? FileAttributeType == .typeSymbolicLink
			return url.hasDirectoryPath && !bundleDirectories.contains(url) && !isSymlink
		}
		
		for dirURL in directoriesToSearch {
			try await _searchForBundles(in: dirURL)
		}
	}

	private func _locateDylibFiles(in directory: URL) async throws -> [URL] {
		let fileManager = FileManager.default
		let files = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [])

		let dylibFiles = files.filter { url in
			let attributes = try? fileManager.attributesOfItem(atPath: url.path)
			let isSymlink = attributes?[.type] as? FileAttributeType == .typeSymbolicLink
			return url.pathExtension.lowercased() == "dylib" && !isSymlink
		}
		
		return dylibFiles
	}

	private func _locateFrameworkDirectories(in directory: URL) async throws -> [URL] {
		let fileManager = FileManager.default
		let files = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])

		let frameworkDirectories = files.filter { url in
			let attributes = try? fileManager.attributesOfItem(atPath: url.path)
			let isSymlink = attributes?[.type] as? FileAttributeType == .typeSymbolicLink
			return url.pathExtension.lowercased() == "framework" && url.hasDirectoryPath && !isSymlink
		}
		
		return frameworkDirectories
	}
}

enum TweakHandlerError: Error {
	case unsupportedFileExtension(String)
	case decompressionFailed(String)
	case missingFile(String)
	case noAccess
}

// MARK: - Errors
enum TweakError: LocalizedError, Equatable {
	case notInjected(String)
	case empty(String)
	case unsupported(String)
	
	var errorDescription: String? {
		switch self {
		case .notInjected(let name):
			return .localized("The app wasn't signed, because this tweak couldn't be added to it:") + " \(name)\n\n"
				+ .localized("The app may not have room for more tweaks. Remove some, or sign it without this one.")
		case .empty(let name):
			return .localized("The app wasn't signed, because there's nothing in this file that Risha can add:") + " \(name)"
		case .unsupported(let name):
			return .localized("The app wasn't signed, because Risha can't add this kind of file:") + " \(name)"
		}
	}
}
