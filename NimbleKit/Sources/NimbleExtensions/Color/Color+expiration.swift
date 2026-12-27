//
//  UIColor+expiration.swift
//  Feather
//
//  Created by samara on 16.04.2025.
//

import SwiftUI

extension Color {
	static public func expiration(days: Int) -> Color {
		switch days {
		case ..<14:
			return .red
		case 14..<30:
			return .orange
		default:
			return .accentColor
		}
	}
}
