//
//  AppIconView.swift
//  Feather
//
//  Created by samara on 19.06.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View extension: Model
extension AppIconView {
	struct AltIcon: Identifiable {
		var displayName: String
		var author: String
		var key: String?
		var image: UIImage
		var id: String { key ?? displayName }
		
		init(displayName: String, author: String, key: String? = nil) {
			self.displayName = displayName
			self.author = author
			self.key = key
			self.image = altImage(key)
		}
	}
	
	static func altImage(_ name: String?) -> UIImage {
		let path = Bundle.main.bundleURL.appendingPathComponent((name ?? "AppIcon60x60") + "@2x.png")
		return UIImage(contentsOfFile: path.path) ?? UIImage()
	}
}

// MARK: - View
struct AppIconView: View {
	/// What was last chosen here, as iOS doesn't always tell.
	static let chosenKey = "Feather.appIcon"
	
	@State private var _current: String? = Self.current
	@State private var _problem: String?
	
	// dont translate
	static let icons: [AltIcon] = [
		AltIcon(displayName: "Risha", author: "aRamadi", key: nil),
		AltIcon(displayName: "Risha (Inverted)", author: "aRamadi", key: "RishaInverted"),
	]
	
	/// Goes back to the default icon if the chosen one isn't in Risha any more.
	static func resetIfRemoved() {
		guard
			let current = UIApplication.shared.alternateIconName,
			!icons.contains(where: { $0.key == current })
		else {
			return
		}
		UserDefaults.standard.removeObject(forKey: chosenKey)
		UIApplication.shared.setAlternateIconName(nil)
	}
	
	/// The key of the icon in use, or `nil` for the default one.
	static var current: String? {
		let key = UIApplication.shared.alternateIconName ?? UserDefaults.standard.string(forKey: chosenKey)
		return icons.contains { $0.key == key } ? key : nil
	}
	
	// MARK: Body
	var body: some View {
		NBList(.localized("App Icon")) {
			Section {
				ForEach(Self.icons) { icon in
					_icon(icon: icon)
				}
			}
		}
		.onAppear {
			_current = Self.current
		}
		.alert(
			.localized("Couldn't Change the Icon"),
			isPresented: Binding(get: { _problem != nil }, set: { if !$0 { _problem = nil } })
		) {
			Button(.localized("OK"), role: .cancel) {}
		} message: {
			Text(verbatim: _problem ?? "")
		}
	}
	
	private func _choose(_ key: String?) {
		let before = _current
		_current = key
		UIApplication.shared.setAlternateIconName(key) { error in
			DispatchQueue.main.async {
				// It can report an error even though it changed.
				if let error, UIApplication.shared.alternateIconName != key {
					_current = before
					_problem = error.localizedDescription
				} else {
					UserDefaults.standard.set(key, forKey: Self.chosenKey)
				}
			}
		}
	}
}

// MARK: - View extension
extension AppIconView {
	@ViewBuilder
	private func _icon(
		icon: AppIconView.AltIcon
	) -> some View {
		Button {
			_choose(icon.key)
		} label: {
			HStack(spacing: 18) {
				Image(uiImage: icon.image)
					.appIconStyle()
				
				NBTitleWithSubtitleView(
					title: icon.displayName,
					subtitle: icon.author,
					linelimit: 0
				)
				
				if _current == icon.key {
					Spacer()
					Image(systemName: "checkmark").bold()
				}
			}
		}
	}
}
