//
//  InstallPillsView.swift
//  Feather
//

import SwiftUI
import IDeviceSwift
import NimbleExtensions
import NimbleViews

// MARK: - View
/// The installs carrying on after their sheet was closed.
struct InstallPillsView: View {
	@ObservedObject var manager: InstallManager
	
	private let _limit = 3
	
	var body: some View {
		let installs = manager.background
		
		VStack(spacing: 6) {
			ForEach(installs.prefix(_limit)) { task in
				InstallPillView(task: task)
					.transition(.move(edge: .top).combined(with: .opacity))
			}
			if installs.count > _limit {
				Text(verbatim: "+\(installs.count - _limit)")
					.font(.caption)
					.foregroundColor(.secondary)
			}
		}
		.padding(.horizontal)
		.animation(.spring(), value: installs.map(\.id))
	}
}

// MARK: - View
private struct InstallPillView: View {
	@ObservedObject var task: InstallTask
	@ObservedObject var viewModel: InstallerStatusViewModel
	
	init(task: InstallTask) {
		self.task = task
		self.viewModel = task.viewModel
	}
	
	var body: some View {
		HStack(spacing: 10) {
			Button {
				InstallManager.shared.presented = task
			} label: {
				HStack(spacing: 10) {
					FRAppIconView(app: task.app, size: 28)
					
					VStack(alignment: .leading, spacing: 1) {
						HStack(spacing: 6) {
							Text(verbatim: task.appleTV.map { "\(task.name) → \($0.name)" } ?? task.name)
								.font(.subheadline.weight(.medium))
								.lineLimit(1)
							if AppleTVCheck.isAppleTVApp(task.app) {
								NBBadge("tvOS")
							}
						}
						Label(
							task.isStalled ? .localized("No Progress") : viewModel.statusLabel,
							systemImage: task.isStalled ? "exclamationmark.triangle.fill" : viewModel.statusImage
						)
							.font(.caption)
							.foregroundColor(task.isStalled ? .orange : .secondary)
							.lineLimit(1)
					}
					
					Spacer(minLength: 8)
					
					if task.isActive {
						ProgressView(value: min(1, max(0, viewModel.overallProgress)))
							.progressViewStyle(.linear)
							.frame(width: 54)
					}
				}
				.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			
			Button {
				task.stop()
			} label: {
				Image(systemName: "xmark.circle.fill")
					.foregroundColor(.secondary)
					.padding(6)
					.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.accessibilityLabel(task.isActive ? String.localized("Stop") : String.localized("Dismiss"))
		}
		.padding(.leading, 12)
		.padding(.trailing, 8)
		.padding(.vertical, 7)
		.background(.ultraThinMaterial, in: Capsule())
	}
}
