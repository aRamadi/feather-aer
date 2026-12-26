//
//  AppleTVInstallView.swift
//  Feather
//

import SwiftUI
import NimbleViews
import IDeviceSwift

// MARK: - View
/// Picks the Apple TV to install an app on. The install itself runs in the background.
struct AppleTVInstallView: View {
	@Environment(\.dismiss) private var dismiss
	@ObservedObject private var _store = AppleTVStore.shared
	@State private var _problem: String?
	@State private var _selected: AppleTVRecord?
	
	let app: AppInfoPresentable
	
	// MARK: Body
	var body: some View {
		NBNavigationView(.localized("Install to Apple TV"), displayMode: .inline) {
			Form {
				Section {
					HStack(spacing: 18) {
						FRAppIconView(app: app, size: 56)
						NBTitleWithSubtitleView(
							title: app.name ?? .localized("Unknown"),
							subtitle: app.version ?? "",
							linelimit: 1,
							badge: AppleTVCheck.isAppleTVApp(app) ? "tvOS" : nil
						)
					}
				}
				
				if !_store.records.isEmpty {
					NBSection(.localized("Apple TV")) {
						ForEach(_store.records) { record in
							Button {
								_choose(record)
							} label: {
								Label(record.name, systemImage: "appletv")
							}
						}
					} footer: {
						Text(.localized("Keep the Apple TV awake and on the same Wi-Fi. You can use Feather for other things while it installs."))
					}
				}
				
				Section {
					NavigationLink(destination: AppleTVView()) {
						Label(.localized("Pair an Apple TV"), systemImage: "plus")
					}
				}
			}
			.toolbar {
				NBToolbarButton(role: .dismiss)
			}
			.alert(
				.localized("This Probably Won't Work"),
				isPresented: Binding(get: { _problem != nil }, set: { if !$0 { _problem = nil } })
			) {
				Button(.localized("Install Anyway")) {
					if let _selected { _install(on: _selected) }
				}
				Button(.localized("Cancel"), role: .cancel) {}
			} message: {
				Text(verbatim: _problem ?? "")
			}
		}
	}
	
	private func _choose(_ record: AppleTVRecord) {
		_selected = record
		_problem = AppleTVCheck.problem(with: app, on: record)
		if _problem == nil { _install(on: record) }
	}
	
	private func _install(on record: AppleTVRecord) {
		let task = InstallManager.shared.install(app, isSharing: false, appleTV: record) {}
		if task != nil { dismiss() }
	}
}
