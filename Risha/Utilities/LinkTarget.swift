//
//  LinkTarget.swift
//  Feather
//

import Foundation

/// Where a link that asks for a certificate wants it sent.
enum LinkTarget {
	/// The scheme of the app it goes to, or `nil` if it isn't an app.
	static func scheme(of template: String) -> String? {
		let template = template.trimmingCharacters(in: .whitespacesAndNewlines)
		guard let end = template.firstIndex(of: ":") else { return nil }
		let scheme = template[..<end].lowercased()
		guard
			let first = scheme.first, first.isASCII, first.isLetter,
			scheme.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) }),
			!["http", "https", "ftp", "mailto", "sms", "tel", "facetime", "file", "data", "javascript", "shortcuts", "workflow"].contains(scheme)
		else {
			return nil
		}
		return scheme
	}
}
