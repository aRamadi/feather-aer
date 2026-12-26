//
//  EntitlementsTextView.swift
//  Feather
//

import SwiftUI
import NimbleViews

/// Edits all of the entitlements as an XML property list.
struct EntitlementsTextView: View {
	@Environment(\.dismiss) private var _dismiss
	
	@Binding var file: EntitlementsFile
	let profile: EntitlementsFile?
	
	@State private var _text = ""
	@State private var _didLoad = false
	
	// MARK: Body
	var body: some View {
		_PlainTextEditor(text: $_text)
			.ignoresSafeArea(.container, edges: .bottom)
			.navigationTitle(.localized("Entitlements"))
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
				_text = (try? file.xml()).map { String(decoding: $0, as: UTF8.self) } ?? ""
			}
	}
	
	private func _save() {
		do {
			let edited = try EntitlementsFile(data: Data(_text.utf8))
			file = profile.map { edited.fitted(to: $0) } ?? edited
			_dismiss()
		} catch {
			UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
		}
	}
}

/// `TextEditor` turns quotes into curly ones, which breaks XML.
private struct _PlainTextEditor: UIViewRepresentable {
	@Binding var text: String
	
	func makeUIView(context: Context) -> UITextView {
		let view = UITextView()
		view.delegate = context.coordinator
		view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
		view.autocapitalizationType = .none
		view.autocorrectionType = .no
		view.spellCheckingType = .no
		view.smartQuotesType = .no
		view.smartDashesType = .no
		view.smartInsertDeleteType = .no
		view.alwaysBounceVertical = true
		view.keyboardDismissMode = .interactive
		view.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 40, right: 10)
		return view
	}
	
	func updateUIView(_ view: UITextView, context: Context) {
		context.coordinator.text = $text
		if view.text != text { view.text = text }
	}
	
	func makeCoordinator() -> Coordinator {
		Coordinator(text: $text)
	}
	
	final class Coordinator: NSObject, UITextViewDelegate {
		var text: Binding<String>
		
		init(text: Binding<String>) {
			self.text = text
		}
		
		func textViewDidChange(_ textView: UITextView) {
			text.wrappedValue = textView.text
		}
	}
}
