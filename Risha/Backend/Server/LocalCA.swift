//
//  LocalCA.swift
//  Risha
//
//  Issues the certificates used by the "Fully Local" install server.
//

import Foundation
import Crypto
import SwiftASN1
import X509

/// A device-specific certificate authority.
///
/// The root is name constrained to `localhost`, so even if its key leaked it
/// could not be used to impersonate a real website to the device trusting it.
enum LocalCA {
	static let hostname = "risha.localhost"
	
	private static let _day: TimeInterval = 60 * 60 * 24
	/// Reissue the server certificate when it has less than this left.
	private static let _renewalWindow: TimeInterval = _day * 30
	
	struct Root: Codable {
		let key: Data
		let der: Data
		
		func certificate() throws -> X509.Certificate {
			try X509.Certificate(derEncoded: Array(der))
		}
		
		func privateKey() throws -> X509.Certificate.PrivateKey {
			X509.Certificate.PrivateKey(try P256.Signing.PrivateKey(rawRepresentation: key))
		}
	}
	
	// MARK: Root
	static func makeRoot(now: Date = Date()) throws -> Root {
		let signingKey = P256.Signing.PrivateKey()
		let key = X509.Certificate.PrivateKey(signingKey)
		let name = try DistinguishedName {
			CommonName("Risha Local Root CA")
		}
		let loopback = ASN1OctetString(contentBytes: [127, 0, 0, 1, 255, 255, 255, 255])
		
		let extensions = try X509.Certificate.Extensions {
			Critical(BasicConstraints.isCertificateAuthority(maxPathLength: 0))
			Critical(KeyUsage(keyCertSign: true))
			Critical(NameConstraints(
				permittedDNSDomains: ["localhost"],
				permittedIPRanges: [loopback]
			))
			SubjectKeyIdentifier(hash: key.publicKey)
		}
		
		let certificate = try X509.Certificate(
			version: .v3,
			serialNumber: X509.Certificate.SerialNumber(),
			publicKey: key.publicKey,
			notValidBefore: now.addingTimeInterval(-_day),
			notValidAfter: now.addingTimeInterval(_day * 3650),
			issuer: name,
			subject: name,
			signatureAlgorithm: .ecdsaWithSHA256,
			extensions: extensions,
			issuerPrivateKey: key
		)
		
		var serializer = DER.Serializer()
		try serializer.serialize(certificate)
		return Root(key: signingKey.rawRepresentation, der: Data(serializer.serializedBytes))
	}
	
	// MARK: Server certificate
	/// Returns the server certificate in `directory`, issuing a new one if it is
	/// missing, about to expire, for another name, or was not issued by `root`.
	static func serverCertificate(
		in directory: URL,
		root: Root,
		now: Date = Date()
	) throws -> (crt: URL, pem: URL) {
		let crt = directory.appendingPathComponent("server.crt")
		let pem = directory.appendingPathComponent("server.pem")
		
		if _isUsable(crt: crt, pem: pem, root: root, now: now) {
			return (crt, pem)
		}
		
		let rootCertificate = try root.certificate()
		let key = X509.Certificate.PrivateKey(P256.Signing.PrivateKey())
		let extensions = try X509.Certificate.Extensions {
			Critical(BasicConstraints.notCertificateAuthority)
			Critical(KeyUsage(digitalSignature: true))
			try ExtendedKeyUsage([.serverAuth])
			SubjectAlternativeNames([.dnsName(hostname), .dnsName("localhost")])
			SubjectKeyIdentifier(hash: key.publicKey)
			AuthorityKeyIdentifier(
				keyIdentifier: SubjectKeyIdentifier(hash: rootCertificate.publicKey).keyIdentifier
			)
		}
		
		let certificate = try X509.Certificate(
			version: .v3,
			serialNumber: X509.Certificate.SerialNumber(),
			publicKey: key.publicKey,
			notValidBefore: now.addingTimeInterval(-_day),
			notValidAfter: now.addingTimeInterval(_day * 365),
			issuer: rootCertificate.subject,
			subject: try DistinguishedName { CommonName(hostname) },
			signatureAlgorithm: .ecdsaWithSHA256,
			extensions: extensions,
			issuerPrivateKey: try root.privateKey()
		)
		
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		try Data(certificate.serializeAsPEM().pemString.utf8).write(to: crt, options: .atomic)
		try Data(key.serializeAsPEM().pemString.utf8).write(
			to: pem,
			options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
		)
		return (crt, pem)
	}
	
	private static func _isUsable(crt: URL, pem: URL, root: Root, now: Date) -> Bool {
		guard
			let crtString = try? String(contentsOf: crt, encoding: .utf8),
			let pemString = try? String(contentsOf: pem, encoding: .utf8),
			let certificate = try? X509.Certificate(pemEncoded: crtString),
			let key = try? X509.Certificate.PrivateKey(pemEncoded: pemString),
			let rootCertificate = try? root.certificate(),
			let names = try? certificate.extensions.subjectAlternativeNames
		else {
			return false
		}
		
		return certificate.publicKey == key.publicKey
			&& names.contains(GeneralName.dnsName(hostname))
			&& rootCertificate.publicKey.isValidSignature(certificate.signature, for: certificate)
			&& certificate.notValidBefore <= now
			&& certificate.notValidAfter > now.addingTimeInterval(_renewalWindow)
	}
}
