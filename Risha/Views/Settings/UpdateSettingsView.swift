//
//  UpdateSettingsView.swift
//  Risha
//

import SwiftUI
import NimbleViews

// MARK: - View
/// Updates for Risha itself, and how the apps in the library are checked.
struct UpdateSettingsView: View {
	@ObservedObject private var _updater = SelfUpdater.shared
	@ObservedObject private var _apps = UpdateManager.shared
	
	@AppStorage(SelfUpdater.checksKey) private var _checksRisha = false
	@AppStorage(SelfUpdater.checksAppsKey) private var _checksApps = false
	/// Empty for the best one.
	@State private var _certificate = ""
	@State private var _certificates: [CertificatePair] = []
	@State private var _isAppsPresenting = false
	@State private var _signed: AnyApp?
	
	// MARK: Body
	var body: some View {
		NBList(.localized("Updates")) {
			_risha()
			_options()
			_library()
		}
		.sheet(isPresented: $_isAppsPresenting) { UpdatesView() }
		.sheet(item: $_signed) { app in
			InstallPreviewView(app: app.base)
				.presentationDetents([.height(200)])
				.presentationDragIndicator(.visible)
		}
		.onAppear { _certificates = SelfUpdater.certificates() }
		.task {
			if _updater.releases.isEmpty { await _updater.check() }
		}
		.refreshable { await _updater.check() }
	}
}

// MARK: - Extension: View
extension UpdateSettingsView {
	@ViewBuilder
	private func _risha() -> some View {
		NBSection("Risha") {
			LabeledContent(.localized("Installed"), value: _updater.current)
			
			if let release = _updater.newest {
				RishaReleaseView(release: release)
				_installButton(release)
				if _updater.skipped == release.version {
					Button(.localized("Stop Skipping This Version")) { _updater.setSkipped(nil) }
				} else {
					Button(.localized("Skip This Version")) { _updater.setSkipped(release.version) }
				}
			} else if !_updater.releases.isEmpty {
				Label(.localized("You have the newest version."), systemImage: "checkmark.circle")
					.foregroundStyle(.secondary)
			}
			
			if let problem = _updater.problem {
				Label(problem, systemImage: "exclamationmark.triangle")
					.foregroundStyle(.secondary)
			}
			
			Button {
				Task { await _updater.check() }
			} label: {
				HStack {
					Text(_updater.isChecking ? .localized("Checking…") : .localized("Check for Updates"))
					Spacer()
					if _updater.isChecking { ProgressView() }
				}
			}
			.disabled(_updater.isChecking)
			
			if !_updater.releases.isEmpty {
				NavigationLink(.localized("All Versions")) {
					RishaReleasesView { _installButton($0) }
				}
			}
		} footer: {
			Text(.localized("Downloads it, signs it with your certificate and installs it over this one. Your apps and settings stay."))
		}
	}
	
	@ViewBuilder
	private func _installButton(_ release: RishaRelease) -> some View {
		switch _updater.state {
		case .idle:
			Button {
				Task {
					guard await _confirm(release) else { return }
					_install(release)
				}
			} label: {
				switch release.change(from: _updater.current) {
				case .update: Label(.localized("Update"), systemImage: "arrow.down.circle")
				case .reinstall: Label(.localized("Install Again"), systemImage: "arrow.clockwise.circle")
				case .downgrade: Label(.localized("Go Back to This Version"), systemImage: "arrow.uturn.backward.circle")
				}
			}
		case .downloading(let value):
			_progress(.localized("Downloading"), value: value)
		case .importing:
			_progress(.localized("Preparing"), value: nil)
		case .signing(let value):
			_progress(.localized("Signing"), value: value)
		}
	}
	
	@ViewBuilder
	private func _progress(_ title: String, value: Double?) -> some View {
		VStack(alignment: .leading, spacing: 8) {
			Text(verbatim: value.map { "\(title) \(Int($0 * 100))%" } ?? title)
				.font(.subheadline)
				.monospacedDigit()
			if let value {
				ProgressView(value: min(max(value, 0), 1))
			} else {
				ProgressView()
			}
		}
	}
	
	@ViewBuilder
	private func _options() -> some View {
		Section {
			Toggle(.localized("Check When Risha Opens"), isOn: $_checksRisha)
			if _certificates.count > 1 {
				Picker(.localized("Certificate"), selection: $_certificate) {
					Text(.localized("Automatic")).tag("")
					ForEach(_certificates, id: \.uuid) { certificate in
						Text(verbatim: _name(certificate)).tag(certificate.uuid ?? "")
					}
				}
			}
		} footer: {
			Text(_certificates.isEmpty
				? _reasons()
				: .localized("A new version is marked on the Settings tab. Nothing is installed until you tap Update."))
		}
	}
	
	/// Why there's no certificate to use, for each of them.
	private func _reasons() -> String {
		let reasons = Storage.shared.getAllCertificates().compactMap { certificate in
			SelfUpdater.problem(with: certificate).map { "\(_name(certificate)): \($0)" }
		}
		return ([.localized("None of your certificates can update this copy of Risha. Import the one it was signed with.")] + reasons)
			.joined(separator: "\n\n")
	}
	
	@ViewBuilder
	private func _library() -> some View {
		NBSection(.localized("Apps")) {
			Toggle(.localized("Check When Risha Opens"), isOn: $_checksApps)
			Button(.localized("Show App Updates"), systemImage: "square.grid.2x2") { _isAppsPresenting = true }
		} footer: {
			Text(.localized("Loads your sources to find newer versions of the apps in your Library."))
		}
		
		if !_apps.ignored.isEmpty {
			NBSection(.localized("Ignored Apps")) {
				ForEach(_apps.ignored.keys.sorted(), id: \.self) { key in
					HStack {
						Text(verbatim: _apps.ignored[key] ?? key)
						Spacer()
						Button(.localized("Stop Ignoring")) { _apps.stopIgnoring(key) }
							.buttonStyle(.borderless)
					}
				}
			}
		}
	}
	
	private func _name(_ certificate: CertificatePair) -> String {
		certificate.nickname ?? Storage.shared.getProvisionFileDecoded(for: certificate)?.Name ?? .localized("Unknown")
	}
	
	private func _confirm(_ release: RishaRelease) async -> Bool {
		if release.canReadData { return true }
		return await UIAlertController.confirm(
			title: .localized("Go Back to %@?", arguments: release.version),
			message: .localized("Versions before 3.7.0 can't find your apps, certificates and settings. They're kept, and are back when you update again."),
			action: .localized("Go Back")
		)
	}
	
	private func _install(_ release: RishaRelease) {
		Task {
			UIApplication.shared.isIdleTimerDisabled = true
			defer { UIApplication.shared.isIdleTimerDisabled = false }
			do {
				if let app = try await _updater.prepare(release, certificate: _certificate) {
					_signed = AnyApp(base: app)
				}
			} catch {
				UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
			}
		}
	}
}

// MARK: - View
private struct RishaReleaseView: View {
	let release: RishaRelease
	
	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			Text(verbatim: release.version)
				.font(.headline)
			Text(verbatim: [
				release.date?.formatted(date: .abbreviated, time: .omitted),
				release.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
			].compactMap { $0 }.joined(separator: " · "))
				.font(.caption)
				.foregroundStyle(.secondary)
			if let notes = release.notes, !notes.isEmpty {
				Text(verbatim: notes)
					.font(.footnote)
			}
		}
	}
}

// MARK: - View
private struct RishaReleasesView<Install: View>: View {
	@ObservedObject private var _updater = SelfUpdater.shared
	@State private var _open: String?
	@ViewBuilder let install: (RishaRelease) -> Install
	
	var body: some View {
		NBList(.localized("All Versions"), displayMode: .inline) {
			Section {
				ForEach(_updater.releases) { release in
					DisclosureGroup(isExpanded: Binding(
						get: { _open == release.id },
						set: { _open = $0 ? release.id : nil }
					)) {
						RishaReleaseView(release: release)
						install(release)
					} label: {
						HStack {
							Text(verbatim: release.version)
							Spacer()
							if release.version == _updater.current {
								Text(.localized("Installed"))
									.font(.caption)
									.foregroundStyle(.secondary)
							}
						}
					}
				}
			} footer: {
				Text(.localized("An older version may not have settings or fixes you use now."))
			}
		}
	}
}
