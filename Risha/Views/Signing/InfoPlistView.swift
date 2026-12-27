//
//  InfoPlistView.swift
//  Feather
//

import SwiftUI
import NimbleViews

// MARK: - View
/// Edits an app's Info.plist for when it's signed.
struct InfoPlistView: View {
	let app: AppInfoPresentable
	@Binding var options: Options
	
	@State private var _original: [String: Any] = [:]
	@State private var _didLoad = false
	@State private var _searchText = ""
	@State private var _showsChanged = false
	@State private var _isAddingCustom = false
	@State private var _customKey = ""
	
	// MARK: Body
	var body: some View {
		let plan = _plan
		let result = plan.applied(to: _original)
		
		NBList("Info.plist") {
			if _search.isEmpty {
				Section {
					NavigationLink {
						BackgroundModesView(selected: _backgroundModes)
					} label: {
						LabeledContent(.localized("Background Modes"), value: "\(_backgroundModes.wrappedValue.count)")
					}
					NavigationLink {
						PlistTextView(title: "Info.plist", value: result) { value in
							guard let values = value as? [String: Any] else { throw PlistTextView.Failure.notDictionary }
							_change { $0.replace(with: values, in: _original) }
						}
					} label: {
						Label(.localized("Edit as Text"), systemImage: "curlybraces")
					}
					Toggle(.localized("Only Show Changes"), isOn: $_showsChanged)
				} footer: {
					Text(.localized("These are written to the app when it's signed. Changing something it relies on can stop it from opening. The identifier is changed on the signing screen."))
				}
			}
			
			_entries(plan, result: result)
			
			if plan.isEdited, _search.isEmpty {
				Section {
					Button(.localized("Undo All Changes"), systemImage: "arrow.uturn.backward", role: .destructive) {
						_change { $0.resetAll() }
					}
				}
			}
		}
		.searchable(text: $_searchText, placement: .navigationBarDrawer(displayMode: .always))
		.textInputAutocapitalization(.never)
		.autocorrectionDisabled()
		.toolbar {
			ToolbarItem(placement: .topBarTrailing) { _addMenu(result) }
		}
		.onAppear(perform: _load)
		.alert(.localized("Add Entry"), isPresented: $_isAddingCustom) {
			TextField(.localized("Key"), text: $_customKey)
				.textInputAutocapitalization(.never)
				.autocorrectionDisabled()
			Button(.localized("On or Off")) { _addCustom(true) }
			Button(.localized("Text")) { _addCustom("") }
			Button(.localized("Number")) { _addCustom(0) }
			Button(.localized("List")) { _addCustom([String]()) }
			Button(.localized("Group")) { _addCustom([String: Any]()) }
			Button(.localized("Cancel"), role: .cancel) {}
		} message: {
			Text(.localized("Enter its key, then choose what kind of value it has."))
		}
	}
}

// MARK: - Extension: View
extension InfoPlistView {
	private var _plan: InfoPlistPlan {
		InfoPlistPlan(options: options, isAppleTV: AppleTVCheck.isAppleTVApp(app))
	}
	
	private var _search: String {
		_searchText.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	
	@ViewBuilder
	private func _entries(_ plan: InfoPlistPlan, result: [String: Any]) -> some View {
		let keys = Set(_original.keys).union(result.keys).sorted().filter { key in
			(!_showsChanged || plan.status(of: key, in: _original) != .original)
				&& (_search.isEmpty
					|| key.localizedCaseInsensitiveContains(_search)
					|| (result[key] ?? _original[key]).map { _summary($0).localizedCaseInsensitiveContains(_search) } == true)
		}
		
		Section {
			if keys.isEmpty {
				Text(.localized("None found."))
					.foregroundStyle(.secondary)
			}
			ForEach(keys, id: \.self) { key in
				_row(key, value: result[key], status: plan.status(of: key, in: _original))
					.swipeActions {
						if result[key] != nil, !InfoPlistPlan.lockedKeys.contains(key) {
							Button(.localized("Remove"), systemImage: "trash", role: .destructive) {
								_change { $0.set(nil, for: key, in: _original) }
							}
						}
						if plan.isEdited(key) {
							Button(.localized("Undo"), systemImage: "arrow.uturn.backward") {
								_change { $0.reset(key) }
							}
							.tint(.blue)
						}
					}
			}
		}
	}
	
	@ViewBuilder
	private func _row(_ key: String, value: Any?, status: InfoPlistPlan.Status) -> some View {
		if let value, !InfoPlistPlan.lockedKeys.contains(key) {
			let binding = Binding<Any>(
				get: { _plan.applied(to: _original)[key] ?? value },
				set: { new in _change { $0.set(new, for: key, in: _original) } }
			)
			
			if EntitlementsFile.isSwitch(value) {
				Toggle(isOn: Binding(
					get: { binding.wrappedValue as? Bool ?? false },
					set: { binding.wrappedValue = $0 }
				)) {
					_label(key, detail: nil, status: status)
				}
			} else {
				NavigationLink {
					if value is String || value is [String] {
						EntitlementValueView(key: key, value: binding, allowed: nil, title: .localized("Entry"))
					} else if value is NSNumber {
						PlistNumberView(key: key, value: binding)
					} else {
						PlistTextView(title: key, value: value) { binding.wrappedValue = $0 }
					}
				} label: {
					_label(key, detail: _summary(value), status: status)
				}
			}
		} else {
			_label(key, detail: (value ?? _original[key]).map(_summary), status: status)
		}
	}
	
	@ViewBuilder
	private func _label(_ key: String, detail: String?, status: InfoPlistPlan.Status) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(verbatim: key)
				.font(.subheadline)
				.strikethrough(status == .removed)
			if let detail {
				Text(verbatim: detail)
					.font(.caption)
					.foregroundStyle(.secondary)
					.lineLimit(3)
			}
			switch status {
			case .original:
				EmptyView()
			case .set:
				Text(.localized("Set by your signing options"))
					.font(.caption)
					.foregroundStyle(.orange)
			case .edited:
				Text(.localized("Edited"))
					.font(.caption)
					.foregroundStyle(.blue)
			case .removed:
				Text(.localized("Will be removed"))
					.font(.caption)
					.foregroundStyle(.red)
			}
		}
	}
	
	private func _summary(_ value: Any) -> String {
		switch value {
		case let text as String:
			return text
		case let list as [String]:
			return list.isEmpty ? .localized("Empty") : list.joined(separator: "\n")
		case let list as [Any]:
			return .localized("%lld items", arguments: list.count)
		case let group as [String: Any]:
			return group.isEmpty ? .localized("Empty") : group.keys.sorted().joined(separator: ", ")
		case let data as Data:
			return ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
		default:
			return String(describing: value)
		}
	}
	
	@ViewBuilder
	private func _addMenu(_ result: [String: Any]) -> some View {
		Menu {
			ForEach(InfoPlistPlan.common, id: \.title) { group in
				let entries = group.entries.filter { result[$0.key] == nil }
				if !entries.isEmpty {
					Menu(group.title) {
						ForEach(entries, id: \.key) { entry in
							Button {
								_change { $0.set(entry.value, for: entry.key, in: _original) }
							} label: {
								Text(verbatim: entry.key)
							}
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
		.accessibilityLabel(.localized("Add Entry"))
	}
}

// MARK: - Extension: View (editing)
extension InfoPlistView {
	private func _load() {
		// This also appears again on the way back from editing a value.
		guard !_didLoad else { return }
		_didLoad = true
		_original = Storage.shared.getAppDirectory(for: app)
			.flatMap { try? Data(contentsOf: $0.appendingPathComponent("Info.plist")) }
			.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any] ?? [:]
	}
	
	private func _change(_ change: (inout InfoPlistPlan) -> Void) {
		var plan = _plan
		change(&plan)
		plan.save(to: &options)
	}
	
	private var _backgroundModes: Binding<[String]> {
		Binding(
			get: { _plan.applied(to: _original)[InfoPlistPlan.backgroundModesKey] as? [String] ?? [] },
			set: { modes in
				_change { $0.set(modes.isEmpty ? nil : modes, for: InfoPlistPlan.backgroundModesKey, in: _original) }
			}
		)
	}
	
	private func _addCustom(_ value: Any) {
		let key = _customKey.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !key.isEmpty, _plan.applied(to: _original)[key] == nil else { return }
		_change { $0.set(value, for: key, in: _original) }
	}
}

// MARK: - View
private struct BackgroundModesView: View {
	@Binding var selected: [String]
	
	var body: some View {
		let known = InfoPlistPlan.backgroundModes
		let others = selected.filter { mode in !known.contains { $0.id == mode } }
		
		NBList(.localized("Background Modes"), displayMode: .inline) {
			Section {
				ForEach(known, id: \.id) { mode in
					_toggle(mode.id, name: mode.name)
				}
				ForEach(others, id: \.self) { mode in
					_toggle(mode, name: mode)
				}
			} footer: {
				Text(.localized("What the app may keep doing when it isn't open. It only helps if the app is made to do it."))
			}
		}
	}
	
	@ViewBuilder
	private func _toggle(_ id: String, name: String) -> some View {
		Toggle(name, isOn: Binding(
			get: { selected.contains(id) },
			set: { isOn in
				selected = isOn ? selected + [id] : selected.filter { $0 != id }
			}
		))
	}
}

// MARK: - View
private struct PlistNumberView: View {
	let key: String
	@Binding var value: Any
	@State private var _text = ""
	
	var body: some View {
		NBList(.localized("Entry"), displayMode: .inline) {
			Section {
				TextField(.localized("Number"), text: $_text)
					.keyboardType(.numbersAndPunctuation)
			} header: {
				Text(verbatim: key)
					.textCase(nil)
			} footer: {
				if _number == nil {
					Text(.localized("Enter a number. Until then, the last one is kept."))
				}
			}
		}
		.onAppear { _text = (value as? NSNumber)?.stringValue ?? "" }
		.onChange(of: _text) { _ in
			if let number = _number { value = number }
		}
	}
	
	private var _number: NSNumber? {
		let text = _text.trimmingCharacters(in: .whitespaces)
		if let whole = Int(text) { return whole as NSNumber }
		return Double(text).flatMap { $0.isFinite ? $0 as NSNumber : nil }
	}
}

// MARK: - View
/// Edits a value as an XML property list.
struct PlistTextView: View {
	enum Failure: LocalizedError {
		case unreadable(String?)
		case notDictionary
		
		var errorDescription: String? {
			switch self {
			case .unreadable(let reason): reason ?? .localized("This isn't a valid property list.")
			case .notDictionary: .localized("An Info.plist has to be a list of keys with values.")
			}
		}
	}
	
	@Environment(\.dismiss) private var _dismiss
	
	let title: String
	let value: Any
	let onSave: (Any) throws -> Void
	
	@State private var _text = ""
	@State private var _didLoad = false
	
	// MARK: Body
	var body: some View {
		PlainTextEditor(text: $_text)
			.ignoresSafeArea(.container, edges: .bottom)
			.navigationTitle(title)
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				NBToolbarButton(
					.localized("Save"),
					style: .text,
					placement: .topBarTrailing
				) {
					_save()
				}
			}
			.onAppear {
				guard !_didLoad else { return }
				_didLoad = true
				_text = (try? PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0))
					.map { String(decoding: $0, as: UTF8.self) } ?? ""
			}
	}
	
	private func _save() {
		do {
			let edited: Any
			do {
				edited = try PropertyListSerialization.propertyList(from: Data(_text.utf8), format: nil)
			} catch {
				throw Failure.unreadable((error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String)
			}
			try onSave(edited)
			_dismiss()
		} catch {
			UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
		}
	}
}
