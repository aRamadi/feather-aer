//
//  InstallPreview.swift
//  Feather
//
//  Created by samara on 22.04.2025.
//

import SwiftUI
import NimbleViews
import IDeviceSwift

// MARK: - View
/// Shows an install. Closing this leaves the install running.
struct InstallPreviewView: View {
	@Environment(\.dismiss) private var dismiss
	
	private let _app: AppInfoPresentable
	private let _isSharing: Bool
	@State private var _task: InstallTask?
	@State private var _hasAppeared = false
	
	init(app: AppInfoPresentable, isSharing: Bool = false) {
		self._app = app
		self._isSharing = isSharing
	}
	
	init(task: InstallTask) {
		self._app = task.app
		self._isSharing = task.isSharing
		self.__task = State(initialValue: task)
	}
	
	// MARK: Body
	var body: some View {
		ZStack {
			if let _task {
				InstallPreviewContentView(task: _task)
			} else {
				Color.clear
			}
		}
		.onAppear {
			if _task == nil, !_hasAppeared {
				_task = InstallManager.shared.install(_app, isSharing: _isSharing) { dismiss() }
			}
			_hasAppeared = true
			
			if let _task {
				InstallManager.shared.visibleID = _task.id
			}
		}
		.onDisappear {
			if let _task {
				InstallManager.shared.sheetClosed(for: _task)
			}
		}
		.onReceive(InstallManager.shared.objectWillChange) { _ in
			DispatchQueue.main.async {
				if _task?.isFinished == true { dismiss() }
			}
		}
	}
}

// MARK: - View
private struct InstallPreviewContentView: View {
	@ObservedObject var task: InstallTask
	@ObservedObject var viewModel: InstallerStatusViewModel
	
	init(task: InstallTask) {
		self.task = task
		self.viewModel = task.viewModel
	}
	
	var body: some View {
		let cornerRadius = {
			if #available(iOS 26.0, *) {
				28.0
			} else {
				10.5
			}
		}()
		
		ZStack {
			InstallProgressView(app: task.app, viewModel: viewModel)
			_status()
			_button()
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
		.overlay(alignment: .topTrailing) {
			if AppleTVCheck.isAppleTVApp(task.app) {
				NBBadge("tvOS").padding()
			}
		}
		.background(Color(UIColor.secondarySystemBackground))
		.cornerRadius(cornerRadius)
		.padding()
	}
	
	@ViewBuilder
	private func _status() -> some View {
		Label(
			task.isStalled ? .localized("No Progress") : viewModel.statusLabel,
			systemImage: task.isStalled ? "exclamationmark.triangle.fill" : viewModel.statusImage
		)
			.foregroundColor(task.isStalled ? .orange : .primary)
			.padding()
			.labelStyle(.titleAndIcon)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
			.animation(.smooth, value: viewModel.statusImage)
	}
	
	@ViewBuilder
	private func _button() -> some View {
		ZStack {
			if viewModel.isCompleted, task.appleTV == nil {
				Button {
					UIApplication.openApp(with: task.identifier)
				} label: {
					NBButton("Open", systemImage: "", style: .text)
				}
				.padding()
				.compatTransition()
			} else if task.logID != nil {
				Button {
					task.showLog()
				} label: {
					NBButton("Log", systemImage: "", style: .text)
				}
				.padding()
				.compatTransition()
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
		.animation(.easeInOut(duration: 0.3), value: viewModel.isCompleted)
	}
}
