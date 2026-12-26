//
//  Image+appIconStyle.swift
//  Feather
//
//  Created by samara on 11.04.2025.
//

import SwiftUI

extension Image {
	/// Applies a standard icon style with firmware-aware corner radius
	func appIconStyle(
		size: CGFloat = 56,
		lineWidth: CGFloat = 1,
		isCircle: Bool = false,
		background: Color = .clear
	) -> some View {
		var multiplier: CGFloat = 0.2337
		if #available(iOS 26.0, *) {
			multiplier = 0.2677
		}
		
		let radius = isCircle ? (size / 2) : (size * multiplier)
		
		return self.resizable()
			.scaledToFit()
			.frame(width: size, height: size)
			.background(
				RoundedRectangle(cornerRadius: radius, style: .continuous)
					.fill(background)
			)
			.overlay {
				RoundedRectangle(cornerRadius: radius, style: .continuous)
					.strokeBorder(Color.primary.opacity(0.15), lineWidth: lineWidth)
			}
			.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
	}
	
	/// Apple TV icons are 5:3, so this draws that shape in the middle of the usual
	/// square. A square image is shown whole, over a blurred copy of itself.
	func appleTVIconStyle(size: CGFloat = 56) -> some View {
		let height = size * 0.6
		let shape = RoundedRectangle(cornerRadius: size * 0.12, style: .continuous)
		
		return ZStack {
			self.resizable()
				.scaledToFill()
				.frame(width: size, height: height)
				.blur(radius: size * 0.12, opaque: true)
			self.resizable()
				.scaledToFit()
		}
		.frame(width: size, height: height)
		.clipShape(shape)
		.overlay { shape.strokeBorder(Color.primary.opacity(0.15), lineWidth: 1) }
		.frame(width: size, height: size)
	}
}
