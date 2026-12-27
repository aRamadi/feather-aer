//
//  InstallProblem.swift
//  Feather
//
//  Based on an idea, and some of the error names, from Quill by NuzFlameV2 (GPL-3.0):
//  https://github.com/NuzProjects/Quill
//

import Foundation

/// What usually causes an error when installing, and what to do about it.
enum InstallProblem: CaseIterable {
	case otherCertificate
	case revoked
	case notVerified
	case newerSystem
	case wrongDevice
	case noSpace
	case damaged
	case blocked
	case noServer
	case refused
	case pairing
	case unreachable
	
	/// The first that fits what an error says.
	init?(error: String) {
		let error = error.lowercased()
		guard let found = Self.allCases.first(where: { $0._signs.contains { error.contains($0) } }) else { return nil }
		self = found
	}
	
	private var _signs: [String] {
		switch self {
		case .otherCertificate: ["mismatchedapplicationidentifier", "applicationidentifierentitlement"]
		case .revoked: ["revoked", "0xe8008018"]
		case .notVerified: ["applicationverificationfailed", "integrity", "0xe8008015", "0xe8008016", "0xe8008012", "0xe800801c", "valid provisioning profile"]
		case .newerSystem: ["osversiontoolow", "minimumosversion", "newer version of ios"]
		case .wrongDevice: ["devicefamilynotsupported", "uidevicefamily", "incorrectarchitecture", "badarchitecture"]
		case .noSpace: ["insufficientstorage", "enospc", "no space left", "not enough space", "diskfull"]
		case .damaged: ["packageinspectionfailed", "packageextractionfailed", "invalidipa", "bundleinfoplist", "missingbundleexecutable", "executabletwiddlefailed"]
		case .blocked: ["appblacklisted", "denied by policy", "appdenylisted"]
		case .noServer: ["certificate isn't trusted", "address already in use"]
		case .refused: ["broken pipe", "connection reset", "nioposix", "niocore", "ioerror", "epipe"]
		case .pairing: ["missing pairing", "pairing file", "invalidhostid", "pairingdialogresponsepending"]
		case .unreachable: ["rsd adapter", "rsd handshake", "tcp provider", "cannot connect to afc", "connection refused", "timed out", "heartbeat"]
		}
	}
	
	var title: String {
		switch self {
		case .otherCertificate: .localized("Already Installed From Another Certificate")
		case .revoked: .localized("The Certificate Is Revoked")
		case .notVerified: .localized("The Signature Wasn't Accepted")
		case .newerSystem: .localized("It Needs a Newer Version")
		case .wrongDevice: .localized("It's Not Made for This Device")
		case .noSpace: .localized("Not Enough Storage")
		case .damaged: .localized("The App Is Damaged")
		case .blocked: .localized("The App Is Blocked")
		case .noServer: .localized("Risha Couldn't Be Reached")
		case .refused: .localized("The Download Was Cut Off")
		case .pairing: .localized("A Pairing File Is Needed")
		case .unreachable: .localized("The Device Couldn't Be Reached")
		}
	}
	
	func advice(isAppleTV: Bool = false) -> String {
		switch self {
		case .otherCertificate:
			.localized("The copy that's installed was signed with another certificate or ID prefix, and can't be replaced. Delete it first, which also deletes its data, or sign this one with another identifier.")
		case .revoked:
			.localized("Apple revoked the certificate this was signed with. Import one that works, then sign the app again.")
		case .notVerified:
			isAppleTV
				? .localized("The certificate may have expired, or its profile may not be for tvOS or not include this Apple TV. Check it in Settings > Certificates, then sign the app again.")
				: .localized("The certificate may have expired or been revoked, or its profile may not include this device. It also happens if Remove Provisioning is on, or if an entitlement isn't allowed. Check the certificate, then sign the app again.")
		case .newerSystem:
			.localized("Update the device, or find an older version of the app. Minimum App Requirement in the signing options can also be lowered, but the app may not open.")
		case .wrongDevice:
			.localized("The app is for another kind of device, such as only iPad or only Apple TV. Look for a version made for yours.")
		case .noSpace:
			.localized("Free up some space on the device, then try again.")
		case .damaged:
			.localized("The app's files couldn't be read. Download it again or try another copy, and sign it without tweaks to see if one of those is the cause.")
		case .blocked:
			.localized("The device refuses this app or its ID. Signing it with another identifier may help.")
		case .noServer:
			.localized("Follow the steps in Settings > Installation for the local certificate. If you use a certificate for your own domain, check that it hasn't expired. Then close Risha, open it and try again.")
		case .refused:
			isAppleTV ? Self.unreachable.advice(isAppleTV: true) : .localized("The download from Risha stopped, usually because the app was refused partway. Check its certificate and entitlements. If those are fine, try Compatible Installs in Settings > Installation.")
		case .pairing:
			isAppleTV
				? .localized("Pair the Apple TV again in Settings > Installation > Apple TV.")
				: .localized("This way of installing needs a pairing file made for this device, and its VPN turned on. Set both up in Settings > Installation, or choose Server there.")
		case .unreachable:
			isAppleTV
				? .localized("Wake the Apple TV, check that it's on the same Wi-Fi, then try again. Restarting it often helps.")
				: .localized("Check that the VPN is on, then try again.")
		}
	}
	
	/// What iOS shows by itself. Risha isn't told about these.
	static let shown: [(message: String, problems: [InstallProblem])] = [
		(.localized("“Its integrity could not be verified”"), [.notVerified]),
		(.localized("“Unable to Install” or “Could not be installed at this time”"), [.otherCertificate, .refused, .damaged]),
		(.localized("“Cannot connect to”"), [.noServer]),
		(.localized("“Requires a newer version of iOS”"), [.newerSystem]),
		(.localized("The app closes as soon as it opens"), [.revoked, .notVerified])
	]
}
