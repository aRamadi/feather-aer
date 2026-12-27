//
//  SigningOptionsSharedView.swift
//  Feather
//
//  Created by samara on 15.04.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct SigningOptionsView: View {
	@Binding var options: Options
	var temporaryOptions: Options?
	
	// MARK: Body
	var body: some View {
		if temporaryOptions == nil { _protection() }
		_app()
		_features()
		_compatibility()
		_data()
		_tweaks()
		_signing()
		_afterSigning()
	}
	
	@ViewBuilder
	private func _protection() -> some View {
		NBSection(.localized("Protection")) {
			_toggle(
				.localized("PPQ Protection"),
				systemImage: "shield",
				isOn: $options.ppqProtection,
				temporaryValue: temporaryOptions?.ppqProtection
			)
		} footer: {
			Text(.localized("Enabling any protection will append a random string to the bundleidentifiers of the apps you sign, this is to ensure your Apple ID does not get flagged by Apple. However, when using a signing service you can ignore this."))
		}
	}
	
	@ViewBuilder
	private func _app() -> some View {
		NBSection(.localized("App")) {
			Self.picker(
				.localized("Appearance"),
				systemImage: "paintpalette",
				selection: $options.appAppearance,
				values: Options.AppAppearance.allCases
			)
			
			Self.picker(
				.localized("Minimum Requirement"),
				systemImage: "ruler",
				selection: $options.minimumAppRequirement,
				values: Options.MinimumAppRequirement.allCases
			)
			
			_toggle(
				.localized("Force Localize"),
				systemImage: "character.bubble",
				isOn: $options.changeLanguageFilesForCustomDisplayName,
				temporaryValue: temporaryOptions?.changeLanguageFilesForCustomDisplayName,
				detail: .localized("Uses the name you choose in every language.")
			)
		}
	}
	
	@ViewBuilder
	private func _features() -> some View {
		NBSection(.localized("Features")) {
			_toggle(
				.localized("File Sharing"),
				systemImage: "folder.badge.person.crop",
				isOn: $options.fileSharing,
				temporaryValue: temporaryOptions?.fileSharing
			)
			
			_toggle(
				.localized("iTunes File Sharing"),
				systemImage: "music.note.list",
				isOn: $options.itunesFileSharing,
				temporaryValue: temporaryOptions?.itunesFileSharing
			)
			
			_toggle(
				.localized("Pro Motion"),
				systemImage: "speedometer",
				isOn: $options.proMotion,
				temporaryValue: temporaryOptions?.proMotion
			)
			
			_toggle(
				.localized("Game Mode"),
				systemImage: "gamecontroller",
				isOn: $options.gameMode,
				temporaryValue: temporaryOptions?.gameMode
			)
			
			_toggle(
				.localized("iPad Fullscreen"),
				systemImage: "ipad.landscape",
				isOn: $options.ipadFullscreen,
				temporaryValue: temporaryOptions?.ipadFullscreen
			)
		}
	}
	
	@ViewBuilder
	private func _compatibility() -> some View {
		NBSection(.localized("Compatibility")) {
			_toggle(
				.localized("Fix File Picker"),
				systemImage: "doc.badge.arrow.up",
				isOn: $options.fixFilePicker,
				temporaryValue: temporaryOptions?.fixFilePicker,
				detail: .localized("For apps where nothing happens when you pick a file. The app gets a copy, so it can't save changes to the original.")
			)
			
			_toggle(
				.localized("Enable iPhone Duo Support"),
				systemImage: "rectangle.split.2x1",
				isOn: $options.experiment_supportIPhoneDuo,
				temporaryValue: temporaryOptions?.experiment_supportIPhoneDuo,
				detail: .localized("Fills the unfolded screen by marking the app as made for iOS 27.1. It may bring the Liquid Glass look too. Turn it off if the app closes or looks wrong.")
			)
			
			_toggle(
				.localized("Enable Liquid Glass"),
				systemImage: "26.circle",
				isOn: $options.experiment_supportLiquidGlass,
				temporaryValue: temporaryOptions?.experiment_supportLiquidGlass,
				detail: .localized("Has the app try the iOS 26 design. It doesn't suit every app.")
			).disabled(options.experiment_disableLiquidGlass)
			
			_toggle(
				.localized("Disable Liquid Glass"),
				systemImage: "18.circle",
				isOn: $options.experiment_disableLiquidGlass,
				temporaryValue: temporaryOptions?.experiment_disableLiquidGlass
			).disabled(options.experiment_supportLiquidGlass)
		} footer: {
			Text(.localized("The first three are for iPhone and iPad apps only."))
		}
	}
	
	@ViewBuilder
	private func _data() -> some View {
		NBSection(.localized("Data & Extensions")) {
			_toggle(
				.localized("Fix Shared App Data"),
				systemImage: "square.on.square.dashed",
				isOn: $options.fixSharedGroups,
				temporaryValue: temporaryOptions?.fixSharedGroups,
				detail: .localized("Try it if widgets or Top Shelf stay empty. The app and its extensions share data through a group your certificate allows. Apps with the same group can mix data.")
			)
			
			_toggle(
				.localized("Separate Keychain"),
				systemImage: "key",
				isOn: $options.separateKeychain,
				temporaryValue: temporaryOptions?.separateKeychain,
				detail: .localized("Keeps saved logins apart from other apps with the same certificate. Changing this for an app you already have signs you out of it once.")
			)
			
			_toggle(
				.localized("Add Profile to Extensions"),
				systemImage: "puzzlepiece.extension",
				isOn: $options.addProfileToExtensions,
				temporaryValue: temporaryOptions?.addProfileToExtensions,
				detail: .localized("Some extensions need your certificate's profile to find shared data. Turn it off if the app won't install.")
			).disabled(options.removeProvisioning)
		}
	}
	
	@ViewBuilder
	private func _tweaks() -> some View {
		NBSection(.localized("Tweaks")) {
			if temporaryOptions == nil {
				Self.picker(
					.localized("Injection Path"),
					systemImage: "doc.badge.gearshape",
					selection: $options.injectPath,
					values: Options.InjectPath.allCases
				)
				
				Self.picker(
					.localized("Injection Folder"),
					systemImage: "folder.badge.gearshape",
					selection: $options.injectFolder,
					values: Options.InjectFolder.allCases
				)
			}
			
			_toggle(
				.localized("Inject into Extensions"),
				systemImage: "syringe",
				isOn: $options.injectIntoExtensions,
				temporaryValue: temporaryOptions?.injectIntoExtensions
			)
			
			_toggle(
				.localized("Replace Substrate with ElleKit"),
				systemImage: "pencil",
				isOn: $options.experiment_replaceSubstrateWithEllekit,
				temporaryValue: temporaryOptions?.experiment_replaceSubstrateWithEllekit
			)
		}
	}
	
	@ViewBuilder
	private func _signing() -> some View {
		NBSection(.localized("Signing")) {
			Self.picker(
				.localized("Signing Type"),
				systemImage: "signature",
				selection: $options.signingOption,
				values: Options.SigningOption.allCases
			)
			
			_toggle(
				.localized("Merge Entitlements"),
				systemImage: "doc.plaintext",
				isOn: $options.mergeEntitlements,
				temporaryValue: temporaryOptions?.mergeEntitlements,
				detail: .localized("Adds the app's own entitlements to your certificate's.")
			).disabled(options.appEntitlementsFile != nil)
			
			_toggle(
				.localized("Remove Provisioning"),
				systemImage: "doc.badge.gearshape",
				isOn: $options.removeProvisioning,
				temporaryValue: temporaryOptions?.removeProvisioning,
				detail: .localized("Leaves your certificate's profile out of the app, so the app can't find it.")
			)
			
			_toggle(
				.localized("Remove URL Scheme"),
				systemImage: "ellipsis.curlybraces",
				isOn: $options.removeURLScheme,
				temporaryValue: temporaryOptions?.removeURLScheme,
				detail: .localized("Links and other apps can't open the app.")
			)
		}
	}
	
	@ViewBuilder
	private func _afterSigning() -> some View {
		NBSection(.localized("After Signing")) {
			_toggle(
				.localized("Install After Signing"),
				systemImage: "arrow.down.circle",
				isOn: $options.post_installAppAfterSigned,
				temporaryValue: temporaryOptions?.post_installAppAfterSigned
			)
			
			_toggle(
				.localized("Delete After Signing"),
				systemImage: "trash",
				isOn: $options.post_deleteAppAfterSigned,
				temporaryValue: temporaryOptions?.post_deleteAppAfterSigned,
				detail: .localized("Deletes the imported app to save space. The signed one stays.")
			)
		}
	}
	
	@ViewBuilder
	static func picker<SelectionValue: Hashable, T: Hashable & LocalizedDescribable>(
		_ title: String,
		systemImage: String,
		selection: Binding<SelectionValue>,
		values: [T]
	) -> some View {
		Picker(selection: selection) {
			ForEach(values, id: \.self) { value in
				Text(value.localizedDescription)
			}
		} label: {
			Label(title, systemImage: systemImage)
		}
	}
	
	@ViewBuilder
	private func _toggle(
		_ title: String,
		systemImage: String,
		isOn: Binding<Bool>,
		temporaryValue: Bool? = nil,
		detail: String? = nil
	) -> some View {
		Toggle(isOn: isOn) {
			Label {
				VStack(alignment: .leading, spacing: 2) {
					if let tempValue = temporaryValue, tempValue != isOn.wrappedValue {
						Text(title).bold()
					} else {
						Text(title)
					}
					if let detail {
						Text(detail)
							.font(.caption)
							.foregroundStyle(.secondary)
					}
				}
			} icon: {
				Image(systemName: systemImage)
			}
		}
	}
}
