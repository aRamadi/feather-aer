//
//  SourceAppIconView.swift
//  Feather
//

import SwiftUI
import AltSourceKit
import NukeUI

/// A source app's icon, in the wide Apple TV shape for tvOS apps.
struct SourceAppIconView: View {
	let app: ASRepository.App
	let size: CGFloat
	
	var body: some View {
		if let iconURL = app.iconURL {
			LazyImage(url: iconURL) { state in
				if let image = state.image {
					// Some sources don't say an app is for tvOS, but its icon does.
					if app.isAppleTV || _isWide(state.imageContainer?.image) {
						image.appleTVIconStyle(size: size)
					} else {
						image.appIconStyle(size: size)
					}
				} else {
					_placeholder
				}
			}
		} else {
			_placeholder
		}
	}
	
	@ViewBuilder
	private var _placeholder: some View {
		if app.isAppleTV {
			Image("App_Unknown").appleTVIconStyle(size: size)
		} else {
			Image("App_Unknown").appIconStyle(size: size)
		}
	}
	
	private func _isWide(_ image: UIImage?) -> Bool {
		guard let image else { return false }
		return image.size.width > image.size.height * 1.2
	}
}
