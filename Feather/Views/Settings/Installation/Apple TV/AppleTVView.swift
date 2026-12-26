//
//  AppleTVView.swift
//  Feather
//

import SwiftUI
import NimbleViews
import IDeviceSwift

// MARK: - Model
@MainActor
final class AppleTVPairingModel: ObservableObject {
	enum Stage: Equatable {
		case idle, connecting, needsCode, checking
	}
	
	@Published private(set) var stage: Stage = .idle
	@Published private(set) var service: AppleTVService?
	@Published var code = ""
	@Published var error: String?
	
	private var _pairing: AppleTVPairing?
	
	func start(_ service: AppleTVService) {
		guard stage == .idle else { return }
		self.service = service
		code = ""
		error = nil
		stage = .connecting
		
		let pairing = AppleTVPairing { [weak self] in
			Task { @MainActor in
				guard self?.stage == .connecting else { return }
				self?.stage = .needsCode
			}
		}
		_pairing = pairing
		let hostName = AppleTVStore.shared.hostName
		
		Task {
			do {
				let record = try await pairing.pair(with: service, hostName: hostName)
				try AppleTVStore.shared.add(record)
			} catch is CancellationError {
			} catch {
				self.error = error.localizedDescription
			}
			// Someone may have cancelled this and started another.
			guard _pairing === pairing else { return }
			_pairing = nil
			self.service = nil
			stage = .idle
		}
	}
	
	func submit() {
		guard stage == .needsCode, _pairing?.submit(code) == true else { return }
		stage = .checking
	}
	
	func cancel() {
		_pairing?.cancel()
	}
}

// MARK: - View
struct AppleTVView: View {
	@StateObject private var _browser = AppleTVBrowser()
	@StateObject private var _model = AppleTVPairingModel()
	@ObservedObject private var _store = AppleTVStore.shared
	@FocusState private var _isCodeFocused: Bool
	
	// MARK: Body
	var body: some View {
		NBList(.localized("Apple TV")) {
			if _browser.isDenied {
				Section {
					Button(.localized("Open Settings"), systemImage: "gear") {
						UIApplication.open(URL(string: UIApplication.openSettingsURLString)!)
					}
				} footer: {
					Text(.localized("Feather can't look for Apple TVs until you turn on Local Network for it in Settings."))
				}
			}
			
			if _model.stage != .idle {
				_pairingSection()
			}
			
			_pairedSection()
			_nearbySection()
		}
		.animation(.default, value: _model.stage)
		.animation(.default, value: _browser.pairable)
		.animation(.default, value: _store.records)
		.onAppear { _browser.start() }
		.onDisappear {
			_model.cancel()
			_browser.stop()
		}
		.onChange(of: _model.stage) { stage in
			_isCodeFocused = stage == .needsCode
		}
		.alert(
			.localized("Couldn't Pair"),
			isPresented: Binding(get: { _model.error != nil }, set: { if !$0 { _model.error = nil } })
		) {
			Button(.localized("OK"), role: .cancel) {}
		} message: {
			Text(verbatim: _model.error ?? "")
		}
	}
	
	@ViewBuilder
	private func _pairingSection() -> some View {
		NBSection(_model.service?.displayName ?? "") {
			if _model.stage == .needsCode {
				TextField(.localized("Code on the Apple TV"), text: $_model.code)
					.keyboardType(.numberPad)
					.textContentType(.oneTimeCode)
					.font(.title2.monospacedDigit())
					.focused($_isCodeFocused)
				Button(.localized("Pair"), systemImage: "checkmark") {
					_model.submit()
				}
				.disabled(_model.code.filter(\.isNumber).count != 6)
			} else {
				HStack(spacing: 10) {
					ProgressView()
					Text(verbatim: _model.stage == .checking ? String.localized("Pairing") : String.localized("Connecting"))
				}
			}
			Button(.localized("Cancel"), role: .cancel) {
				_model.cancel()
			}
			.disabled(_model.stage != .needsCode)
		}
	}
	
	@ViewBuilder
	private func _pairedSection() -> some View {
		if !_store.records.isEmpty {
			NBSection(.localized("Paired")) {
				ForEach(_store.records) { record in
					Menu {
						Button(.localized("Copy UDID"), systemImage: "doc.on.doc") {
							UIPasteboard.general.string = record.udid
						}
						Button(.localized("Forget"), systemImage: "trash", role: .destructive) {
							do {
								try _store.forget(record)
							} catch {
								_model.error = error.localizedDescription
							}
						}
					} label: {
						VStack(alignment: .leading, spacing: 2) {
							Text(verbatim: record.name)
								.foregroundColor(.primary)
							Text(verbatim: record.udid)
								.font(.caption.monospaced())
								.foregroundColor(.secondary)
						}
						.frame(maxWidth: .infinity, alignment: .leading)
						.contentShape(Rectangle())
					}
				}
			} footer: {
				Text(.localized("Your certificate has to be for tvOS and include the UDID shown here. An iPhone certificate won't work."))
			}
		}
	}
	
	@ViewBuilder
	private func _nearbySection() -> some View {
		NBSection(.localized("Pair an Apple TV")) {
			if _browser.pairable.isEmpty {
				HStack(spacing: 10) {
					ProgressView()
					Text(.localized("Looking for Apple TVs"))
						.foregroundColor(.secondary)
				}
			}
			ForEach(_browser.pairable) { service in
				Button {
					_model.start(service)
				} label: {
					Label(service.displayName, systemImage: "appletv")
				}
				.disabled(_model.stage != .idle)
			}
		} footer: {
			Text(.localized("On the Apple TV, open Settings > Remotes and Devices > Remote App and Devices and stay on that screen. Both devices need to be on the same Wi-Fi, with any VPN on this one turned off."))
		}
	}
}
