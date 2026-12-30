//
//  SigningOptionsView.swift
//  Risha
//
//  Created by samara on 15.04.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct ConfigurationView: View {
	@StateObject private var _optionsManager = OptionsManager.shared
	@AppStorage(UpdateInstaller.installsDownloadsKey) private var _installsDownloads = false
	@State var isRandomAlertPresenting = false
	@State var randomString = ""
	
	// MARK: Body
	var body: some View {
		NBList(.localized("Signing Options")) {
			Section {
				NavigationLink(destination: ConfigurationDictView(
					title: .localized("Display Names"),
					dataDict: $_optionsManager.options.displayNames
				)
				) {
					Label(.localized("Display Names"), systemImage: "character.cursor.ibeam")
				}
				NavigationLink(destination: ConfigurationDictView(
					title: .localized("Identifiers"),
					dataDict: $_optionsManager.options.identifiers
				)
				) {
					Label(.localized("Identifiers"), systemImage: "person.text.rectangle")
				}
			}footer: {
				Text(.localized("This allows you to set rules for automatically replacing the Bundle ID/Display Name when signing an app."))
			}
			SigningOptionsView(options: $_optionsManager.options)
			
			Section {
				Toggle(isOn: $_installsDownloads) {
					Label(.localized("Sign and Install After Download"), systemImage: "square.and.arrow.down.on.square")
				}
			} header: {
				Text(.localized("Apps From Sources"))
			} footer: {
				Text(.localized("Get downloads an app, signs it like last time and installs it. If you never signed it before, it gets your default certificate and the options above. Apps you import yourself are only added to the Library."))
			}
		}
		.toolbar {
			NBToolbarMenu(
				systemImage: "character.textbox",
				style: .icon,
				placement: .topBarTrailing
			) {
				_randomMenuItem()
			}
		}
		.alert(_optionsManager.options.ppqString, isPresented: $isRandomAlertPresenting) {
			_randomMenuAlert()
		}
		.onChange(of: _optionsManager.options) { _ in
			_optionsManager.saveOptions()
		}
	}
}

// MARK: - Extension: View
extension ConfigurationView {
	@ViewBuilder
	private func _randomMenuItem() -> some View {
		Section(_optionsManager.options.ppqString) {
			Button(.localized("Change")) {
				isRandomAlertPresenting = true
			}
			Button(.localized("Copy")) {
				UIPasteboard.general.string = _optionsManager.options.ppqString
			}
		}
	}
	
	@ViewBuilder
	private func _randomMenuAlert() -> some View {
		TextField(.localized("String"), text: $randomString)
		Button(.localized("Save")) {
			if !randomString.isEmpty {
				_optionsManager.options.ppqString = randomString
			}
		}
		
		Button(.localized("Cancel"), role: .cancel) {}
	}
}
