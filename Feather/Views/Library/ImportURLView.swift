//
//  ImportURLView.swift
//  Feather
//

import SwiftUI
import NimbleViews
import UniformTypeIdentifiers

// MARK: - View
/// Downloads an app from a link. A copied link to an .ipa is filled in by itself.
struct ImportURLView: View {
	@Environment(\.dismiss) private var dismiss
	@State private var _text = ""
	@FocusState private var _isFocused: Bool
	
	let onImport: (URL) -> Void
	
	// MARK: Body
	var body: some View {
		NBNavigationView(.localized("Import from URL"), displayMode: .inline) {
			Form {
				Section {
					TextField(.localized("URL"), text: $_text)
						.keyboardType(.URL)
						.textInputAutocapitalization(.never)
						.autocorrectionDisabled()
						.focused($_isFocused)
						.onSubmit(_import)
					// iOS doesn't ask for permission when this is tapped.
					PasteButton(supportedContentTypes: [.url, .plainText], payloadAction: _paste)
				} footer: {
					Text(.localized("A copied link to an .ipa is filled in automatically if you allow pasting. Otherwise, tap Paste."))
				}
			}
			.toolbar {
				NBToolbarButton(role: .cancel)
				NBToolbarButton(
					.localized("Import"),
					style: .text,
					placement: .confirmationAction,
					isDisabled: ImportLink.typed(_text) == nil
				) {
					_import()
				}
			}
			.task {
				// iOS asks on top of this, so let it open first.
				try? await Task.sleep(nanoseconds: 500_000_000)
				guard !Task.isCancelled else { return }
				let link = await CopiedAppLink.get()
				guard _text.isEmpty else { return }
				if let link {
					_text = link.absoluteString
				} else {
					_isFocused = true
				}
			}
		}
		.presentationDetents([.medium, .large])
	}
	
	private func _import() {
		guard let url = ImportLink.typed(_text) else { return }
		onImport(url)
		dismiss()
	}
	
	private func _paste(_ providers: [NSItemProvider]) {
		guard let provider = providers.first else { return }
		if provider.canLoadObject(ofClass: URL.self) {
			_ = provider.loadObject(ofClass: URL.self) { url, _ in
				_fill(url?.absoluteString)
			}
		} else {
			_ = provider.loadObject(ofClass: String.self) { text, _ in
				_fill(text)
			}
		}
	}
	
	private func _fill(_ text: String?) {
		guard let text else { return }
		DispatchQueue.main.async {
			_text = ImportLink.any(in: text)?.absoluteString ?? text.trimmingCharacters(in: .whitespacesAndNewlines)
		}
	}
}

// MARK: - Copied link
@MainActor
private enum CopiedAppLink {
	/// iOS may ask each time it's read, so that's done once for each thing that's copied.
	private static var _last: (change: Int, link: URL?)?
	
	/// - Returns: Nothing if it's not a link to an app, or pasting isn't allowed.
	static func get() async -> URL? {
		let pasteboard = UIPasteboard.general
		let change = pasteboard.changeCount
		if let _last, _last.change == change {
			return _last.link
		}
		
		// Neither of these makes iOS ask.
		let hasURL = pasteboard.hasURLs
		if !hasURL {
			guard pasteboard.hasStrings, await _hasWebLink(pasteboard) else { return nil }
		}
		
		let text = hasURL ? pasteboard.url?.absoluteString : pasteboard.string
		let link = text.flatMap(ImportLink.app)
		_last = (change, link)
		return link
	}
	
	private static func _hasWebLink(_ pasteboard: UIPasteboard) async -> Bool {
		await withCheckedContinuation { continuation in
			pasteboard.detectPatterns(for: [UIPasteboard.DetectionPattern.probableWebURL]) { (result: Result<Set<UIPasteboard.DetectionPattern>, Error>) in
				continuation.resume(returning: (try? result.get())?.contains(.probableWebURL) == true)
			}
		}
	}
}
