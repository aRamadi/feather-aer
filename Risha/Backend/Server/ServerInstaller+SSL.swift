//
//  ServerInstaller+SSL.swift
//  Feather
//
//  Created by samsam on 10/6/26.
//

import Foundation
import Security
import X509

/// `String(describing:)` is what the install alert shows, so keep it readable.
struct ServerInstallerError: LocalizedError, CustomStringConvertible {
	let description: String
	var errorDescription: String? { description }
}

// MARK: - Class extension: Certificates
extension ServerInstaller {
	static let useCustomDomainKey = "Feather.useCustomDomain"
	/// Installs the way it was done before, packaging first and only using HTTPS.
	static let compatibleKey = "Feather.compatibleInstalls"
	
	struct ServerCertificate {
		let hostname: String
		let crt: URL
		let pem: URL
	}
	
	/// A certificate the user supplied for a domain of their own, made up of
	/// `commonName.txt`, `server.crt` and `server.pem` in the documents directory.
	static func customCertificate() -> ServerCertificate? {
		let documents = URL.documentsDirectory
		let crt = documents.appendingPathComponent("server.crt")
		let pem = documents.appendingPathComponent("server.pem")
		
		guard
			let contents = try? String(
				contentsOf: documents.appendingPathComponent("commonName.txt"),
				encoding: .utf8
			),
			FileManager.default.fileExists(atPath: crt.path),
			FileManager.default.fileExists(atPath: pem.path)
		else {
			return nil
		}
		
		let hostname = contents.trimmingCharacters(in: .whitespacesAndNewlines)
		
		// Left over from older versions, this service has been discontinued.
		guard !hostname.isEmpty, !hostname.hasSuffix("backloop.dev") else {
			return nil
		}
		
		return ServerCertificate(hostname: hostname, crt: crt, pem: pem)
	}
	
	/// The custom certificate, if there is one and the user hasn't turned it off.
	static func activeCustomCertificate() -> ServerCertificate? {
		let isEnabled = UserDefaults.standard.object(forKey: useCustomDomainKey) as? Bool ?? true
		return isEnabled ? customCertificate() : nil
	}
	
	static func localCertificate() throws -> ServerCertificate {
		let directory = URL.applicationSupportDirectory.appendingPathComponent("LocalCA")
		let (crt, pem) = try LocalCA.serverCertificate(in: directory, root: LocalCAKeychain.root())
		return ServerCertificate(hostname: LocalCA.hostname, crt: crt, pem: pem)
	}
	
	/// Whether the user has installed the local root and enabled full trust for it.
	static func isLocalCertificateTrusted() throws -> Bool {
		let local = try localCertificate()
		let pem = try PEMDocumentReader.der(from: local.crt)
		
		guard let certificate = SecCertificateCreateWithData(nil, pem as CFData) else {
			throw ServerInstallerError(description: "The local certificate could not be read.")
		}
		
		var trust: SecTrust?
		let policy = SecPolicyCreateSSL(true, local.hostname as CFString)
		guard
			SecTrustCreateWithCertificates(certificate, policy, &trust) == errSecSuccess,
			let trust
		else {
			throw ServerInstallerError(description: "The local certificate could not be checked.")
		}
		
		SecTrustSetNetworkFetchAllowed(trust, false)
		return SecTrustEvaluateWithError(trust, nil)
	}
}

private enum PEMDocumentReader {
	static func der(from url: URL) throws -> Data {
		let certificate = try X509.Certificate(pemEncoded: String(contentsOf: url, encoding: .utf8))
		return Data(try certificate.serializeAsPEM().derBytes)
	}
}
