//
//  BatchSigningView.swift
//  Feather
//

import SwiftUI
import NimbleViews

// MARK: - View
/// Signs the apps selected in the library.
struct BatchSigningView: View {
	@Environment(\.dismiss) private var _dismiss
	@ObservedObject private var _history = SigningHistory.shared
	@ObservedObject private var _optionsManager = OptionsManager.shared
	@StateObject private var _signer: BatchSigner
	
	/// For iPhone & iPad apps, and for Apple TV ones.
	@State private var _certificate: String
	@State private var _appleTVCertificate: String
	@State private var _isLikeLastTime = true
	@State private var _isChecking = false
	/// What each app will be called once signed, by its place in the library.
	@State private var _identifiers: [String: String] = [:]
	/// The log of each app that was signed here, by its place in the library.
	@State private var _logIDs: [String: UUID] = [:]
	@State private var _shownLog: ShownLog?
	
	private struct ShownLog: Identifiable {
		let id: UUID
	}
	
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var _certificates: FetchedResults<CertificatePair>
	
	private let _apps: [String: AppInfoPresentable]
	private let _hasPhoneApps: Bool
	private let _hasAppleTVApps: Bool
	
	init(apps: [AppInfoPresentable]) {
		var byID: [String: AppInfoPresentable] = [:]
		var items: [BatchSigner.Item] = []
		for app in apps {
			guard let id = app.uuid, byID[id] == nil else { continue }
			byID[id] = app
			items.append(.init(id: id, name: app.name ?? .localized("Unknown")))
		}
		_apps = byID
		__signer = StateObject(wrappedValue: BatchSigner(items: items))
		
		let phone = apps.first { !AppleTVCheck.isAppleTVApp($0) }
		let appleTV = apps.first { AppleTVCheck.isAppleTVApp($0) }
		_hasPhoneApps = phone != nil
		_hasAppleTVApps = appleTV != nil
		
		func certificate(_ app: AppInfoPresentable?) -> String {
			app.flatMap { AppleTVCheck.certificateID(for: $0, default: SelectedCertificate.id) } ?? ""
		}
		__certificate = State(initialValue: certificate(phone))
		__appleTVCertificate = State(initialValue: certificate(appleTV))
	}
	
	// MARK: Body
	var body: some View {
		NBNavigationView(.localized("Sign Apps"), displayMode: .inline) {
			Form {
				_settings()
				_list()
				_button()
			}
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button(_signer.isFinished ? .localized("Done") : .localized("Close")) { _dismiss() }
						.disabled(_signer.isSigning)
				}
			}
			.animation(.smooth, value: _signer.isSigning)
		}
		.interactiveDismissDisabled(_signer.isSigning)
		.sheet(item: $_shownLog) { log in
			NavigationStack { InstallLogView(id: log.id, logs: .signing, isSheet: true) }
		}
		.task {
			await _history.importSignedApps()
			_refresh()
		}
		.onChange(of: _certificate) { _ in _refresh() }
		.onChange(of: _appleTVCertificate) { _ in _refresh() }
		.onChange(of: _isLikeLastTime) { _ in _refresh() }
		.onChange(of: _signer.isSigning) { UIApplication.shared.isIdleTimerDisabled = $0 }
		.onDisappear(perform: _deleteSigned)
	}
}

// MARK: - Extension: View
extension BatchSigningView {
	@ViewBuilder
	private func _settings() -> some View {
		NBSection(.localized("Signing")) {
			if _hasPhoneApps {
				_certificateRow(.localized("No Certificate"), selection: $_certificate, appleTVOnly: false)
			}
			if _hasAppleTVApps {
				_certificateRow(.localized("No Apple TV Certificate"), selection: $_appleTVCertificate, appleTVOnly: true)
			}
			Toggle(.localized("Sign Like Last Time"), systemImage: "clock.arrow.circlepath", isOn: $_isLikeLastTime)
		} footer: {
			Text(.localized("Apps you've signed with the same certificate before get the same ID, shared app data and keychain. Everything else uses your default signing options."))
		}
		.disabled(_signer.isSigning)
	}
	
	@ViewBuilder
	private func _certificateRow(_ none: String, selection: Binding<String>, appleTVOnly: Bool) -> some View {
		NavigationLink {
			CertificatesView(selectedCert: selection, appleTVOnly: appleTVOnly)
		} label: {
			if let certificate = _certificates.first(where: { $0.uuid == selection.wrappedValue }) {
				CertificatesCellView(cert: certificate)
			} else {
				Text(verbatim: none)
					.foregroundStyle(.secondary)
			}
		}
	}
	
	@ViewBuilder
	private func _list() -> some View {
		let clashes = BatchSigner.clashes(_identifiers)
		
		NBSection(.localized("Apps"), secondary: _signer.items.count.description) {
			ForEach(_signer.items) { item in
				HStack(spacing: 14) {
					if let app = _apps[item.id] {
						FRAppIconView(app: app, size: 44)
					}
					VStack(alignment: .leading, spacing: 2) {
						Text(verbatim: item.name)
							.lineLimit(1)
						Text(verbatim: _identifiers[item.id] ?? "")
							.font(.caption)
							.foregroundStyle(.secondary)
							.lineLimit(1)
							.truncationMode(.middle)
						_detail(item, isClashing: clashes.contains(item.id))
							.font(.caption)
						if let logID = _logIDs[item.id], item.state != .waiting {
							if case .signing = item.state {
								InstallLogLastLine(logs: .signing, id: logID)
									.font(.caption2)
									.foregroundStyle(.secondary)
							}
							Button(.localized("Show Log")) { _shownLog = ShownLog(id: logID) }
								.font(.caption)
								.buttonStyle(.borderless)
						}
					}
					Spacer()
					_status(item.state)
				}
			}
		}
	}
	
	@ViewBuilder
	private func _detail(_ item: BatchSigner.Item, isClashing: Bool) -> some View {
		if case .failed(let message) = item.state {
			Text(verbatim: message).foregroundColor(.red)
		} else if let notice = item.notice {
			Text(verbatim: notice).foregroundColor(.orange)
		} else if isClashing {
			Text(.localized("Another app here has the same ID, so they'd replace each other when installed."))
				.foregroundColor(.orange)
		}
	}
	
	@ViewBuilder
	private func _status(_ state: BatchSigner.State) -> some View {
		switch state {
		case .waiting:
			EmptyView()
		case .signing(let progress):
			Text(verbatim: "\(Int(progress * 100))%")
				.font(.footnote)
				.monospacedDigit()
				.foregroundStyle(.secondary)
		case .signed:
			Image(systemName: "checkmark.circle.fill")
				.foregroundColor(.green)
				.accessibilityLabel(.localized("Signed"))
		case .failed:
			Image(systemName: "exclamationmark.triangle.fill")
				.foregroundColor(.red)
				.accessibilityLabel(.localized("Failed"))
		}
	}
	
	@ViewBuilder
	private func _button() -> some View {
		Section {
			if _signer.isSigning {
				Button(_signer.isStopping ? .localized("Stopping…") : .localized("Stop After This App"), role: .destructive) {
					_signer.stop()
				}
				.disabled(_signer.isStopping)
			} else if !_signer.left.isEmpty {
				Button {
					Task { await _start() }
				} label: {
					Text(verbatim: "\(_signer.isFinished ? String.localized("Try Again") : String.localized("Start Signing")) (\(_signer.left.count))")
				}
			}
		} footer: {
			if _signer.isFinished, !_signer.signed.isEmpty {
				Text(.localized("The signed apps are in your Library, ready to install."))
			} else if _signer.isSigning {
				Text(.localized("Keep Risha open until it's done."))
			}
		}
	}
}

// MARK: - Extension: View (signing)
extension BatchSigningView {
	private func _certificate(for app: AppInfoPresentable) -> CertificatePair? {
		Storage.shared.getCertificate(for: AppleTVCheck.isAppleTVApp(app) ? _appleTVCertificate : _certificate)
	}
	
	private func _record(for app: AppInfoPresentable) -> SigningRecord? {
		SigningSetup.lastRecord(for: app, certificate: _certificate(for: app))
	}
	
	private func _refresh() {
		_identifiers = _apps.compactMapValues { app in
			if _isLikeLastTime, let last = _record(for: app)?.signedIdentifier { return last }
			return SigningSetup.options(
				for: app,
				certificate: _certificate(for: app),
				usual: _optionsManager.options
			).appIdentifier ?? app.identifier
		}
	}
	
	private func _start() async {
		guard !_isChecking else { return }
		_isChecking = true
		var found: [(name: String, issues: [AppCheck.Issue])] = []
		for item in _signer.left {
			guard let app = _apps[item.id] else { continue }
			found.append((item.name, await AppCheck.issues(with: app, options: _optionsManager.options, certificate: _certificate(for: app))))
		}
		let isConfirmed = await AppCheck.confirm(found)
		_isChecking = false
		guard isConfirmed else { return }
		
		await _signer.run { id, progress, notice in
			guard let app = _apps[id] else { return }
			let certificate = _certificate(for: app)
			var options = SigningSetup.options(for: app, certificate: certificate, usual: _optionsManager.options)
			let record = _record(for: app)
			let logID = UUID()
			_logIDs[id] = nil
			
			if _isLikeLastTime, let record {
				try SigningSetup.use(record, in: &options, certificate: certificate)
			}
			if SigningSetup.needsSeparateKeychain(record) {
				options.separateKeychain = true
			}
			if options.fixSharedGroups {
				options.sharedGroup = SigningSetup.sharedGroup(
					for: app,
					options: options,
					allowed: SigningSetup.allowedGroups(options, certificate: certificate),
					// Read again each time, as the last app could have taken one.
					uses: SigningSetup.groupUses()
				)
			}
			
			_logIDs[id] = logID
			try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
				FR.signPackageFile(
					app,
					using: options,
					icon: nil,
					certificate: certificate,
					logID: logID,
					progress: progress,
					notice: notice
				) { error in
					if let error {
						continuation.resume(throwing: error)
					} else {
						continuation.resume()
					}
				}
			}
		}
	}
	
	/// Once this has closed, as it still shows them.
	private func _deleteSigned() {
		guard _optionsManager.options.post_deleteAppAfterSigned else { return }
		for item in _signer.signed {
			if let app = _apps[item.id], !app.isSigned {
				Storage.shared.deleteApp(for: app)
			}
		}
	}
}
