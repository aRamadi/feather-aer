//
//  Date+timeLeft.swift
//  Feather
//
//  Created by samara on 16.04.2025.
//

import Foundation
import SwiftUI

extension Date {
	public struct ExpirationInfo {
		public let formatted: String
		public let color: Color
		public let icon: String
		/// If it has expired or will soon. The theme color can be the same as a warning's, so the color alone doesn't tell.
		public let needsAttention: Bool
	}
	
	/// Gathers data for `ExpirationInfo`
	/// - Parameter now: Date
	/// - Returns: `ExpirationInfo`
	public func expirationInfo(from now: Date = .now) -> ExpirationInfo {
		let timeLeft = self.timeIntervalSince(now)
		
		guard timeLeft > 0 else {
			return ExpirationInfo(
				formatted: .localized("Expired"),
				color: .gray,
				icon: "xmark.octagon",
				needsAttention: true
			)
		}
		
		let daysLeft = Int(timeLeft / 86400)
		let color = Color.expiration(days: daysLeft)
		let isSoon = daysLeft < 30
		
		let formatter = Date._expirationFormatter(for: timeLeft)
		let timeString = formatter.string(from: timeLeft) ?? .localized("%lld days", arguments: daysLeft)
		
		return ExpirationInfo(
			formatted: timeString,
			color: color,
			icon: isSoon ? "exclamationmark.triangle.fill" : "clock",
			needsAttention: isSoon
		)
	}
	
	private static func _expirationFormatter(for interval: TimeInterval) -> DateComponentsFormatter {
		let formatter = DateComponentsFormatter()
		formatter.allowedUnits = interval < 3600
			? [.minute]
			: interval < 86400
			? [.hour]
			: [.day]
		formatter.unitsStyle = .full
		return formatter
	}
}
