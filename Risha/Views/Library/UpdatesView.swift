//
//  UpdatesView.swift
//  Risha
//

import SwiftUI
import CoreData
import NimbleViews

// MARK: - View
/// The apps in the library that have a newer version in their source.
struct UpdatesView: View {
	@Environment(\.dismiss) private var _dismiss
	@ObservedObject private var _manager = UpdateManager.shared
	@ObservedObject private var _downloads = DownloadManager.shared
	@ObservedObject private var _installer = UpdateInstaller.shared
	
	// MARK: Fetch
	@FetchRequest(entity: Signed.entity(), sortDescriptors: []) private var _signed: FetchedResults<Signed>
	@FetchRequest(entity: Imported.entity(), sortDescriptors: []) private var _imported: FetchedResults<Imported>
	@FetchRequest(entity: AltSource.entity(), sortDescriptors: []) private var _sources: FetchedResults<AltSource>
	/// Which version of an app each one in the library is.
	@FetchRequest(entity: AppSourceMetadata.entity(), sortDescriptors: []) private var _metadata: FetchedResults<AppSourceMetadata>
	
	/// Without the ones that were picked in a source.
	private var _updating: [UpdateInstaller.Item] {
		_installer.items.filter { !$0.isNew }
	}
	
	private var _apps: [AppInfoPresentable] {
		_signed.map { $0 as AppInfoPresentable } + _imported.map { $0 as AppInfoPresentable }
	}
	
	// MARK: Body
	var body: some View {
		let updates = _manager.available(metadata: Array(_metadata))
			.filter { update in !_updating.contains { $0.id == update.id } }
		
		NBNavigationView(.localized("Updates"), displayMode: .inline) {
			List {
				if !_updating.isEmpty {
					Section {
						ForEach(_updating) { item in
							HStack(spacing: 14) {
								_label(item.update)
								Spacer()
								UpdateStateView(state: item.state)
							}
						}
					} header: {
						Text(.localized("Updating"))
					} footer: {
						Text(.localized("Keep Risha open until iOS asks to install them."))
					}
				}
				
				if !updates.isEmpty {
					Section {
						ForEach(updates) { update in
							_row(update)
								.contextMenu {
									Button(.localized("Update and Install"), systemImage: "arrow.down.app") { _installer.start(update) }
									Button(.localized("Download Only"), systemImage: "arrow.down.circle") { _download(update) }
									Button(.localized("Ignore"), systemImage: "bell.slash") { _manager.ignore(update) }
								}
								.swipeActions {
									Button(.localized("Ignore"), systemImage: "bell.slash") { _manager.ignore(update) }
								}
						}
					} footer: {
						Text(.localized("Update downloads an app, signs it like last time and installs it. Hold an app to only download it, or swipe left to ignore its updates."))
					}
				} else if _updating.isEmpty, !_manager.isChecking, _manager.lastCheckedDate != nil {
					Label(.localized("No Updates Found"), systemImage: "checkmark.circle")
						.foregroundStyle(.secondary)
				}
				
				if !_manager.failedSources.isEmpty, !_manager.isChecking {
					Section {
						ForEach(_manager.failedSources, id: \.self) { name in
							Label(name, systemImage: "exclamationmark.triangle")
								.foregroundStyle(.secondary)
						}
					} header: {
						Text(.localized("Couldn't Be Checked"))
					} footer: {
						Text(.localized("These sources didn't load, so their apps may have updates that aren't shown."))
					}
				}
				
				Section {
					Button {
						Task { await _check() }
					} label: {
						HStack {
							Text(_manager.isChecking ? .localized("Checking…") : .localized("Check Again"))
							Spacer()
							if _manager.isChecking { ProgressView() }
						}
					}
					.disabled(_manager.isChecking)
				} footer: {
					Text(.localized("Only apps you downloaded from a source in Risha can be checked."))
				}
			}
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button(.localized("Close")) { _dismiss() }
				}
				ToolbarItem(placement: .confirmationAction) {
					if updates.count > 1 {
						Menu(.localized("Update All")) {
							Button(.localized("Update and Install"), systemImage: "arrow.down.app") {
								updates.filter { _current($0) == nil }.forEach(_installer.start)
							}
							Button(.localized("Download Only"), systemImage: "arrow.down.circle") { updates.forEach(_download) }
						}
							.disabled(updates.allSatisfy { _current($0) != nil })
					}
				}
			}
			.refreshable { await _check() }
			.animation(.smooth, value: updates)
			.animation(.smooth, value: _updating.map(\.id))
		}
		.task {
			// Opening this again soon after doesn't need to load every source again.
			if let last = _manager.lastCheckedDate, last.timeIntervalSinceNow > -600 { return }
			await _check()
		}
	}
}

// MARK: - Extension: View
extension UpdatesView {
	@ViewBuilder
	private func _row(_ update: AppUpdate) -> some View {
		HStack(spacing: 14) {
			_label(update)
			Spacer()
			if let download = _current(update) {
				UpdateProgressView(download: download)
			} else {
				Button {
					_installer.start(update)
				} label: {
					NBButton(.localized("Update"), style: .text)
				}
				.buttonStyle(.borderless)
			}
		}
	}
	
	private func _label(_ update: AppUpdate) -> some View {
		HStack(spacing: 14) {
			if let app = _apps.first(where: { $0.uuid == update.localUUID }) {
				FRAppIconView(app: app, size: 44)
			}
			VStack(alignment: .leading, spacing: 2) {
				Text(verbatim: update.appName)
					.lineLimit(1)
				Text(verbatim: "\(update.localVersion ?? "?") → \(update.remoteVersion)")
					.font(.footnote)
					.foregroundStyle(.secondary)
				if let source = update.sourceProvenance.sourceRepositoryName {
					Text(verbatim: source)
						.font(.caption)
						.foregroundStyle(.secondary)
						.lineLimit(1)
				}
			}
		}
	}
	
	private func _current(_ update: AppUpdate) -> Download? {
		_downloads.downloads.first { $0.url == update.downloadURL && $0.sourceProvenance != nil }
	}
	
	private func _download(_ update: AppUpdate) {
		guard _current(update) == nil else { return }
		_ = _downloads.startDownload(
			from: update.downloadURL,
			id: "RishaManualDownload_Update_\(update.localUUID)",
			sourceProvenance: update.sourceProvenance
		)
	}
	
	private func _check() async {
		await _manager.checkForUpdates(sources: Array(_sources), localApps: _apps)
	}
}

// MARK: - View
private struct UpdateProgressView: View {
	let download: Download
	@State private var _progress = 0.0
	
	var body: some View {
		ProgressView(value: min(max(_progress, 0), 1))
			.frame(width: 70)
			.onReceive(download.$progress.combineLatest(download.$unpackageProgress).receive(on: DispatchQueue.main)) { _ in
				_progress = download.overallProgress
			}
	}
}
