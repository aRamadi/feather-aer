//
//  TemporaryFilesView.swift
//  Feather
//

import SwiftUI
import NimbleViews

extension TemporaryFile.Kind {
	fileprivate var title: String {
		switch self {
		case .importing: .localized("App Being Imported")
		case .signing: .localized("App Being Signed")
		case .installing: .localized("App Packaged to Install")
		case .tweak: .localized("Unpacked Tweak")
		case .shared: .localized("Opened From Another App")
		case .picked: .localized("Chosen From Files")
		case .backup: .localized("Backup")
		case .deleted: .localized("Deleted App")
		case .download: .localized("Download")
		case .update: .localized("Risha Update")
		case .entitlements: .localized("Edited Entitlements")
		case .other: .localized("Other")
		}
	}
	
	fileprivate var icon: String {
		switch self {
		case .importing: "square.and.arrow.down"
		case .signing: "signature"
		case .installing: "arrow.down.circle"
		case .tweak: "wrench.and.screwdriver"
		case .shared, .picked: "doc"
		case .backup: "externaldrive"
		case .deleted: "trash"
		case .download: "arrow.down.to.line"
		case .update: "arrow.triangle.2.circlepath"
		case .entitlements: "checklist"
		case .other: "questionmark.folder"
		}
	}
}

// MARK: - View
/// Every temporary file, to delete one or all of them.
struct TemporaryFilesView: View {
	@StateObject private var _meter = StorageMeter()
	@State private var _files: [TemporaryFile]?
	@State private var _isAsking = false
	@State private var _isBusy = false
	
	private var _older: [TemporaryFile] { (_files ?? []).filter { !$0.isRecent() } }
	
	private func _size(_ files: [TemporaryFile]) -> String {
		ByteCountFormatter.string(fromByteCount: files.reduce(0) { $0 + $1.size }, countStyle: .file)
	}
	
	// MARK: Body
	var body: some View {
		NBList(.localized("Temporary Files"), displayMode: .inline) {
			if let files = _files {
				_clear(files)
				_list(files)
			} else {
				HStack {
					Text(.localized("Measuring…"))
						.foregroundStyle(.secondary)
					Spacer()
					ProgressView()
				}
			}
		}
		.task { await _load() }
		.refreshable { await _load() }
		.confirmationDialog(.localized("Clear Temporary Files"), isPresented: $_isAsking, titleVisibility: .visible) {
			let files = _files ?? [], older = _older
			if !older.isEmpty, older.count < files.count {
				Button(String.localized("Clear Older Than an Hour (%@)", arguments: _size(older)), role: .destructive) { _delete(older) }
			}
			Button(String.localized("Clear All (%@)", arguments: _size(files)), role: .destructive) { _delete(files) }
			Button(.localized("Cancel"), role: .cancel) {}
		} message: {
			Text(.localized("Your apps, archives, tweaks and certificates stay. If you've just made a backup, save it somewhere first."))
		}
	}
	
	@ViewBuilder
	private func _clear(_ files: [TemporaryFile]) -> some View {
		Section {
			Button(role: .destructive) {
				if _isFree() { _isAsking = true }
			} label: {
				HStack {
					Label(.localized("Clear Temporary Files"), systemImage: "trash")
					Spacer()
					if _isBusy {
						ProgressView()
					} else {
						Text(verbatim: _size(files))
							.foregroundStyle(.secondary)
					}
				}
			}
			.disabled(files.isEmpty || _isBusy)
		} footer: {
			Text(.localized("Risha makes these while it imports, signs and installs. They're also cleared each time it opens."))
		}
	}
	
	@ViewBuilder
	private func _list(_ files: [TemporaryFile]) -> some View {
		Section {
			if files.isEmpty {
				Text(.localized("None found."))
					.foregroundStyle(.secondary)
			}
			ForEach(files) { file in
				_row(file)
					.swipeActions {
						Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
							if _isFree() { _delete([file]) }
						}
					}
			}
		} footer: {
			if !files.isEmpty {
				Text(.localized("Swipe left to delete one."))
			}
		}
		.disabled(_isBusy)
	}
	
	@ViewBuilder
	private func _row(_ file: TemporaryFile) -> some View {
		Label {
			HStack {
				VStack(alignment: .leading, spacing: 2) {
					Text(verbatim: file.kind.title)
					Text(verbatim: file.detail ?? file.id)
						.font(.caption)
						.foregroundStyle(.secondary)
						.lineLimit(1)
						.truncationMode(.middle)
					if let date = file.date {
						Text(date, format: .relative(presentation: .named))
							.font(.caption)
							.foregroundStyle(.secondary)
					}
				}
				Spacer()
				Text(verbatim: _size([file]))
					.font(.subheadline)
					.foregroundStyle(.secondary)
			}
		} icon: {
			Image(systemName: file.kind.icon)
		}
	}
	
	private func _isFree() -> Bool {
		guard _meter.isInUse else { return true }
		UIAlertController.showAlertWithOk(
			title: .localized("Temporary Files"),
			message: .localized("Wait for your downloads and installs to finish, then try again.")
		)
		return false
	}
	
	private func _load() async {
		_files = await Task.detached(priority: .userInitiated) { TemporaryFile.all() }.value
	}
	
	private func _delete(_ files: [TemporaryFile]) {
		guard !_isBusy else { return }
		_isBusy = true
		Task {
			let left = await Task.detached(priority: .userInitiated) { TemporaryFile.delete(files) }.value
			await _load()
			_isBusy = false
			if !left.isEmpty {
				UIAlertController.showAlertWithOk(
					title: .localized("Couldn't Delete Everything"),
					message: left.joined(separator: "\n")
				)
			}
		}
	}
}
