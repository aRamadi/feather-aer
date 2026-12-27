//
//  UpdatePillsView.swift
//  Feather
//

import SwiftUI

// MARK: - View
/// Apps that are being signed after they were updated. While they download, they're in the download header.
struct UpdatePillsView: View {
	@ObservedObject private var _installer = UpdateInstaller.shared
	
	private var _items: [UpdateInstaller.Item] {
		_installer.items.filter {
			if case .downloading = $0.state { return false }
			return true
		}
	}
	
	// MARK: Body
	var body: some View {
		VStack(spacing: 6) {
			ForEach(_items) { item in
				HStack(spacing: 12) {
					Text(verbatim: item.update.appName)
						.font(.subheadline.weight(.medium))
						.lineLimit(1)
					Spacer()
					UpdateStateView(state: item.state)
				}
				.padding(.horizontal, 16)
				.padding(.vertical, 10)
				.background(.ultraThinMaterial, in: Capsule())
			}
		}
		.padding(.horizontal, _items.isEmpty ? 0 : 16)
		.animation(.smooth, value: _items.map(\.id))
	}
}

// MARK: - View
struct UpdateStateView: View {
	let state: UpdateInstaller.State
	
	// MARK: Body
	var body: some View {
		switch state {
		case .downloading(let progress):
			ProgressView(value: min(max(progress, 0), 1))
				.frame(width: 70)
				.accessibilityLabel(.localized("Downloading"))
		case .waiting:
			Text(.localized("Waiting to Sign"))
				.font(.footnote)
				.foregroundStyle(.secondary)
		case .signing(let progress):
			Text(verbatim: "\(String.localized("Signing")) \(Int(progress * 100))%")
				.font(.footnote)
				.monospacedDigit()
				.foregroundStyle(.secondary)
		}
	}
}
