//
//  ThemeColor.swift
//  Feather
//

import Foundation

/// The color that buttons and the like have.
enum ThemeColor {
	static let key = "Feather.userTintColor"
	/// From the icon, but light enough to be read in dark mode too.
	static let standard = "#14898F"
	static let bright = "#1CB5B8"
	static let sand = "#B98B3E"
	
	/// The ones from before 3.4.2 that Risha's own took the place of.
	private static let _replaced = ["#848EF9": standard, "#B496DC": bright, "#FF7A83": sand]
	
	/// Has those who chose one of them get its replacement.
	static func migrate(_ defaults: UserDefaults = .standard) {
		guard let old = defaults.string(forKey: key), let new = _replaced[old.uppercased()] else { return }
		defaults.set(new, forKey: key)
	}
}
