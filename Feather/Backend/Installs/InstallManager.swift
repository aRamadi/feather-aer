//
//  InstallManager.swift
//  Feather
//

import SwiftUI
import IDeviceSwift
import NimbleExtensions

@MainActor
final class InstallManager: ObservableObject {
	static let shared = InstallManager()
	
	@Published private(set) var installs: [InstallTask] = []
	/// The install whose sheet is open, which doesn't need a pill as well.
	@Published var visibleID: UUID?
	/// Set to reopen an install's sheet.
	@Published var presented: InstallTask?
	
	private var _isPlayingAudio = false
	
	var background: [InstallTask] {
		installs.filter { $0.id != visibleID }
	}
	
	/// Starts installing `app`, or returns the install already under way for it.
	/// If it can't be started right now this says why, then calls `onBlocked`.
	func install(
		_ app: AppInfoPresentable,
		isSharing: Bool,
		appleTV: AppleTVRecord? = nil,
		onBlocked: @escaping () -> Void
	) -> InstallTask? {
		if let existing = installs.first(where: { $0.app.uuid == app.uuid && $0.isSharing == isSharing && $0.appleTV?.id == appleTV?.id }) {
			if existing.isActive && !existing.isWaitingForPrompt {
				return existing
			}
			existing.stop()
		}
		
		let task = InstallTask(app: app, isSharing: isSharing, appleTV: appleTV)
		let active = installs.filter { $0.isActive }
		
		// Feather quits at the end of an update, which would cut off the others.
		if active.contains(where: { $0.isSelfUpdate }) || (task.isSelfUpdate && !active.isEmpty) {
			UIAlertController.showAlertWithOk(
				title: .localized("Install"),
				message: .localized("Feather closes when it updates itself, so that can't run alongside other installs. Wait for them to finish, then try again."),
				action: onBlocked
			)
			return nil
		}
		
		installs.append(task)
		_updateAudio()
		task.start()
		return task
	}
	
	func statusChanged(of task: InstallTask) {
		_updateAudio()
		
		guard case .completed = task.viewModel.status else { return }
		
		// Leave it up long enough to be seen.
		Task { [weak self, weak task] in
			try? await Task.sleep(nanoseconds: 5_000_000_000)
			guard let self, let task, self.visibleID != task.id else { return }
			task.stop()
		}
	}
	
	func remove(_ task: InstallTask) {
		installs.removeAll { $0.id == task.id }
		if presented?.id == task.id { presented = nil }
		_updateAudio()
	}
	
	/// Called when a sheet closes. Finished installs have nothing left to show.
	func sheetClosed(for task: InstallTask) {
		if visibleID == task.id { visibleID = nil }
		if !task.isActive { task.stop() }
	}
	
	func closePrompts(except task: InstallTask) {
		installs.filter { $0.id != task.id }.forEach { $0.closePrompt() }
	}
	
	/// Silent audio keeps us running, so iOS can download from us in the background.
	private func _updateAudio() {
		#if !targetEnvironment(macCatalyst)
		let isNeeded = installs.contains(where: { $0.isActive })
		guard isNeeded != _isPlayingAudio else { return }
		_isPlayingAudio = isNeeded
		
		if isNeeded {
			BackgroundAudioManager.shared.start()
		} else {
			BackgroundAudioManager.shared.stop()
		}
		#endif
	}
}
