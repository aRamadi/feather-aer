//
//  SigningHistory+Feather.swift
//  Feather
//

import Foundation

extension SigningHistory {
	private static let _didImportKey = "Feather.signingHistoryDidImport"
	
	/// Adds the apps signed before there was a history, from their signatures. Only once, so
	/// that those deleted from the history don't come back.
	@MainActor
	func importSignedApps() async {
		fillCertificateIDs(from: Storage.shared.getAllCertificates().compactMap { certificate in
			guard let id = SigningRecord.id(of: certificate), let name = SigningRecord.name(of: certificate) else { return nil }
			return (id, name)
		})
		
		guard !UserDefaults.standard.bool(forKey: Self._didImportKey) else { return }
		UserDefaults.standard.set(true, forKey: Self._didImportKey)
		
		let signed: [Signed] = (try? Storage.shared.context.fetch(Signed.fetchRequest())) ?? []
		var apps: [(url: URL, record: SigningRecord)] = []
		for app in signed {
			guard let url = Storage.shared.getAppDirectory(for: app) else { continue }
			let certificate = Storage.shared.getCertificate(from: app)
			apps.append((url, SigningRecord(
				date: app.date ?? Date(),
				name: app.name,
				version: app.version,
				isAppleTV: AppleTVCheck.isAppleTVApp(app),
				certificate: certificate.flatMap { SigningRecord.name(of: $0) },
				certificateID: certificate.flatMap { SigningRecord.id(of: $0) },
				signedIdentifier: app.identifier,
				keychainGroups: [],
				sharedGroups: [],
				isFixed: false
			)))
		}
		
		let found = apps
		let records = await Task.detached(priority: .userInitiated) {
			found.compactMap { Self._reading($0.record, from: $0.url) }
		}.value
		
		add(records.filter { new in !all.contains { $0.isSameSetup(as: new) } })
	}
	
	/// Fills in what's in the app's signature.
	private static func _reading(_ record: SigningRecord, from app: URL) -> SigningRecord? {
		guard
			let info = NSDictionary(contentsOf: app.appendingPathComponent("Info.plist")),
			let executable = info["CFBundleExecutable"] as? String,
			let data = LCGetMachOEntitlements(app.appendingPathComponent(executable).path),
			let file = try? EntitlementsFile(data: data)
		else {
			return nil
		}
		var record = record
		record.keychainGroups = file.values[SigningRecord.keychainKey] as? [String] ?? []
		record.sharedGroups = file.values[SharedGroups.key] as? [String] ?? []
		record.isFixed = info[SharedGroupsFix.infoKey] != nil
		return record
	}
}

extension SigningRecord {
	static func id(of certificate: CertificatePair) -> String? {
		Storage.shared.getProvisionFileDecoded(for: certificate)?
			.Entitlements?["application-identifier"]?.value as? String
	}
	
	static func name(of certificate: CertificatePair) -> String? {
		certificate.nickname ?? Storage.shared.getProvisionFileDecoded(for: certificate)?.Name
	}
}
