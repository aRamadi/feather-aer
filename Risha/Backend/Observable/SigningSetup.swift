//
//  SigningSetup.swift
//  Feather
//

import Foundation

/// Works out how to sign an app, for signing one or several.
enum SigningSetup {
	/// The options an app starts with: the usual ones, with what's set for it in particular.
	static func options(for app: AppInfoPresentable, certificate: CertificatePair?, usual: Options) -> Options {
		var options = usual
		
		// ppq protection
		if usual.ppqProtection, let identifier = app.identifier, certificate?.ppQCheck == true {
			options.appIdentifier = "\(identifier).\(usual.ppqString)"
		}
		if let identifier = app.identifier, let new = usual.identifiers[identifier] {
			options.appIdentifier = new
		}
		if let name = app.name, let new = usual.displayNames[name] {
			options.appName = new
		}
		_addAutomaticTweaks(for: app, to: &options)
		return options
	}
	
	/// Adds the tweaks that are set to be added to an app by themselves.
	private static func _addAutomaticTweaks(for app: AppInfoPresentable, to options: inout Options) {
		options.injectionFiles += TweakLibrary.shared
			.automatic(for: app.identifier, isAppleTV: AppleTVCheck.isAppleTVApp(app))
			.filter { !options.injectionFiles.contains($0) }
	}
	
	/// How an app was last signed with a certificate.
	static func lastRecord(for app: AppInfoPresentable, certificate: CertificatePair?) -> SigningRecord? {
		guard let certificate else { return nil }
		let id = SigningRecord.id(of: certificate), name = SigningRecord.name(of: certificate)
		let record = SigningHistory.shared.last(
			identifier: app.identifier,
			name: app.name,
			isAppleTV: AppleTVCheck.isAppleTVApp(app),
			certificateID: id,
			certificate: name
		)
		guard record == nil, SelfUpdate.isRisha(app.identifier) else { return record }
		// It may have had its earlier name or ID then.
		return SigningHistory.shared.all.first {
			SelfUpdate.isRisha($0.appIdentifier) && $0.isFrom(certificateID: id, name: name)
		}
	}
	
	/// Without the same keychain, an update would lose its logins.
	static func needsSeparateKeychain(_ record: SigningRecord?) -> Bool {
		guard let record else { return false }
		return KeychainSeparation.isSeparate(record.keychainGroups, identifier: record.signedIdentifier)
	}
	
	/// Sets up an app the way it was signed before.
	static func use(_ record: SigningRecord, in options: inout Options, certificate: CertificatePair?) throws {
		options.appIdentifier = record.signedIdentifier
		options.fixSharedGroups = record.isFixed
		options.sharedGroup = record.isFixed ? record.sharedGroups.first : nil
		
		guard let profile = certificate.flatMap({ EntitlementsFile(certificate: $0) }) else { return }
		let current = _edited(options) ?? profile
		if let file = record.entitlements(from: current, profile: profile) {
			let url = FileManager.default.temporaryDirectory
				.appendingPathComponent("FeatherEntitlements-\(UUID().uuidString)")
				.appendingPathExtension("entitlements")
			try file.xml().write(to: url, options: .atomic)
			options.appEntitlementsFile = url
		}
	}
	
	/// The app groups that can be used in place of the app's own.
	static func allowedGroups(_ options: Options, certificate: CertificatePair?) -> [String] {
		guard let profile = certificate.flatMap({ EntitlementsFile(certificate: $0) }) else { return [] }
		return SharedGroupsFix.usableGroups(in: (_edited(options) ?? profile).values)
			.filter { profile.allows($0, for: SharedGroups.key) }
	}
	
	/// The one that will be used.
	static func sharedGroup(
		for app: AppInfoPresentable,
		options: Options,
		allowed: [String],
		uses: [SharedGroupUse]
	) -> String? {
		if let chosen = options.sharedGroup, allowed.contains(chosen) { return chosen }
		return SharedGroupUse.group(for: app.identifier, name: app.name, allowed: allowed, uses: uses)
	}
	
	/// Which groups apps have.
	static func groupUses() -> [SharedGroupUse] {
		let signed: [Signed] = (try? Storage.shared.context.fetch(Signed.fetchRequest())) ?? []
		return signed
			.compactMap { Storage.shared.getAppDirectory(for: $0) }
			.compactMap { SharedGroupUse(signed: $0) } + SharedGroupUse.saved
	}
	
	private static func _edited(_ options: Options) -> EntitlementsFile? {
		options.appEntitlementsFile
			.flatMap { try? Data(contentsOf: $0) }
			.flatMap { try? EntitlementsFile(data: $0) }
	}
}
