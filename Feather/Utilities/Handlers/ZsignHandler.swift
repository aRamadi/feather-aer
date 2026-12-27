//
//  ZsignHandler.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import Foundation
import Zsign
import UIKit

final class ZsignHandler {
	var hadError: Error?
	/// Called while signing with how much is done, from 0 to 1.
	var onProgress: ((Double) -> Void)?
	/// Called with what happens, for the log.
	var log: (String, InstallLog.Level) -> Void = { _, _ in }
	
	private var _appUrl: URL
	private var _options: Options
	private var _certificate: CertificatePair?
	
	init(
		appUrl: URL,
		options: Options = OptionsManager.shared.options,
		cert: CertificatePair? = nil
	) {
		self._appUrl = appUrl
		self._options = options
		self._certificate = cert
	}
	
	func disinject() async throws {
		guard !_options.disInjectionFiles.isEmpty else {
			return
		}
		
		let bundle = Bundle(url: _appUrl)
		let execPath = _appUrl.appendingPathComponent(bundle?.exec ?? "").relativePath
		
		_options.disInjectionFiles.forEach { log("The app no longer loads \($0)", .step) }
		if !Zsign.removeDylibs(appExecutable: execPath, using: _options.disInjectionFiles) {
			throw SigningFileHandlerError.disinjectFailed
		}
	}
	
	func sign() async throws {
		guard let cert = _certificate else {
			throw SigningFileHandlerError.missingCertifcate
		}

		var reason: String?
		let isSigned = Zsign.logging { [log, folder = _appUrl.deletingLastPathComponent().path] isError, message in
			for line in SignerMessage.lines(from: message, isError: isError, folder: folder) {
				log(line.text, line.level)
				// The first one is what caused the rest.
				if isError, reason == nil { reason = line.text }
			}
		} _: { Zsign.sign(
			appPath: _appUrl.relativePath,
			provisionPath: Storage.shared.getFile(.provision, from: cert)?.path ?? "",
			p12Path: Storage.shared.getFile(.certificate, from: cert)?.path ?? "",
			p12Password: cert.password ?? "",
			entitlementsPath: _options.appEntitlementsFile?.path ?? "",
			removeProvision: !_options.removeProvisioning,
			provisionExtensions: _options.addProfileToExtensions && !_options.removeProvisioning,
			progress: onProgress
		) }
		// It may give up before it starts, such as when the certificate can't be opened.
		if !isSigned {
			hadError = SigningFileHandlerError.signFailed(reason)
		}
	}
	
	func adhocSign() async throws {
		let _ = Zsign.sign(
			appPath: _appUrl.relativePath,
			entitlementsPath: _options.appEntitlementsFile?.path ?? "",
			adhoc: true,
			removeProvision: !_options.removeProvisioning,
			completion: { success in
				if !success {
					self.hadError = SigningFileHandlerError.signFailed(nil)
				}
			}
		)
	}
}
