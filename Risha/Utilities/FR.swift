//
//  FR.swift
//  Feather
//
//  Created by samara on 22.04.2025.
//

import Foundation.NSURL
import UIKit.UIImage
import ZsignC
import NimbleJSON
import AltSourceKit
import IDeviceSwift

enum FR {
	/// Imports a file from another app, and says why if it can't.
	static func handleSharedPackageFile(_ url: URL) {
		Task.detached(priority: .userInitiated) {
			do {
				let copy = try SharedFile.copy(url)
				SharedFile.removeFromInbox(url)
				
				handlePackageFile(copy) { error in
					try? FileManager.default.removeItem(at: copy.deletingLastPathComponent())
					if let error { _showImportError(error, for: url) }
				}
			} catch {
				// If this just opened Feather, there may be nothing to show it on yet.
				try? await Task.sleep(nanoseconds: 500_000_000)
				_showImportError(error, for: url)
			}
		}
	}
	
	private static func _showImportError(_ error: Error, for url: URL) {
		let details = error as NSError
		let name = url.lastPathComponent
		let reason = "\(error.localizedDescription) (\(details.domain) \(details.code))"
		DispatchQueue.main.async {
			let title: String = .localized("Couldn't Import %@", arguments: name)
			let hint: String = .localized("You can save it to Files, then import it from the Library.")
			UIAlertController.showAlertWithOk(title: title, message: reason + "\n\n" + hint)
		}
	}
	
	static func handlePackageFile(
		_ ipa: URL,
		download: Download? = nil,
		sourceProvenance: SourceAppProvenance? = nil,
		completion: @escaping (Error?) -> Void
	) {
		Task.detached(priority: .userInitiated) {
			let handler = AppFileHandler(
				file: ipa,
				download: download,
				sourceProvenance: sourceProvenance
			)
			
			do {
				try await handler.copy()
				try await handler.extract()
				try await handler.move()
				try await handler.addToDatabase()
				try? await handler.clean()
				await MainActor.run {
					completion(nil)
				}
			} catch {
				try? await handler.clean()
				await MainActor.run {
					completion(error)
				}
			}
		}
	}
	
	static func signPackageFile(
		_ app: AppInfoPresentable,
		using options: Options,
		icon: UIImage?,
		certificate: CertificatePair?,
		logID: UUID = UUID(),
		progress: ((Double) -> Void)? = nil,
		notice: ((String) -> Void)? = nil,
		completion: @escaping (Error?) -> Void
	) {
		Task.detached(priority: .userInitiated) {
			let handler = SigningHandler(app: app, options: options)
			handler.appCertificate = certificate
			handler.appIcon = icon
			let log = await _startLog(logID, for: app)
			handler.log = { log.add($0, $1) }
			handler.onProgress = { value in
				DispatchQueue.main.async { progress?(value) }
			}
			
			do {
				try await handler.copy()
				try await handler.modify()
				try? await handler.clean()
				let skipped = handler.skippedExtensions
				let skippedIPhoneDuo = handler.skippedIPhoneDuo
				await MainActor.run {
					log.finish(.signed, options.signingOption == .default ? "Signed" : "Done")
					var notices: [String] = []
					if !skipped.isEmpty {
						notices.append(.localized("The app was signed, but the tweaks couldn't be added to these extensions:") + " \(skipped.joined(separator: ", "))")
					}
					if skippedIPhoneDuo {
						notices.append(.localized("The app was signed without iPhone Duo support. It uses an older way of starting that iOS 27 doesn't open in apps marked as made for it."))
					}
					if !notices.isEmpty {
						notice?(notices.joined(separator: "\n\n"))
					}
					completion(nil)
				}
			} catch {
				try? await handler.clean()
				await MainActor.run {
					log.finish(.failed, "Error: \(error.localizedDescription)")
					completion(error)
				}
			}
		}
	}
	
	@MainActor
	private static func _startLog(_ id: UUID, for app: AppInfoPresentable) -> SigningLogWriter {
		let isAppleTV = AppleTVCheck.isAppleTVApp(app)
		InstallLogs.signing.start(InstallLog(
			id: id,
			date: Date(),
			name: app.name ?? .localized("Unknown"),
			identifier: app.identifier ?? "",
			version: app.version,
			isAppleTV: isAppleTV,
			isSigning: true
		))
		let log = SigningLogWriter(id: id, logs: .signing)
		log.add("Risha \(Bundle.main.version), iOS \(UIDevice.current.systemVersion)", .detail)
		return log
	}
	
	static func handleCertificateFiles(
		p12URL: URL,
		provisionURL: URL,
		p12Password: String,
		certificateName: String = "",
		isDefault: Bool = false,
		completion: @escaping (Error?) -> Void
	) {
		Task.detached {
			let handler = CertificateFileHandler(
				key: p12URL,
				provision: provisionURL,
				password: p12Password,
				nickname: certificateName.isEmpty ? nil : certificateName,
				isDefault: isDefault
			)
			
			do {
				try await handler.copy()
				try await handler.addToDatabase()
				await MainActor.run {
					completion(nil)
				}
			} catch {
				await MainActor.run {
					completion(error)
				}
			}
		}
	}
	
	static func checkPasswordForCertificate(
		for key: URL,
		with password: String,
		using provision: URL
	) -> Bool {
		defer {
			password_check_fix_free(provision.path)
		}
		
		password_check_fix(provision.path)
		
		if (!p12_password_check(key.path, password)) {
			return false
		}
		
		return true
	}
	
	static func movePairing(_ url: URL) {
		let fileManager = FileManager.default
		let dest = URL.documentsDirectory.appendingPathComponent("pairingFile.plist")
		
		try? fileManager.removeFileIfNeeded(at: dest)
		
		try? fileManager.copyItem(at: url, to: dest)
		
		HeartbeatManager.shared.start(true)
	}
	
	static func handleSource(
		_ urlString: String,
		competion: @escaping () -> Void
	) {
		guard let url = URL(string: urlString) else { return }
		
		NBFetchService().fetch<ASRepository>(from: url) { (result: Result<ASRepository, Error>) in
			switch result {
			case .success(let data):
				let id = data.id ?? url.absoluteString
				
				if !Storage.shared.sourceExists(id) {
					Storage.shared.addSource(url, repository: data, id: id) { _ in
						competion()
					}
				} else {
					DispatchQueue.main.async {
						UIAlertController.showAlertWithOk(title: .localized("Error"), message: .localized("Repository already added."))
					}
				}
			case .failure(let error):
				DispatchQueue.main.async {
					UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
				}
			}
		}
	}
	
	static func exportCertificateAndOpenUrl(using template: String) {
		// An app has a scheme of its own. On the web, it'd be sent to whoever made the link.
		guard let scheme = LinkTarget.scheme(of: template) else {
			DispatchQueue.main.async {
				UIAlertController.showAlertWithOk(
					title: .localized("Export Certificate"),
					message: .localized("Risha didn't send your certificate, as the link asked for it to go to a website instead of an app.")
				)
			}
			return
		}
		
		// Helper that performs the export for a given certificate
		func performExport(for certificate: CertificatePair) {
			guard
				let certificateKeyFile = Storage.shared.getFile(.certificate, from: certificate),
				let certificateKeyFileData = try? Data(contentsOf: certificateKeyFile)
			else {
				return
			}
			
			let base64encodedCert = certificateKeyFileData.base64EncodedString()
			
			var allowedQueryParamAndKey = NSCharacterSet.urlQueryAllowed
			allowedQueryParamAndKey.remove(charactersIn: ";/?:@&=+$, ")
			
			guard let encodedCert = base64encodedCert.addingPercentEncoding(withAllowedCharacters: allowedQueryParamAndKey) else {
				return
			}
			
			let urlStr = template
				.replacingOccurrences(of: "$(BASE64_CERT)", with: encodedCert)
				.replacingOccurrences(of: "$(PASSWORD)", with: certificate.password ?? "")
			
			guard let callbackUrl = URL(string: urlStr) else {
				return
			}
			
			UIApplication.shared.open(callbackUrl)
		}
		
		let certificates = Storage.shared.getAllCertificates()
		guard !certificates.isEmpty else { return }
		
		DispatchQueue.main.async {
			var selectionActions: [UIAlertAction] = []
			
			for cert in certificates {
				var title: String
				let decoded = Storage.shared.getProvisionFileDecoded(for: cert)
				
				title = cert.nickname ?? decoded?.Name ?? .localized("Unknown")
				
				if let getTaskAllow = decoded?.Entitlements?["get-task-allow"]?.value as? Bool, getTaskAllow == true {
					title = "🐞 \(title)"
				}
				
				let selectAction = UIAlertAction(title: title, style: .default) { _ in
					performExport(for: cert)
				}
				selectionActions.append(selectAction)
			}
			
			UIAlertController.showAlertWithCancel(
				title: .localized("Export Certificate"),
				message: .localized("Do you want to export your certificate to an external app? That app will be able to sign apps using your certificate.")
					+ "\n\n" + .localized("It goes to the app that opens %@ links.", arguments: "\(scheme)://"),
				style: .alert,
				actions: selectionActions
			)
		}
	}
}
