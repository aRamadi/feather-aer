//
//  FRExpirationPillView.swift
//  Feather
//
//  Created by samara on 7.05.2025.
//

import SwiftUI

// MARK: - View
struct FRExpirationPillView: View {
	let title: String
	let revoked: Bool
	let expiration: Date.ExpirationInfo?
	
	var body: some View {
		let textLabel = revoked
			? .localized("Revoked")
			: expiration?.formatted ?? title
		
		// Only filled in when something is wrong.
		let warning = revoked
			? Color.red
			: expiration.flatMap { $0.needsAttention ? $0.color.opacity(0.85) : nil }
		
		HStack(spacing: 4) {
			if warning != nil {
				Image(systemName: revoked ? "xmark.octagon" : expiration?.icon ?? "clock")
					.imageScale(.small)
					.accessibilityHidden(true)
			}
			Text(textLabel)
				.lineLimit(1)
		}
			.fixedSize()
			.font(.headline.bold())
			.foregroundStyle(warning == nil ? Color.accentColor : .white)
			.padding(.horizontal, 12)
			.padding(.vertical, 6)
			.background(warning ?? Color(uiColor: .quaternarySystemFill))
			.clipShape(Capsule())
	}
}

