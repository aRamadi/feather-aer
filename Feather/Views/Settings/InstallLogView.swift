//
//  InstallLogView.swift
//  Feather
//

import SwiftUI
import NimbleViews

// MARK: - View
struct InstallLogsView: View {
	@ObservedObject private var _logs = InstallLogs.shared
	
	// MARK: Body
	var body: some View {
		NBList(.localized("Install Log")) {
			Section {
				if _logs.all.isEmpty {
					Text(.localized("Apps you install are listed here."))
						.foregroundStyle(.secondary)
				}
				ForEach(_logs.all) { log in
					NavigationLink {
						InstallLogView(id: log.id)
					} label: {
						_row(log)
					}
					.swipeActions {
						Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
							_logs.delete(log)
						}
					}
				}
			} footer: {
				if !_logs.all.isEmpty {
					Text(.localized("What happened in your last 20 installs."))
				}
			}
		}
	}
	
	@ViewBuilder
	private func _row(_ log: InstallLog) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			HStack {
				Text(verbatim: log.name)
				if log.isAppleTV {
					NBBadge("tvOS")
				}
				Spacer()
				Text(verbatim: log.outcomeLabel)
					.font(.caption)
					.foregroundStyle(log.outcome == .failed ? Color.red : Color.secondary)
			}
			Text(verbatim: log.date.formatted(date: .abbreviated, time: .shortened))
				.font(.caption)
				.foregroundStyle(.secondary)
		}
	}
}

// MARK: - View
/// One install's log. It updates while the install is going.
struct InstallLogView: View {
	@Environment(\.dismiss) private var dismiss
	@ObservedObject private var _logs = InstallLogs.shared
	@State private var _hasCopied = false
	
	let id: UUID?
	/// Whether it's in a sheet of its own.
	var isSheet = false
	
	// MARK: Body
	var body: some View {
		let log = _logs.all.first { $0.id == id }
		
		NBList(log?.name ?? .localized("Install Log"), displayMode: .inline) {
			if let log {
				Section {
					Button(_hasCopied ? .localized("Copied") : .localized("Copy Log"), systemImage: _hasCopied ? "checkmark" : "doc.on.doc") {
						UIPasteboard.general.string = log.text
						_hasCopied = true
					}
				} footer: {
					Text(.localized("It has the app's bundle ID and groups, but not your Apple TV's name."))
				}
				
				Section {
					ForEach(log.lines.indices, id: \.self) { index in
						_line(log.lines[index], in: log)
					}
				} footer: {
					Text(verbatim: log.outcomeLabel)
				}
			}
		}
		.toolbar {
			if isSheet {
				NBToolbarButton(.localized("Done"), style: .text, placement: .topBarTrailing) {
					dismiss()
				}
			}
		}
		.onChange(of: log?.lines.count) { _ in _hasCopied = false }
	}
	
	@ViewBuilder
	private func _line(_ line: InstallLog.Line, in log: InstallLog) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: 10) {
			Text(verbatim: log.time(of: line))
				.font(.caption.monospacedDigit())
				.foregroundStyle(.secondary)
			Text(verbatim: line.text)
				.font(.footnote)
				.textSelection(.enabled)
		}
	}
}

extension InstallLog {
	@MainActor
	var outcomeLabel: String {
		switch outcome {
		case .installed: .localized("Installed")
		case .failed: .localized("Failed")
		case .stopped: .localized("Stopped")
		case nil: InstallManager.shared.installs.contains { $0.logID == id } ? .localized("In Progress") : .localized("Unfinished")
		}
	}
}
