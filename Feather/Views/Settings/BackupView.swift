//
//  BackupView.swift
//  Feather
//

import SwiftUI
import NimbleViews
import UniformTypeIdentifiers

// MARK: - View
/// Saves everything Risha keeps to a file, and restores it.
struct BackupView: View {
	@StateObject private var _manager = BackupManager()
	
	@State private var _contents = Backup.Contents()
	@State private var _sizes: (apps: Int64, tweaks: Int64)?
	@State private var _password = ""
	@State private var _repeated = ""
	
	@State private var _isChoosing = false
	@State private var _chosen: URL?
	@State private var _isAskingPassword = false
	@State private var _restorePassword = ""
	
	private var _isBusy: Bool { _manager.state != .idle }
	
	private var _canSave: Bool {
		!_isBusy && _password.count >= Backup.minimumPassword && _password == _repeated
	}
	
	// MARK: Body
	var body: some View {
		NBList(.localized("Backup")) {
			_included()
			_save()
			_restore()
		}
		.task {
			_sizes = await Task.detached(priority: .userInitiated) { Backup.sizes() }.value
		}
		.navigationBarBackButtonHidden(_isBusy)
		.sheet(isPresented: $_isChoosing) {
			FileImporterRepresentableView(
				allowedContentTypes: [.data],
				onDocumentsPicked: { urls in
					guard let url = urls.first else { return }
					if let _chosen { _manager.forget(_chosen) }
					_chosen = url
					// Once the picker has closed, as it can't be shown on top of it.
					DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { _isAskingPassword = true }
				}
			)
			.ignoresSafeArea()
		}
		.alert(.localized("Backup Password"), isPresented: $_isAskingPassword) {
			SecureField(.localized("Enter Password"), text: $_restorePassword)
			Button(.localized("Continue")) {
				let password = _restorePassword
				_restorePassword = ""
				guard let _chosen else { return }
				Task { await _manager.open(_chosen, password: password) }
			}
			Button(.localized("Cancel"), role: .cancel) { _restorePassword = "" }
		} message: {
			Text(.localized("The one you chose when you made it. Nothing is changed yet."))
		}
		.alert(
			.localized("Replace Everything?"),
			isPresented: Binding(get: { _manager.opened != nil }, set: { _ in }),
			presenting: _manager.opened
		) { _ in
			Button(.localized("Replace and Reopen"), role: .destructive) { _manager.replace() }
			Button(.localized("Cancel"), role: .cancel) { _manager.discard() }
		} message: { manifest in
			Text(verbatim: _summary(of: manifest))
		}
		.alert(
			.localized("Error"),
			isPresented: Binding(get: { _manager.problem != nil }, set: { if !$0 { _manager.problem = nil } })
		) {
			Button(.localized("OK"), role: .cancel) {}
		} message: {
			Text(verbatim: _manager.problem ?? "")
		}
	}
	
	private func _summary(of manifest: Backup.Manifest) -> String {
		var lines = [
			String.localized("This backup was made on %@, with Risha %@.", arguments: manifest.date.formatted(date: .abbreviated, time: .shortened), manifest.version),
			.localized("It replaces the certificates, sources, settings, history, logs and Library in this copy. That can't be undone."),
		]
		if !manifest.contents.apps {
			lines.append(.localized("It doesn't have any apps, so your Library will be empty. Your archives stay."))
		}
		if !manifest.contents.tweaks {
			lines.append(.localized("It doesn't have any tweaks, so the ones here stay."))
		}
		return lines.joined(separator: "\n\n")
	}
	
	// MARK: Sections
	@ViewBuilder
	private func _included() -> some View {
		Section {
			_toggle(.localized("Apps & IPAs"), size: _sizes?.apps, isOn: $_contents.apps)
			_toggle(.localized("Tweaks"), size: _sizes?.tweaks, isOn: $_contents.tweaks)
		} header: {
			Text(.localized("Include"))
		} footer: {
			Text(.localized("Certificates and their passwords, sources, settings, signing history, presets, logs, pairings and your domain's certificate are always included. Without apps and tweaks the file is small."))
		}
		.disabled(_isBusy)
	}
	
	@ViewBuilder
	private func _toggle(_ title: String, size: Int64?, isOn: Binding<Bool>) -> some View {
		Toggle(isOn: isOn) {
			VStack(alignment: .leading, spacing: 2) {
				Text(verbatim: title)
				Text(verbatim: size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? .localized("Measuring…"))
					.font(.caption)
					.foregroundStyle(.secondary)
			}
		}
	}
	
	@ViewBuilder
	private func _save() -> some View {
		Section {
			SecureField(.localized("New Password"), text: $_password)
				.textContentType(.newPassword)
				.disabled(_isBusy)
			SecureField(.localized("Repeat Password"), text: $_repeated)
				.textContentType(.newPassword)
				.disabled(_isBusy)
			
			if case .saving(let value) = _manager.state {
				_progress(.localized("Saving…"), value: value)
			} else {
				Button(.localized("Create Backup"), systemImage: "square.and.arrow.up") {
					let password = _password
					let contents = _contents
					Task { await _manager.save(password: password, contents: contents) }
				}
				.disabled(!_canSave)
				if _manager.file != nil, !_isBusy {
					Button(.localized("Save or Share Again"), systemImage: "folder") { _manager.share() }
				}
			}
		} header: {
			Text(.localized("Create"))
		} footer: {
			if !_repeated.isEmpty, _password != _repeated {
				Text(.localized("The passwords don't match."))
			} else {
				Text(.localized("Use at least 8 characters. The backup can't be opened without the password, and it can't be recovered. Choose Save to Files when it's done, and somewhere outside Risha's own folder, as that's deleted with the app."))
			}
		}
	}
	
	@ViewBuilder
	private func _restore() -> some View {
		Section {
			if case .opening(let value) = _manager.state {
				_progress(.localized("Checking…"), value: value)
			} else {
				Button(.localized("Choose Backup"), systemImage: "arrow.counterclockwise") { _isChoosing = true }
					.disabled(_isBusy)
				if let _chosen, !_isBusy, FileManager.default.fileExists(atPath: _chosen.path) {
					Button(.localized("Enter Password Again"), systemImage: "key") { _isAskingPassword = true }
				}
			}
		} header: {
			Text(.localized("Restore"))
		} footer: {
			Text(.localized("Works in any copy of Risha, also one with another bundle ID. The whole file is checked first, and you're asked before anything is replaced."))
		}
	}
	
	@ViewBuilder
	private func _progress(_ title: String, value: Double) -> some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack {
				Text(verbatim: title)
				Spacer()
				Text(value, format: .percent.precision(.fractionLength(0)))
					.foregroundStyle(.secondary)
					.monospacedDigit()
			}
			ProgressView(value: min(1, max(0, value)))
			Text(.localized("Keep Risha open until it's done."))
				.font(.caption)
				.foregroundStyle(.secondary)
		}
		.padding(.vertical, 4)
		Button(.localized("Cancel"), role: .cancel) { _manager.stop() }
	}
}
