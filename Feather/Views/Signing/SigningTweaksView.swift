//
//  SigningTweaksView.swift
//  Feather
//
//  Created by samara on 20.04.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct SigningTweaksView: View {
	@ObservedObject private var _library = TweakLibrary.shared
	@State private var _isAddingPresenting = false
	
	@Binding var options: Options
	
	// MARK: Body
	var body: some View {
		NBList(.localized("Tweaks")) {
			NBSection(.localized("Injection")) {
				SigningOptionsView.picker(
					.localized("Injection Path"),
					systemImage: "doc.badge.gearshape",
					selection: $options.injectPath,
					values: Options.InjectPath.allCases
				)
				SigningOptionsView.picker(
					.localized("Injection Folder"),
					systemImage: "folder.badge.gearshape",
					selection: $options.injectFolder,
					values: Options.InjectFolder.allCases
				)
				
				Toggle(isOn: $options.injectIntoExtensions) {
					Label(.localized("Inject into Extensions"), systemImage: "syringe")
				}
			}
			
			NBSection(.localized("Saved Tweaks")) {
				if _library.all.isEmpty {
					Text(verbatim: .localized("No saved tweaks."))
						.font(.footnote)
						.foregroundColor(.disabled())
				}
				ForEach(_library.all) { tweak in
					_row(tweak)
				}
			} footer: {
				Text(.localized("Tap the ones to inject into this app. Tap + to add more, which are kept for other apps too."))
			}
		}
		.toolbar {
			NBToolbarButton(
				systemImage: "plus",
				style: .icon,
				placement: .topBarTrailing
			) {
				_isAddingPresenting = true
			}
		}
		.addsTweaks(isPresented: $_isAddingPresenting) { added in
			options.injectionFiles += added.filter { !options.injectionFiles.contains($0) }
		}
		.onAppear {
			_library.reload()
			// Some may have been deleted since.
			options.injectionFiles.removeAll { !FileManager.default.fileExists(atPath: $0.path) }
		}
		.animation(.smooth, value: _library.all)
	}
}

// MARK: - Extension: View
extension SigningTweaksView {
	@ViewBuilder
	private func _row(_ tweak: SavedTweak) -> some View {
		let isChosen = options.injectionFiles.contains(tweak.url)
		
		Button {
			if isChosen {
				options.injectionFiles.removeAll { $0 == tweak.url }
			} else {
				options.injectionFiles.append(tweak.url)
			}
		} label: {
			HStack {
				TweakRowView(tweak: tweak)
				Spacer()
				Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
					.foregroundColor(isChosen ? .accentColor : .secondary)
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(isChosen ? .isSelected : [])
		.swipeActions {
			TweakDeleteButton(tweak: tweak) {
				options.injectionFiles.removeAll { $0 == tweak.url }
			}
		}
	}
}
