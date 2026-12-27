//
//  SigningHandler.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import Foundation
import ZsignC
import UIKit
import OSLog

final class SigningHandler: NSObject {
	private let _fileManager = FileManager.default
	private let _uuid = UUID().uuidString
	private var _movedAppPath: URL?
	private var _sharedGroup: String?
	private var _allowedGroups: [String] = []
	private var _record: SigningRecord?
	// using uuid string is the best way to find the
	// app we want to sign, it does not matter what
	// type of app it is
	private var _app: AppInfoPresentable
	private var _options: Options
	private let _uniqueWorkDir: URL
	// the options struct is not gonna decode these so
	// we're just going to do this. If appicon is not
	// specified, we're not going to modify the app
	// icon. If the cert pair is not there, fallback
	// to adhoc signing (if the option is on, otherwise
	// throw an error
	var appIcon: UIImage?
	var appCertificate: CertificatePair?
	/// Called from a background thread with how much is done, from 0 to 1.
	var onProgress: ((Double) -> Void)?
	/// Called from a background thread with what happens, for the log.
	var log: (String, InstallLog.Level) -> Void = { _, _ in }
	/// Extensions the tweaks couldn't be added to.
	private(set) var skippedExtensions: [String] = []
	/// Whether it was left out because the app wouldn't open with it.
	private(set) var skippedIPhoneDuo = false
	
	init(app: AppInfoPresentable, options: Options = OptionsManager.shared.options) {
		self._app = app
		self._options = options
		self._uniqueWorkDir = _fileManager.temporaryDirectory
			.appendingPathComponent("FeatherSigning_\(_uuid)", isDirectory: true)
		super.init()
	}
	
	func copy() async throws {
		guard let appUrl = Storage.shared.getAppDirectory(for: _app) else {
			throw SigningFileHandlerError.appNotFound
		}

		try _fileManager.createDirectoryIfNeeded(at: _uniqueWorkDir)
		
		let movedAppURL = _uniqueWorkDir.appendingPathComponent(appUrl.lastPathComponent)
		
		try _fileManager.copyItem(at: appUrl, to: movedAppURL)
		_movedAppPath = movedAppURL
		Logger.misc.info("[\(self._uuid)] Moved Payload to: \(movedAppURL.path)")
		log("Copied the app's files", .step)
		onProgress?(0.05)
	}
	
	func modify() async throws {
		guard let movedAppPath = _movedAppPath else {
			throw SigningFileHandlerError.appNotFound
		}
		
		guard
			let infoDictionary = NSDictionary(
				contentsOf: movedAppPath.appendingPathComponent("Info.plist")
			)!.mutableCopy() as? NSMutableDictionary
		else {
			throw SigningFileHandlerError.infoPlistNotFound
		}
		
		if
			let identifier = _options.appIdentifier,
			let oldIdentifier = infoDictionary["CFBundleIdentifier"] as? String
		{
			if oldIdentifier != identifier { log("Changing the bundle ID from \(oldIdentifier) to \(identifier)", .step) }
			try await _modifyPluginIdentifiers(old: oldIdentifier, new: identifier, for: movedAppPath)
		}
		
		try await _modifyDict(using: infoDictionary, with: _options, to: movedAppPath)
		
		// Apple TV icons are layered, and not something we can make from a picture.
		if let icon = appIcon, !AppleTVCheck.isAppleTVApp(infoDictionary) {
			try await _modifyDict(using: infoDictionary, for: icon, to: movedAppPath)
			log("Changed the icon", .step)
		}
		
		if let name = _options.appName {
			try await _modifyLocalesForName(name, for: movedAppPath)
		}
		
		if !_options.removeFiles.isEmpty {
			try await _removeFiles(for: movedAppPath, from: _options.removeFiles)
		}
		
		try await _removePresetFiles(for: movedAppPath)
		try await _removeWatchIfNeeded(for: movedAppPath)
		
		if _options.experiment_supportLiquidGlass, !AppleTVCheck.isAppleTVApp(infoDictionary) {
			try await _locateMachosAndChangeToSDK26(for: movedAppPath)
		}
		
		// After that, as it's for a newer version.
		if _options.experiment_supportIPhoneDuo, !AppleTVCheck.isAppleTVApp(infoDictionary) {
			_supportIPhoneDuo(for: movedAppPath, info: infoDictionary)
		}
		
		if _options.experiment_replaceSubstrateWithEllekit {
			try await _inject(for: movedAppPath, with: _options)
		} else {
			if !_options.injectionFiles.isEmpty {
				try await _inject(for: movedAppPath, with: _options)
			}
		}
		
		// Apple TV has no files to pick.
		if _options.fixFilePicker, !AppleTVCheck.isAppleTVApp(infoDictionary) {
			let skipped = try FilePickerFix.add(
				to: movedAppPath,
				library: Bundle.main.url(forResource: "FilePickerFix-ios", withExtension: "z"),
				includingExtensions: _options.injectIntoExtensions
			)
			log("Added Fix File Picker", .step)
			skipped.forEach { log("Fix File Picker couldn't be added to \($0)", .warning) }
			skippedExtensions += skipped.filter { !skippedExtensions.contains($0) }
		}
		
		// iOS "26" (19) needs special treatment
		try await _locateMachosAndFixupArm64eSlice(for: movedAppPath)
		
		if let edited = _options.appEntitlementsFile {
			log("Using the edited entitlements", .step)
			try _fitEntitlements(edited)
		} else if _options.mergeEntitlements {
			log("Merging the app's entitlements with the certificate's", .step)
			try await _mergeEntitlements(for: movedAppPath, with: _options)
		}
		
		if _options.signingOption == .default, let appCertificate {
			if _options.fixSharedGroups {
				try _fixSharedGroups(
					for: movedAppPath,
					with: appCertificate,
					isAppleTV: AppleTVCheck.isAppleTVApp(infoDictionary)
				)
			}
			
			if _options.separateKeychain {
				try _separateKeychain(with: appCertificate)
			}
			
			let entitlements = try _entitlements(with: appCertificate).values
			for (name, key) in [("Shared groups", SharedGroups.key), ("Keychain groups", SigningRecord.keychainKey)] {
				let groups = entitlements[key] as? [String] ?? []
				log("\(name): \(groups.isEmpty ? "none" : groups.joined(separator: ", "))", .detail)
			}
			_record = SigningRecord(
				date: Date(),
				appIdentifier: _app.identifier,
				name: _app.name,
				version: _options.appVersion ?? _app.version,
				isAppleTV: AppleTVCheck.isAppleTVApp(infoDictionary),
				certificate: SigningRecord.name(of: appCertificate),
				certificateID: SigningRecord.id(of: appCertificate),
				signedIdentifier: _options.appIdentifier ?? _app.identifier,
				keychainGroups: entitlements[SigningRecord.keychainKey] as? [String] ?? [],
				sharedGroups: entitlements[SharedGroups.key] as? [String] ?? [],
				isFixed: _sharedGroup != nil
			)
		}
		
		onProgress?(0.1)
		let handler = ZsignHandler(appUrl: movedAppPath, options: _options, cert: appCertificate)
		handler.onProgress = { [onProgress] in onProgress?(0.1 + $0 * 0.88) }
		handler.log = log
		try await handler.disinject()
		
		if
			_options.signingOption == .default,
			appCertificate != nil
		{
			if let expiration = appCertificate?.expiration {
				let date = expiration.formatted(.iso8601.year().month().day())
				log(expiration < Date() ? "The certificate expired on \(date)" : "Signing with a certificate that expires on \(date)", expiration < Date() ? .warning : .step)
			}
			try await handler.sign()
//		} else if _options.signingOption == .adhoc {
//			try await handler.adhocSign()
		} else if _options.signingOption == .onlyModify {
			log("Not signing it, only changing it", .step)
		} else {
			throw SigningFileHandlerError.missingCertifcate
		}
		
		// It wouldn't open, so it doesn't belong in the library.
		if let error = handler.hadError {
			throw error
		}
		
		try await self.move()
		try await self.addToDatabase()
		log("Added it to the Library", .step)
		if let _record {
			await MainActor.run { SigningHistory.shared.add([_record]) }
		}
		if let _sharedGroup {
			SharedGroupUse(identifier: _app.identifier, name: _app.name, group: _sharedGroup).save(replacing: _allowedGroups)
		}
		onProgress?(1)
	}
	
	func move() async throws {
		guard let movedAppPath = _movedAppPath else {
			throw SigningFileHandlerError.appNotFound
		}
		
		var destinationURL = try await _directory()
		
		try _fileManager.createDirectoryIfNeeded(at: destinationURL)
		
		destinationURL = destinationURL.appendingPathComponent(movedAppPath.lastPathComponent)
		
		try _fileManager.moveItem(at: movedAppPath, to: destinationURL)
		Logger.misc.info("[\(self._uuid)] Moved App to: \(destinationURL.path)")
		
		try? _fileManager.removeItem(at: _uniqueWorkDir)
	}
	
	func addToDatabase() async throws {
		let app = try await _directory()
		
		guard let appUrl = _fileManager.getPath(in: app, for: "app") else {
			return
		}
		
		await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
			let bundle = Bundle(url: appUrl)
			
			// The library is being shown from the same place.
			DispatchQueue.main.async {
				Storage.shared.addSigned(
					uuid: self._uuid,
					source: self._app.source,
					certificate: self._options.signingOption != .default ? nil : self.appCertificate,
					appName: bundle?.name,
					appIdentifier: bundle?.bundleIdentifier,
					appVersion: bundle?.version,
					appIcon: bundle?.iconFileName
				) { _ in
					Logger.signing.info("[\(self._uuid)] Added to database")
					continuation.resume()
				}
			}
		}
		
		await MainActor.run {
			Storage.shared.copySourceMetadata(
				from: _app.uuid,
				to: _uuid,
				kind: .signed
			)
		}
	}
	
	private func _directory() async throws -> URL {
		// Documents/Feather/Signed/\(UUID)
		_fileManager.signed(_uuid)
	}
	
	func clean() async throws {
		try _fileManager.removeFileIfNeeded(at: _uniqueWorkDir)
	}
}

extension SigningHandler {
	private func _modifyDict(using infoDictionary: NSMutableDictionary, with options: Options, to app: URL) async throws {
		let plan = InfoPlistPlan(options: options, isAppleTV: AppleTVCheck.isAppleTVApp(infoDictionary))
		let before = infoDictionary as? [String: Any] ?? [:]
		let after = plan.applied(to: before)
		InfoPlistPlan.changes(from: before, to: after).forEach { log("Info.plist: \($0)", .detail) }
		infoDictionary.setDictionary(after)
		try infoDictionary.write(to: app.appendingPathComponent("Info.plist"))
	}
	
	private func _modifyDict(using infoDictionary: NSMutableDictionary, for image: UIImage, to app: URL) async throws {
		let imageSizes = [
			(width: 120, height: 120, name: "FRIcon60x60@2x.png"),
			(width: 152, height: 152, name: "FRIcon76x76@2x~ipad.png")
		]
		
		for imageSize in imageSizes {
			let resizedImage = image.resize(imageSize.width, imageSize.height)
			let imageData = resizedImage.pngData()
			let fileURL = app.appendingPathComponent(imageSize.name)
			
			try imageData?.write(to: fileURL)
		}
		
		let cfBundleIcons: [String: Any] = [
			"CFBundlePrimaryIcon": [
				"CFBundleIconFiles": ["FRIcon60x60"],
				"CFBundleIconName": "FRIcon"
			]
		]
		
		let cfBundleIconsIpad: [String: Any] = [
			"CFBundlePrimaryIcon": [
				"CFBundleIconFiles": ["FRIcon60x60", "FRIcon76x76"],
				"CFBundleIconName": "FRIcon"
			]
		]
		
		infoDictionary["CFBundleIcons"] = cfBundleIcons
		infoDictionary["CFBundleIcons~ipad"] = cfBundleIconsIpad
		
		try infoDictionary.write(to: app.appendingPathComponent("Info.plist"))
	}
	
	private func _modifyLocalesForName(_ name: String, for app: URL) async throws {
		let localizationBundles = try _fileManager
			.contentsOfDirectory(at: app, includingPropertiesForKeys: nil)
			.filter { $0.pathExtension == "lproj" }
		
		localizationBundles.forEach { bundleURL in
			let plistURL = bundleURL.appendingPathComponent("InfoPlist.strings")
			
			guard
				_fileManager.fileExists(atPath: plistURL.path),
				let dictionary = NSMutableDictionary(contentsOf: plistURL)
			else {
				return
			}
			
			dictionary["CFBundleDisplayName"] = name
			dictionary.write(toFile: plistURL.path, atomically: true)
		}
	}
	
	private func _modifyPluginIdentifiers(
		old oldIdentifier: String,
		new newIdentifier: String,
		for app: URL
	) async throws {
		let pluginBundles = _enumerateFiles(at: app) {
			$0.hasSuffix(".app") || $0.hasSuffix(".appex")
		}
		
		for bundleURL in pluginBundles {
			let infoPlistURL = bundleURL.appendingPathComponent("Info.plist")
			
			guard let infoDict = NSDictionary(contentsOf: infoPlistURL)?.mutableCopy() as? NSMutableDictionary else {
				continue
			}
			
			var didChange = false
			
			// CFBundleIdentifier
			if let oldValue = infoDict["CFBundleIdentifier"] as? String {
				let newValue = oldValue.replacingOccurrences(of: oldIdentifier, with: newIdentifier)
				if oldValue != newValue {
					infoDict["CFBundleIdentifier"] = newValue
					didChange = true
				}
			}
			
			// WKCompanionAppBundleIdentifier
			if let oldValue = infoDict["WKCompanionAppBundleIdentifier"] as? String {
				let newValue = oldValue.replacingOccurrences(of: oldIdentifier, with: newIdentifier)
				if oldValue != newValue {
					infoDict["WKCompanionAppBundleIdentifier"] = newValue
					didChange = true
				}
			}
			if let extensionDict = (infoDict["NSExtension"] as? NSDictionary)?.mutableCopy() as? NSMutableDictionary {
				// NSExtension → NSExtensionAttributes → WKAppBundleIdentifier
				if
					let attributes = extensionDict["NSExtensionAttributes"] as? NSMutableDictionary,
					let oldValue = attributes["WKAppBundleIdentifier"] as? String
				{
					let newValue = oldValue.replacingOccurrences(of: oldIdentifier, with: newIdentifier)
					if oldValue != newValue {
						attributes["WKAppBundleIdentifier"] = newValue
						didChange = true
					}
				}
                
				// NSExtension → NSExtensionFileProviderDocumentGroup
				if
					let oldValue = extensionDict["NSExtensionFileProviderDocumentGroup"] as? String
				{
					let newValue = oldValue.replacingOccurrences(of: oldIdentifier, with: newIdentifier)
					if oldValue != newValue {
						extensionDict["NSExtensionFileProviderDocumentGroup"] = newValue
						didChange = true
					}
				}
                
				infoDict["NSExtension"] = extensionDict
			}
			
			if didChange {
				infoDict.write(to: infoPlistURL, atomically: true)
			}
		}
	}
	
	private func _removePresetFiles(for app: URL) async throws {
		var files = [
			"_CodeSignature", // Fallbaccck for some reason the locate doesnt work
			"embedded.mobileprovision", // Remove this because zsign doesn't replace it
			"com.apple.WatchPlaceholder", // Useless
			"SignedByEsign" // Useless
		].map {
			app.appendingPathComponent($0)
		}
		
		await files += try _locateCodeSignatureDirectories(for: app)
		
		for file in files {
			try _fileManager.removeFileIfNeeded(at: file)
		}
	}
	
	// horrible edge-case
	private func _removeWatchIfNeeded(for app: URL) async throws {
		let watchDir = app.appendingPathComponent("Watch")
		guard _fileManager.fileExists(atPath: watchDir.path) else { return }
		
		let contents = try _fileManager.contentsOfDirectory(at: watchDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
		
		for app in contents where app.pathExtension == "app" {
			let infoPlist = app.appendingPathComponent("Info.plist")
			if !_fileManager.fileExists(atPath: infoPlist.path) {
				try? _fileManager.removeItem(at: app)
			}
		}
	}
	
	private func _removeFiles(for app: URL, from appendingComponent: [String]) async throws {
		for name in appendingComponent {
			let url = app.appendingPathComponent(name)
			let exists = _fileManager.fileExists(atPath: url.path)
			try _fileManager.removeFileIfNeeded(at: url)
			log(exists ? "Removed \(name)" : "\(name) wasn't there to remove", exists ? .step : .warning)
		}
	}
	
	private func _inject(for app: URL, with options: Options) async throws {
		let handler = TweakHandler(app: app, options: options)
		handler.log = log
		try await handler.getInputFiles()
		skippedExtensions = handler.skippedExtensions
	}
	
	private func _locateMachosAndChangeToSDK26(for app: URL) async throws {
		if let url = Bundle(url: app)?.executableURL {
			let result = LCPatchMachOForSDK26(app.appendingPathComponent(url.relativePath).relativePath) ?? ""
			_logPatch("Liquid Glass", result)
		}
	}
	
	/// iOS only opens apps made for iOS 27 if they support scenes, which older ones don't.
	private func _supportIPhoneDuo(for app: URL, info: NSDictionary) {
		guard info["UIApplicationSceneManifest"] is [String: Any], let url = Bundle(url: app)?.executableURL else {
			skippedIPhoneDuo = true
			log("Left out iPhone Duo support, as iOS wouldn't open this app with it", .warning)
			return
		}
		let result = LCPatchMachOForIPhoneDuo(url.path) ?? ""
		_logPatch("iPhone Duo", result)
	}
	
	private func _logPatch(_ name: String, _ result: String) {
		result.split(whereSeparator: \.isNewline).forEach { log("\(name): \($0)", .detail) }
	}
	
	private func _locateCodeSignatureDirectories(for app: URL) async throws -> [URL] {
		_enumerateFiles(at: app) { $0.hasSuffix("_CodeSignature") }
	}
	
	// this is mainly for CydiaSubstrate where it often contains legacy arm64e slices
	// which cause the app to crash when loaded on ios 26+,
	// avoids `(cpu type/subtype in slice (arm64e.old) does not match fat header (arm64e))`
	private func _locateMachosAndFixupArm64eSlice(for app: URL) async throws {
		let machoFiles = _enumerateFiles(at: app) {
			$0.hasSuffix(".dylib") || $0.hasSuffix(".framework")
		}
		
		for fileURL in machoFiles {
			switch fileURL.pathExtension {
			case "dylib":
				LCPatchMachOFixupARM64eSlice(fileURL.path)
			case "framework":
				if
					let bundle = Bundle(url: fileURL),
					let execURL = bundle.executableURL
				{
					LCPatchMachOFixupARM64eSlice(execURL.path)
				}
			default:
				continue
			}
		}
	}
	
	/// Matches edited entitlements to the certificate, which may have been changed since.
	private func _fitEntitlements(_ url: URL) throws {
		var file = try EntitlementsFile(data: Data(contentsOf: url))
		if let appCertificate, let profile = EntitlementsFile(certificate: appCertificate) {
			file = file.fitted(to: profile)
		}
		
		// Not the original, as that may be used again.
		let fitted = _uniqueWorkDir
			.appendingPathComponent(UUID().uuidString)
			.appendingPathExtension("plist")
		try file.xml().write(to: fitted, options: .atomic)
		_options.appEntitlementsFile = fitted
	}
	
	/// What the app is going to be signed with.
	private func _entitlements(with certificate: CertificatePair) throws -> EntitlementsFile {
		if let url = _options.appEntitlementsFile {
			return try EntitlementsFile(data: Data(contentsOf: url))
		}
		return EntitlementsFile(certificate: certificate) ?? EntitlementsFile([:])
	}
	
	private func _fixSharedGroups(for app: URL, with certificate: CertificatePair, isAppleTV: Bool) throws {
		var file = try _entitlements(with: certificate)
		let profile = EntitlementsFile(certificate: certificate)
		let names = SharedGroups.find(in: app).map(\.name)
		var allowed = SharedGroupsFix.usableGroups(in: file.values)
			.filter { profile?.allows($0, for: SharedGroups.key) == true }
		if let chosen = _options.sharedGroup, allowed.contains(chosen) {
			allowed = [chosen] + allowed.filter { $0 != chosen }
		}
		guard let groups = try SharedGroupsFix.groups(for: names, allowed: allowed) else { return }
		
		try SharedGroupsFix.add(
			to: app,
			library: Bundle.main.url(forResource: isAppleTV ? "SharedGroupsFix-tvos" : "SharedGroupsFix-ios", withExtension: "z"),
			names: names,
			groups: groups
		)
		
		_sharedGroup = groups.first
		_allowedGroups = allowed
		log("Added Fix Shared App Data, using \(groups.joined(separator: ", "))", .step)
		file.values[SharedGroups.key] = groups
		try _use(file)
	}
	
	private func _separateKeychain(with certificate: CertificatePair) throws {
		var file = try _entitlements(with: certificate)
		let key = SigningRecord.keychainKey
		guard
			let signed = _options.appIdentifier ?? _app.identifier,
			let groups = KeychainSeparation.groups(
				current: file.values[key] as? [String] ?? [],
				own: EntitlementsFile(app: _app)?.values[key] as? [String] ?? [],
				original: _app.identifier,
				signed: signed
			)
		else {
			return
		}
		guard EntitlementsFile(certificate: certificate)?.allows(groups, for: key) == true else {
			throw KeychainSeparation.Failure.notAllowed
		}
		log("Gave it a keychain of its own", .step)
		file.values[key] = groups
		try _use(file)
	}
	
	/// Signs the app with these entitlements.
	private func _use(_ file: EntitlementsFile) throws {
		let url = _uniqueWorkDir
			.appendingPathComponent(UUID().uuidString)
			.appendingPathExtension("plist")
		try file.xml().write(to: url, options: .atomic)
		_options.appEntitlementsFile = url
	}
	
	// shit ass code
	private func _mergeEntitlements(for app: URL, with options: Options) async throws {
		guard let appBinPath = Bundle(url: app)?.executableURL else {
			throw SigningFileHandlerError.appNotFound
		}
		
		guard 
			let binaryProfile = LCGetMachOEntitlements(appBinPath.path),
			let binaryEntitlementsDict = (try? PropertyListSerialization.propertyList(
				from: binaryProfile,
				options: [],
				format: nil
			)) as? [String: Any]
		else {
			return
		}
		
		guard 
			let cert = self.appCertificate, 
			let ourEntitlements = CertificateReader(Storage.shared.getFile(.provision, from: cert)).decoded
		else {
			return 
		}
		
		let ourTeamIdentifier = ourEntitlements.TeamIdentifier[0]
		let ourBundleIdentifer = options.appIdentifier ?? _app.identifier
		
		var baseDictionary: [String: Any] = (ourEntitlements.Entitlements ?? [:]).mapValues { $0.value }
		let additionsDictionary: [String: Any] = binaryEntitlementsDict

		
		// replaces wildcards in base entitlements with new application id
		// aggressive approach though, lets just hope this works :)
		if let ourBundleIdentifer {
			func replaceWildcards(in value: Any, with newAppID: String) -> Any {
				if let stringValue = value as? String {
					return stringValue.replacingOccurrences(of: "*", with: newAppID)
				} else if let arrayValue = value as? [Any] {
					return arrayValue.map { replaceWildcards(in: $0, with: newAppID) }
				} else if let dictValue = value as? [String: Any] {
					return dictValue.mapValues { replaceWildcards(in: $0, with: newAppID) }
				} else if let anyCodable = value as? AnyCodable {
					let substituted = replaceWildcards(in: anyCodable.value, with: newAppID)
					return AnyCodable(substituted)
				}
				return value
			}
			
			baseDictionary = baseDictionary.reduce(into: [:]) { result, entry in
				let (key, value) = entry

				if 
					key == "com.apple.developer.associated-domains" ||
					key == "application.identifier"
				{
					result[key] = value
					return
				}

				result[key] = replaceWildcards(
					in: value,
					with: ourBundleIdentifer
				)
			}
		}
		
		// this will not consider app extensions, zsign doesnt have functionality be more specific
		// with provisioning profiles, this works fine for impactors "Only register main bundle" though.
		if let keychainGroups = additionsDictionary["keychain-access-groups"] as? [Any] {
			baseDictionary["keychain-access-groups"] = keychainGroups
		}
		
		let regex = try NSRegularExpression(pattern: "^[A-Z0-9]{10}\\.")
		
		if let groups = baseDictionary["keychain-access-groups"] as? [String] {
			// remove anything that does not match XXXXXXXXXX. (for example, com.apple.token)
			// only XXXXXXXXXX.* is allowed on keychain-access-groups
			let validGroups = groups.filter { group in
				let range = NSRange(location: 0, length: group.utf16.count)
				return regex.firstMatch(in: group, options: [], range: range) != nil
			}
			
			let updatedGroups = validGroups.map { group -> String in
				let range = NSRange(location: 0, length: group.utf16.count)
				if regex.firstMatch(in: group, options: [], range: range) != nil && group.count >= 11 {
					let suffix = group.suffix(from: group.index(group.startIndex, offsetBy: 11))
					return "\(ourTeamIdentifier).\(suffix)"
				}
				return group
			}
			
			baseDictionary["keychain-access-groups"] = updatedGroups
		}
		
		let plistData = try PropertyListSerialization.data(
			fromPropertyList: baseDictionary,
			format: .xml,
			options: 0
		)

		let tempEntitlementsURL = _uniqueWorkDir
			.appendingPathComponent(UUID().uuidString)
			.appendingPathExtension("plist")
		
		try plistData.write(to: tempEntitlementsURL, options: .atomic)
		
		_options.appEntitlementsFile = tempEntitlementsURL
	}
	
	private func _enumerateFiles(at base: URL, where predicate: (String) -> Bool) -> [URL] {
		guard let fileEnum = _fileManager.enumerator(atPath: base.path) else {
			return []
		}
		
		var results: [URL] = []
		
		while let file = fileEnum.nextObject() as? String {
			if predicate(file) {
				results.append(base.appendingPathComponent(file))
			}
		}
		
		return results
	}
}

enum SigningFileHandlerError: Error, LocalizedError {
	case appNotFound
	case infoPlistNotFound
	case missingCertifcate
	case disinjectFailed
	/// With why, if the signer said so.
	case signFailed(String?)
	
	var errorDescription: String? {
		switch self {
		case .appNotFound: "Unable to locate bundle path."
		case .infoPlistNotFound: "Unable to locate info.plist path."
		case .missingCertifcate: "No certificate was specified."
		case .disinjectFailed: "Removing mach-O load paths failed."
		case .signFailed(let reason): ["Signing failed.", reason].compactMap { $0 }.joined(separator: " ")
		}
	}
}
