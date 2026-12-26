//
//  SigningEntitlementsView.swift
//  Feather
//
//  Created by samara on 20.04.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct SigningEntitlementsView: View {
	let app: AppInfoPresentable
	let certificate: CertificatePair?
	/// The edited entitlements, or `nil` to use the certificate's as they are.
	@Binding var bindingValue: URL?
	
	@ObservedObject private var _presets = EntitlementPresets.shared
	@State private var _file = EntitlementsFile([:])
	@State private var _profile: EntitlementsFile?
	@State private var _didLoad = false
	@State private var _isImporting = false
	@State private var _isNamingPreset = false
	@State private var _presetName = ""
	@State private var _isAddingCustom = false
	@State private var _customKey = ""
	@State private var _searchText = ""
	/// `nil` while it's still looking.
	@State private var _groups: [SharedGroups.Group]?
	
	// MARK: Body
	var body: some View {
		let refused = _profile.map { _file.refused(by: $0) } ?? []
		
		NBList(.localized("Entitlements")) {
			if !refused.isEmpty, let _profile {
				Section {
					Label(.localized("Some of these aren't allowed by your certificate's profile, so the app won't install."), systemImage: "exclamationmark.triangle.fill")
						.foregroundStyle(.orange)
					Button(.localized("Remove What Isn't Allowed"), systemImage: "wand.and.stars") {
						_file = _file.removingRefused(by: _profile)
					}
				}
			}
			
			_entitlements(refused: refused)
			if _search.isEmpty {
				_groupsSection()
				_presetsSection()
				_startFromSection()
			} else {
				_missingSection()
			}
		}
		.searchable(text: $_searchText, placement: .navigationBarDrawer(displayMode: .always))
		.textInputAutocapitalization(.never)
		.autocorrectionDisabled()
		.toolbar {
			ToolbarItem(placement: .topBarTrailing) { _addMenu() }
		}
		.onAppear(perform: _load)
		.task {
			guard _groups == nil else { return }
			let url = Storage.shared.getAppDirectory(for: app)
			_groups = await Task.detached(priority: .userInitiated) {
				url.map { SharedGroups.find(in: $0) } ?? []
			}.value
		}
		.onChange(of: _file) { _ in _store() }
		.sheet(isPresented: $_isImporting) {
			FileImporterRepresentableView(
				allowedContentTypes: [.xmlPropertyList, .plist, .entitlements],
				onDocumentsPicked: { urls in
					guard let url = urls.first else { return }
					_open { try Data(contentsOf: url) }
				}
			)
			.ignoresSafeArea()
		}
		.alert(.localized("Save as Preset"), isPresented: $_isNamingPreset) {
			TextField(.localized("Name"), text: $_presetName)
			Button(.localized("Save")) { _savePreset() }
			Button(.localized("Cancel"), role: .cancel) {}
		} message: {
			Text(.localized("A preset with the same name is replaced."))
		}
		.alert(.localized("Add Entitlement"), isPresented: $_isAddingCustom) {
			TextField("com.apple.developer.example", text: $_customKey)
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()
			Button(.localized("On or Off")) { _addCustom(true) }
			Button(.localized("Text")) { _addCustom("") }
			Button(.localized("List")) { _addCustom([String]()) }
			Button(.localized("Cancel"), role: .cancel) {}
		} message: {
			Text(.localized("Enter its key, then choose what kind of value it has."))
		}
	}
}

// MARK: - Extension: View
extension SigningEntitlementsView {
	@ViewBuilder
	private func _entitlements(refused: [String]) -> some View {
		let keys = _file.values.keys.sorted().filter { _isFound($0, _file.values[$0]) }
		
		Section {
			if !_file.values.isEmpty, keys.isEmpty {
				Text(.localized("None found."))
					.foregroundStyle(.secondary)
			}
			if _file.values.isEmpty {
				Text(.localized("No Entitlements listed."))
					.font(.footnote)
					.foregroundColor(.disabled())
			}
			ForEach(keys, id: \.self) { key in
				_row(key, isRefused: refused.contains(key))
			}
			NavigationLink {
				EntitlementsTextView(file: $_file, profile: _profile)
			} label: {
				Label(.localized("Edit as Text"), systemImage: "curlybraces")
			}
		} footer: {
			Text(.localized("Only what your certificate's profile allows will work. The app and team identifiers always come from the certificate."))
		}
	}
	
	private var _search: String {
		_searchText.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	
	/// Whether its key or value has what's being searched for.
	private func _isFound(_ key: String, _ value: Any?) -> Bool {
		_search.isEmpty
			|| key.localizedCaseInsensitiveContains(_search)
			|| value.map { _summary($0).localizedCaseInsensitiveContains(_search) } == true
	}
	
	/// The ones the certificate allows that aren't in the list.
	private var _missingKeys: [String] {
		(_profile?.values.keys.sorted() ?? []).filter {
			_file.values[$0] == nil && !EntitlementsFile.identityKeys.contains($0)
		}
	}
	
	@ViewBuilder
	private func _missingSection() -> some View {
		let keys = _missingKeys.filter { _isFound($0, _profile?.values[$0]) }
		if !keys.isEmpty {
			NBSection(.localized("Allowed by the Certificate")) {
				ForEach(keys, id: \.self) { key in
					Button {
						_file.values[key] = _profile?.values[key]
					} label: {
						Label { Text(verbatim: key).font(.subheadline) } icon: { Image(systemName: "plus.circle") }
					}
				}
			} footer: {
				Text(.localized("Tap one to add it."))
			}
		}
	}
	
	@ViewBuilder
	private func _row(_ key: String, isRefused: Bool) -> some View {
		if let value = _file.values[key] {
			if EntitlementsFile.identityKeys.contains(key) {
				_label(key, detail: _summary(value), isRefused: false)
			} else {
				Group {
					if EntitlementsFile.isSwitch(value) {
						Toggle(isOn: Binding(
							get: { _file.values[key] as? Bool ?? false },
							set: { _file.values[key] = $0 }
						)) {
							_label(key, detail: nil, isRefused: isRefused)
						}
					} else {
						NavigationLink {
							if value is String || value is [String] {
								EntitlementValueView(
									key: key,
									value: Binding(
										get: { _file.values[key] ?? value },
										set: { _file.values[key] = $0 }
									),
									allowed: _profile?.values[key]
								)
							} else {
								EntitlementsTextView(file: $_file, profile: _profile)
							}
						} label: {
							_label(key, detail: _summary(value), isRefused: isRefused)
						}
					}
				}
				.swipeActions {
					Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
						_file.values[key] = nil
					}
				}
			}
		}
	}
	
	@ViewBuilder
	private func _label(_ key: String, detail: String?, isRefused: Bool) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(verbatim: key)
				.font(.subheadline)
			if let detail {
				Text(verbatim: detail)
					.font(.caption)
					.foregroundStyle(.secondary)
					.lineLimit(3)
			}
			if isRefused {
				Text(.localized("Not allowed by the certificate"))
					.font(.caption)
					.foregroundStyle(.orange)
			}
		}
	}
	
	private func _summary(_ value: Any) -> String {
		switch value {
		case let text as String: text
		case let list as [String]: list.isEmpty ? .localized("Empty") : list.joined(separator: "\n")
		default: String(describing: value)
		}
	}
	
	@ViewBuilder
	private func _groupsSection() -> some View {
		NBSection(.localized("The App's Shared Groups")) {
			if let _groups {
				if _groups.isEmpty {
					Text(.localized("None found."))
						.foregroundStyle(.secondary)
				}
				ForEach(_groups) { group in
					_groupRow(group)
				}
			} else {
				ProgressView()
			}
		} footer: {
			Text(.localized("The app and its extensions share data through these. It only works if your certificate allows the same group, or you turn on Fix Shared App Data when signing."))
		}
	}
	
	@ViewBuilder
	private func _groupRow(_ group: SharedGroups.Group) -> some View {
		let isAllowed = _profile?.allows(group.name, for: SharedGroups.key) == true
		
		VStack(alignment: .leading, spacing: 2) {
			Text(verbatim: group.name)
				.font(.subheadline)
				.textSelection(.enabled)
			Text(isAllowed ? .localized("Allowed by the certificate") : .localized("Not allowed by the certificate"))
				.font(.caption)
				.foregroundStyle(isAllowed ? .green : .orange)
			if group.isFromCode {
				Text(.localized("Found in the app's code"))
					.font(.caption)
					.foregroundStyle(.secondary)
			}
		}
	}
	
	@ViewBuilder
	private func _presetsSection() -> some View {
		NBSection(.localized("Presets")) {
			ForEach(_presets.all) { preset in
				Button {
					_open { preset.data }
				} label: {
					Label(preset.name, systemImage: "bookmark")
				}
				.swipeActions {
					Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
						_presets.delete(preset)
					}
				}
			}
			Button(.localized("Save as Preset"), systemImage: "plus") {
				_presetName = ""
				_isNamingPreset = true
			}
		} footer: {
			Text(.localized("Tap a preset to use it for this app. Its team is changed to match your certificate."))
		}
	}
	
	@ViewBuilder
	private func _startFromSection() -> some View {
		NBSection(.localized("Start From")) {
			Button(.localized("The Certificate's Entitlements"), systemImage: "checkmark.seal") {
				_file = _profile ?? EntitlementsFile([:])
			}
			.disabled(_profile == nil || _file == _profile)
			
			Button(.localized("The App's Own Entitlements"), systemImage: "app.badge") {
				guard let original = EntitlementsFile(app: app) else {
					UIAlertController.showAlertWithOk(
						title: .localized("Entitlements"),
						message: .localized("This app doesn't have any entitlements of its own.")
					)
					return
				}
				_file = _fitted(original)
			}
			
			Button(.localized("Select entitlements file"), systemImage: "folder") {
				_isImporting = true
			}
		} footer: {
			Text(.localized("Each of these replaces the list above."))
		}
	}
	
	@ViewBuilder
	private func _addMenu() -> some View {
		let missing = _missingKeys
		
		Menu {
			if !missing.isEmpty {
				Section(.localized("Allowed by the Certificate")) {
					ForEach(missing, id: \.self) { key in
						Button {
							_file.values[key] = _profile?.values[key]
						} label: {
							Text(verbatim: key)
						}
					}
				}
			}
			Button(.localized("Other"), systemImage: "square.and.pencil") {
				_customKey = ""
				_isAddingCustom = true
			}
		} label: {
			Image(systemName: "plus")
		}
	}
}

// MARK: - Extension: View (editing)
extension SigningEntitlementsView {
	private func _load() {
		// This also appears again on the way back from editing a value.
		guard !_didLoad else { return }
		_didLoad = true
		
		_profile = certificate.flatMap { EntitlementsFile(certificate: $0) }
		if let bindingValue, let data = try? Data(contentsOf: bindingValue), let file = try? EntitlementsFile(data: data) {
			_file = _fitted(file)
		} else {
			_file = _profile ?? EntitlementsFile([:])
		}
	}
	
	/// Keeps the edits for when the app is signed.
	private func _store() {
		guard _file != _profile, !(_file.values.isEmpty && _profile == nil) else {
			if let bindingValue { try? FileManager.default.removeItem(at: bindingValue) }
			bindingValue = nil
			return
		}
		
		let url = bindingValue ?? FileManager.default.temporaryDirectory
			.appendingPathComponent("FeatherEntitlements-\(UUID().uuidString)")
			.appendingPathExtension("entitlements")
		do {
			try _file.xml().write(to: url, options: .atomic)
			bindingValue = url
		} catch {
			UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
		}
	}
	
	private func _fitted(_ file: EntitlementsFile) -> EntitlementsFile {
		_profile.map { file.fitted(to: $0) } ?? file
	}
	
	private func _open(_ data: () throws -> Data) {
		do {
			_file = _fitted(try EntitlementsFile(data: data()))
		} catch {
			UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
		}
	}
	
	private func _savePreset() {
		let name = _presetName.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !name.isEmpty else { return }
		do {
			try _presets.save(_file, as: name)
		} catch {
			UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
		}
	}
	
	private func _addCustom(_ value: Any) {
		let key = _customKey.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !key.isEmpty, _file.values[key] == nil else { return }
		_file.values[key] = value
	}
}
