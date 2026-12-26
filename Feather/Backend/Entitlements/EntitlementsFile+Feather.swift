//
//  EntitlementsFile+Feather.swift
//  Feather
//

import Foundation

extension SharedGroups {
	static func find(in app: URL) -> [Group] {
		find(in: app) { executable in
			LCGetMachOEntitlements(executable.path)
				.flatMap { try? EntitlementsFile(data: $0) }?.values
		}
	}
}

extension EntitlementsFile {
	/// What the certificate's profile allows, and what apps get unless they're edited.
	init?(certificate: CertificatePair) {
		guard
			let url = Storage.shared.getFile(.provision, from: certificate),
			let data = try? Data(contentsOf: url)
		else {
			return nil
		}
		self.init(profile: data)
	}
	
	/// What the app came with.
	init?(app: AppInfoPresentable) {
		guard
			let url = Storage.shared.getAppDirectory(for: app),
			let path = Bundle(url: url)?.executableURL?.path,
			let data = LCGetMachOEntitlements(path),
			let file = try? EntitlementsFile(data: data)
		else {
			return nil
		}
		self = file
	}
}
