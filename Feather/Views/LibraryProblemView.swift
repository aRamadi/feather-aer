//
//  LibraryProblemView.swift
//  Feather
//

import SwiftUI
import NimbleViews

// MARK: - View
/// Shown in place of the app when its database can't be opened.
struct LibraryProblemView: View {
	let problem: StoreLoader.Problem
	
	@Environment(\.scenePhase) private var _scenePhase
	@State private var _isStartOverPresenting = false
	
	// MARK: Body
	var body: some View {
		ScrollView {
			VStack(spacing: 16) {
				Image(systemName: "externaldrive.badge.exclamationmark")
					.font(.system(size: 52))
					.foregroundStyle(.orange)
				Text(.localized("Feather Can't Open Your Library"))
					.font(.title2.bold())
				Text(_explanation)
					.foregroundStyle(.secondary)
				Text(verbatim: problem.message)
					.font(.caption)
					.foregroundStyle(.secondary)
					.textSelection(.enabled)
				
				Button {
					Storage.shared.retry()
				} label: {
					NBSheetButton(title: .localized("Try Again"), style: .prominent)
				}
				.buttonStyle(.plain)
				.padding(.top)
				
				Button(.localized("Start Over"), role: .destructive) {
					_isStartOverPresenting = true
				}
			}
			.multilineTextAlignment(.center)
			.padding(24)
			.padding(.top, 60)
		}
		.onChange(of: _scenePhase) { phase in
			// Such as after making some space, or unlocking the device.
			if phase == .active { Storage.shared.retry() }
		}
		.alert(.localized("Start Over?"), isPresented: $_isStartOverPresenting) {
			Button(.localized("Delete Everything"), role: .destructive) {
				Storage.shared.startOver()
			}
			Button(.localized("Cancel"), role: .cancel) {}
		} message: {
			Text(.localized("This deletes your certificates, sources, and the apps in your Library. It can't be undone. Apps you've already installed stay."))
		}
	}
	
	private var _explanation: String {
		if problem.isDamaged {
			return .localized("The file that lists your apps and certificates is damaged. Nothing has been deleted. If trying again doesn't help, you'll need to start over.")
		}
		if problem.isFull {
			return .localized("Your device is out of space. Nothing has been deleted. Free up some space, then try again.")
		}
		return .localized("Nothing has been deleted. Try again, or restart your device if it keeps happening.")
	}
}
