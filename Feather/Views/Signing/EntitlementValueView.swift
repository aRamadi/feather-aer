//
//  EntitlementValueView.swift
//  Feather
//

import SwiftUI
import NimbleViews

/// Edits an entitlement that's some text, or a list of it.
struct EntitlementValueView: View {
	private struct Line: Identifiable {
		let id = UUID()
		var text: String
	}
	
	let key: String
	@Binding var value: Any
	/// What the certificate's profile has for it.
	let allowed: Any?
	var title: String = .localized("Entitlement")
	
	@State private var _lines: [Line] = []
	@State private var _isList = false
	@State private var _didLoad = false
	
	// MARK: Body
	var body: some View {
		NBList(title, displayMode: .inline) {
			Section {
				ForEach($_lines) { $line in
					TextField(.localized("Value"), text: $line.text, axis: .vertical)
						.textInputAutocapitalization(.never)
						.autocorrectionDisabled()
						.deleteDisabled(!_isList)
				}
				.onDelete { _lines.remove(atOffsets: $0) }
				
				if _isList {
					Button(.localized("Add"), systemImage: "plus") {
						_lines.append(Line(text: ""))
					}
				}
			} header: {
				Text(verbatim: key)
					.textCase(nil)
			}
			
			let suggestions = _suggestions
			if !suggestions.isEmpty {
				Section {
					ForEach(suggestions, id: \.self) { suggestion in
						Button {
							if _isList {
								_lines.append(Line(text: suggestion))
							} else {
								_lines = [Line(text: suggestion)]
							}
						} label: {
							Label(suggestion, systemImage: _isList ? "plus.circle" : "arrow.up.circle")
						}
					}
				} header: {
					Text(.localized("Allowed by the Certificate"))
				} footer: {
					Text(.localized("One ending in * allows anything that starts the same way."))
				}
			}
		}
		.onAppear {
			guard !_didLoad else { return }
			_didLoad = true
			_isList = !(value is String)
			_lines = (value as? [String] ?? [value as? String ?? ""]).map { Line(text: $0) }
		}
		.onChange(of: _lines.map(\.text)) { _store($0) }
	}
	
	private var _suggestions: [String] {
		let all = allowed as? [String] ?? (allowed as? String).map { [$0] } ?? []
		let used = Set(_lines.map(\.text))
		return all.filter { !used.contains($0) }
	}
	
	private func _store(_ lines: [String]) {
		let lines = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
		value = _isList ? lines.filter { !$0.isEmpty } : lines.first ?? ""
	}
}
