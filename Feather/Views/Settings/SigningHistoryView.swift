//
//  SigningHistoryView.swift
//  Feather
//

import SwiftUI
import NimbleViews

// MARK: - View
struct SigningHistoryView: View {
	@ObservedObject private var _history = SigningHistory.shared
	@State private var _searchText = ""
	
	// MARK: Body
	var body: some View {
		let records = _history.all.filter { $0.matches(_searchText) }
		let groups = SigningRecord.grouped(records)
		
		NBList(.localized("Signing History")) {
			if records.isEmpty {
				Text(_searchText.isEmpty ? .localized("Apps you sign are listed here.") : .localized("None found."))
					.foregroundStyle(.secondary)
			}
			ForEach(groups, id: \.[0].id) { group in
				Section {
					ForEach(group) { record in
						NavigationLink {
							SigningRecordView(record: record)
						} label: {
							_row(record)
						}
						.swipeActions {
							Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
								_history.delete(record)
							}
						}
					}
				} header: {
					Text(verbatim: group[0].certificate ?? .localized("Unknown Certificate"))
						.textCase(nil)
				} footer: {
					if group[0].id == groups.last?[0].id {
						Text(.localized("The bundle ID, keychain groups and shared groups each app was signed with, by certificate. Deleting one doesn't change the app."))
					}
				}
			}
		}
		.searchable(text: $_searchText, placement: .navigationBarDrawer(displayMode: .always))
		.task { await _history.importSignedApps() }
	}
	
	@ViewBuilder
	private func _row(_ record: SigningRecord) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			HStack {
				Text(verbatim: record.name ?? .localized("Unknown"))
				if record.isAppleTV {
					NBBadge("tvOS")
				}
				Spacer()
				Text(record.date, style: .date)
					.font(.caption)
					.foregroundStyle(.secondary)
			}
			Text(verbatim: record.signedIdentifier ?? "")
				.font(.caption)
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.truncationMode(.middle)
		}
	}
}

// MARK: - View
/// Everything an app was signed with.
struct SigningRecordView: View {
	@Environment(\.dismiss) private var dismiss
	
	let record: SigningRecord
	/// Uses it for the app that's being signed.
	var onUse: (() -> Void)?
	
	// MARK: Body
	var body: some View {
		NBList(record.name ?? .localized("Signing History")) {
			if let onUse {
				Section {
					Button(.localized("Use These Again"), systemImage: "arrow.uturn.backward") {
						onUse()
						dismiss()
					}
				} footer: {
					Text(.localized("Sets the same bundle ID, keychain groups and shared group for this app, as far as the selected certificate allows them."))
				}
			}
			
			_values(.localized("Bundle ID"), [record.signedIdentifier].compactMap { $0 })
			_values(.localized("Keychain Groups"), record.keychainGroups)
			
			NBSection(.localized("Shared Groups")) {
				_list(record.sharedGroups)
			} footer: {
				Text(record.isFixed
					? .localized("Signed with Fix Shared App Data, so it uses the first of these.")
					: .localized("Signed without Fix Shared App Data. These are the ones it was allowed to use."))
			}
			
			Section {
				if let identifier = record.appIdentifier {
					_detail(.localized("Original ID"), identifier)
				}
				if let version = record.version {
					_detail(.localized("Version"), version)
				}
				if let certificate = record.certificate {
					_detail(.localized("Certificate"), certificate)
				}
				_detail(.localized("Signed"), record.date.formatted(date: .abbreviated, time: .shortened))
			}
		}
	}
	
	@ViewBuilder
	private func _values(_ title: String, _ values: [String]) -> some View {
		NBSection(title) {
			_list(values)
		} footer: {
			EmptyView()
		}
	}
	
	@ViewBuilder
	private func _list(_ values: [String]) -> some View {
		if values.isEmpty {
			Text(.localized("None"))
				.foregroundStyle(.secondary)
		}
		ForEach(values, id: \.self) { value in
			Text(verbatim: value)
				.font(.subheadline)
				.textSelection(.enabled)
		}
	}
	
	@ViewBuilder
	private func _detail(_ title: String, _ value: String) -> some View {
		LabeledContent(title) {
			Text(verbatim: value)
				.textSelection(.enabled)
		}
	}
}
