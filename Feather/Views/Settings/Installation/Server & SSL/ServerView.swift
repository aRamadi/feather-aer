//
//  ServerView.swift
//  Feather
//
//  Created by samara on 6.05.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct ServerView: View {
	@Environment(\.scenePhase) private var _scenePhase
	
	@AppStorage("Feather.ipFix") private var _ipFix: Bool = false
	@AppStorage("Feather.serverMethod") private var _serverMethod: Int = 0
	@AppStorage(ServerInstaller.useCustomDomainKey) private var _useCustomDomain: Bool = true
	
	@AppStorage(ServerInstaller.payloadOverHTTPSKey) private var _payloadOverHTTPS: Bool = false
	
	@State private var _customDomain: String?
	@State private var _isTrusted: Bool?
	@State private var _profileServer: LocalCAProfileServer?
	
	private let _serverMethods: [String] = [.localized("Fully Local"), .localized("Semi Local")]
	
	// MARK: Body
	var body: some View {
		Group {
			Section {
				Picker(
					.localized("Server Type"),
					systemImage: "server.rack",
					selection: $_serverMethod
				) {
					ForEach(_serverMethods.indices, id: \.description) { index in
						Text(_serverMethods[index]).tag(index)
					}
				}
				Toggle(
					.localized("Only use localhost address"),
					systemImage: "lifepreserver",
					isOn: $_ipFix
				)
				.disabled(_serverMethod != 1)
			}
			
			if _serverMethod == 0 {
				Section {
					Toggle(.localized("Send Apps Over HTTPS"), systemImage: "lock", isOn: $_payloadOverHTTPS)
				} footer: {
					Text(.localized("Slower, and rarely needed. Apps only go from Feather to iOS on this device, and iOS checks their signature either way. Turn this on if installs get stuck."))
				}
				
				if let _customDomain {
					Section {
						Toggle(.localized("Use Custom Domain"), systemImage: "globe", isOn: $_useCustomDomain)
					} footer: {
						Text(verbatim: .localized("Uses your own certificate for %@. Turn this off to use the local certificate instead.", arguments: _customDomain))
					}
				}
				
				Section {
					Button(.localized("Install Local Certificate"), systemImage: "checkmark.shield") {
						_installLocalCertificate()
					}
					if let _isTrusted {
						LabeledContent(.localized("Status")) {
							Text(_isTrusted ? .localized("Trusted") : .localized("Not Trusted"))
						}
					}
				} footer: {
					Text(.localized("1. Tap Install Local Certificate and allow the download in Safari.\n2. In the Settings app, open Profile Downloaded and install it.\n3. Go to General > About > Certificate Trust Settings and turn on Feather Local Root CA.\n\nIt's made on this device, and can only be used for localhost addresses."))
				}
			}
		}
		.onAppear(perform: _refresh)
		.onChange(of: _scenePhase) { phase in
			if phase == .active { _refresh() }
		}
	}
	
	private func _refresh() {
		_customDomain = ServerInstaller.customCertificate()?.hostname
		
		// Evaluating trust can block, so keep it off the main thread.
		Task.detached(priority: .userInitiated) {
			let isTrusted = try? ServerInstaller.isLocalCertificateTrusted()
			await MainActor.run { _isTrusted = isTrusted }
		}
	}
	
	private func _installLocalCertificate() {
		do {
			let server = LocalCAProfileServer(der: try LocalCAKeychain.root().der)
			_profileServer?.stop()
			_profileServer = server
			
			// Opening Safari suspends us, so ask for enough time to respond to it.
			var task = UIBackgroundTaskIdentifier.invalid
			let finish = {
				server.stop()
				guard task != .invalid else { return }
				UIApplication.shared.endBackgroundTask(task)
				task = .invalid
			}
			task = UIApplication.shared.beginBackgroundTask(expirationHandler: finish)
			DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: finish)
			
			try server.start { result in
				switch result {
				case .success(let url):
					UIApplication.shared.open(url)
				case .failure(let error):
					finish()
					_showError(error)
				}
			}
		} catch {
			_showError(error)
		}
	}
	
	private func _showError(_ error: Error) {
		UIAlertController.showAlertWithOk(
			title: .localized("Error"),
			message: error.localizedDescription
		)
	}
}
