//
//  ImportLink.swift
//  Feather
//

import Foundation

/// Finds the link to import an app from in what was typed or copied.
enum ImportLink {
	/// A link that names an app's file, such as the one for an .ipa.
	static func app(in text: String) -> URL? {
		_links(in: text).first(where: _isApp)
	}
	
	/// Any link, but one to an app's file if there is one.
	static func any(in text: String) -> URL? {
		let links = _links(in: text)
		return links.first(where: _isApp) ?? links.first
	}
	
	/// What was typed, where https:// can be left out.
	static func typed(_ text: String) -> URL? {
		let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
		return _web(text.contains("://") ? text : "https://" + text)
	}
	
	private static func _links(in text: String) -> [URL] {
		let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
		// Links with a space in them would be cut off there by the search below.
		if !text.contains(where: \.isNewline), text.components(separatedBy: "://").count == 2, let url = _web(text) {
			return [url]
		}
		
		let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
		let matches = detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
		return matches.compactMap { $0.url.flatMap { _web($0.absoluteString) } }
	}
	
	private static func _web(_ text: String) -> URL? {
		guard
			let url = URL(string: text),
			let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
			url.host?.isEmpty == false
		else {
			return nil
		}
		return url
	}
	
	/// Some have the file's name after a question mark.
	private static func _isApp(_ url: URL) -> Bool {
		let parts = [url.path] + (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).compactMap(\.value)
		return parts.contains { part in
			let part = part.lowercased()
			return part.hasSuffix(".ipa") || part.hasSuffix(".tipa")
		}
	}
}
