//
//  InstallLogView.swift
//  Feather
//

import SwiftUI
import NimbleViews

// MARK: - View
/// The logs of signing and of installing, each with one for every app.
struct InstallLogsView: View {
	private enum Kind: CaseIterable {
		case signing, installing
	}
	
	@State private var _kind = Kind.signing
	
	// MARK: Body
	var body: some View {
		NBList(.localized("Logs")) {
			Section {
				Picker(.localized("Logs"), selection: $_kind) {
					Text(.localized("Signing")).tag(Kind.signing)
					Text(.localized("Installing")).tag(Kind.installing)
				}
				.pickerStyle(.segmented)
				.labelsHidden()
				.listRowInsets(EdgeInsets())
				.listRowBackground(Color.clear)
			}
			
			switch _kind {
			case .signing:
				InstallLogsSection(
					logs: .signing,
					none: .localized("Apps you sign are listed here."),
					footer: .localized("What happened the last 40 times you signed an app, with its tweaks.")
				)
			case .installing:
				Section {
					NavigationLink(destination: InstallHelpView()) {
						Label(.localized("If iOS Shows an Error"), systemImage: "questionmark.circle")
					}
				}
				InstallLogsSection(
					logs: .shared,
					none: .localized("Apps you install are listed here."),
					footer: .localized("What happened in your last 20 installs.")
				)
			}
		}
	}
}

private struct InstallLogsSection: View {
	@ObservedObject var logs: InstallLogs
	let none: String
	let footer: String
	
	// MARK: Body
	var body: some View {
		Section {
			if logs.all.isEmpty {
				Text(verbatim: none)
					.foregroundStyle(.secondary)
			}
			ForEach(logs.all) { log in
				NavigationLink {
					InstallLogView(id: log.id, logs: logs)
				} label: {
					_row(log)
				}
				.swipeActions {
					Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
						logs.delete(log)
					}
				}
			}
		} footer: {
			if !logs.all.isEmpty {
				Text(verbatim: footer)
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
/// One app's log. It updates while the app is being signed or installed.
struct InstallLogView: View {
	@Environment(\.dismiss) private var dismiss
	
	let id: UUID?
	var logs: InstallLogs = .shared
	/// Whether it's in a sheet of its own.
	var isSheet = false
	
	// MARK: Body
	var body: some View {
		InstallLogList(id: id, logs: logs)
			.navigationTitle(logs.all.first { $0.id == id }?.name ?? .localized("Logs"))
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				if isSheet {
					NBToolbarButton(.localized("Done"), style: .text, placement: .topBarTrailing) {
						dismiss()
					}
				}
			}
	}
}

// MARK: - View
struct InstallLogList: View {
	@ObservedObject private var _logs: InstallLogs
	@State private var _hasCopied = false
	
	private let _id: UUID?
	/// Room for what's in front of the end of the list.
	private let _bottom: CGFloat
	
	init(id: UUID?, logs: InstallLogs, bottom: CGFloat = 0) {
		_id = id
		_bottom = bottom
		__logs = ObservedObject(wrappedValue: logs)
	}
	
	// MARK: Body
	var body: some View {
		let log = _logs.all.first { $0.id == _id }
		
		ScrollViewReader { proxy in
			List {
				if let log {
					_content(log)
				}
			}
			.onChange(of: log?.lines.count) { count in
				_hasCopied = false
				// Follows along, but leaves a log alone that's being read.
				if let count, count > 0, _id.map(_logs.running.contains) == true {
					proxy.scrollTo(count - 1, anchor: .center)
				}
			}
			// What went wrong is at the end.
			.onChange(of: log?.outcome) { outcome in
				if outcome == .failed, let log {
					withAnimation { proxy.scrollTo(log.lines.count - 1, anchor: .center) }
				}
			}
		}
	}
	
	@ViewBuilder
	private func _content(_ log: InstallLog) -> some View {
		Section {
			Button(_hasCopied ? .localized("Copied") : .localized("Copy Log"), systemImage: _hasCopied ? "checkmark" : "doc.on.doc") {
				UIPasteboard.general.string = log.text
				_hasCopied = true
			}
			if log.isSigning != true, !log.isAppleTV {
				NavigationLink(destination: InstallHelpView()) {
					Label(.localized("If iOS Shows an Error"), systemImage: "questionmark.circle")
				}
			}
		} footer: {
			Text(log.isSigning == true
				 ? .localized("It has the app's bundle ID and groups, but not your certificate's name.")
				 : .localized("It has the app's bundle ID and groups, but not your Apple TV's name."))
		}
		
		Section {
			ForEach(log.lines.indices, id: \.self) { index in
				_line(log.lines[index], in: log)
			}
		} footer: {
			Text(verbatim: log.outcomeLabel)
				.padding(.bottom, _bottom)
		}
	}
	
	@ViewBuilder
	private func _line(_ line: InstallLog.Line, in log: InstallLog) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: 10) {
			Text(verbatim: log.time(of: line))
				.font(.caption.monospacedDigit())
				.foregroundStyle(.secondary)
			if let symbol = line.level?.symbol {
				Image(systemName: symbol)
					.font(.caption)
					.foregroundStyle(line.level?.color ?? .primary)
					.accessibilityLabel(line.level == .success ? .localized("Done") : line.level == .warning ? .localized("Warning") : .localized("Error"))
			}
			Text(verbatim: line.text)
				.font(.footnote)
				.foregroundStyle(line.level?.color ?? .primary)
				.textSelection(.enabled)
		}
	}
}

// MARK: - View
/// The last thing that happened, for where there's only room for one line.
struct InstallLogLastLine: View {
	@ObservedObject var logs: InstallLogs
	let id: UUID?
	
	// MARK: Body
	var body: some View {
		Text(verbatim: logs.all.first { $0.id == id }?.lines.last?.text ?? " ")
			.lineLimit(1)
			.truncationMode(.middle)
	}
}

// MARK: - Labels
private extension InstallLog.Level {
	var color: Color {
		switch self {
		case .step: .primary
		case .detail: .secondary
		case .success: .green
		case .warning: .orange
		case .error: .red
		}
	}
	
	var symbol: String? {
		switch self {
		case .step, .detail: nil
		case .success: "checkmark.circle.fill"
		case .warning: "exclamationmark.triangle.fill"
		case .error: "xmark.octagon.fill"
		}
	}
}

extension InstallLog {
	@MainActor
	var outcomeLabel: String {
		switch outcome {
		case .installed: .localized("Installed")
		case .signed: .localized("Signed")
		case .failed: .localized("Failed")
		case .stopped: .localized("Stopped")
		case nil: _isGoing ? .localized("In Progress") : .localized("Unfinished")
		}
	}
	
	@MainActor
	private var _isGoing: Bool {
		isSigning == true
			? InstallLogs.signing.running.contains(id)
			: InstallManager.shared.installs.contains { $0.logID == id }
	}
}
