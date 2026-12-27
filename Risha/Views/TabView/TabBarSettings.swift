//
//  TabBarSettings.swift
//  Feather
//

import SwiftUI
import NimbleViews

/// How the tab bar looks, and which tab Feather opens on.
enum TabBarSettings {
	static let showsNamesKey = "Feather.tabBar.showsNames"
	static let shrinksKey = "Feather.tabBar.shrinks"
	static let launchKey = "Feather.tabBar.launch"
	
	static var launchTab: TabEnum {
		let saved = UserDefaults.standard.string(forKey: launchKey).flatMap(TabEnum.init)
		return saved.flatMap { TabEnum.defaultTabs.contains($0) ? $0 : nil } ?? .sources
	}
	
	/// Only iPhone has a tab bar that can shrink, from iOS 26.
	static var canShrink: Bool {
		guard #available(iOS 26, *) else { return false }
		return UIDevice.current.userInterfaceIdiom == .phone
	}
}

// MARK: - View
struct TabBarSettingsSection: View {
	@AppStorage(TabBarSettings.showsNamesKey) private var _showsNames = true
	@AppStorage(TabBarSettings.shrinksKey) private var _shrinks = false
	@AppStorage(TabBarSettings.launchKey) private var _launch = TabEnum.sources.rawValue
	
	var body: some View {
		NBSection(.localized("Tab Bar")) {
			Toggle(.localized("Show Names"), isOn: $_showsNames)
			if TabBarSettings.canShrink {
				Toggle(.localized("Shrink While Scrolling"), isOn: $_shrinks)
			}
			Picker(.localized("Open On Launch"), selection: $_launch) {
				ForEach(TabEnum.defaultTabs, id: \.rawValue) { tab in
					Text(tab.title).tag(tab.rawValue)
				}
			}
		}
	}
}

// MARK: - View
/// A tab's icon, with its name unless that's turned off.
struct TabBarLabel: View {
	let tab: TabEnum
	let showsName: Bool
	
	var body: some View {
		if showsName {
			Label(tab.title, systemImage: tab.icon)
		} else {
			Image(systemName: tab.icon)
				.accessibilityLabel(tab.title)
		}
	}
}

#if compiler(>=6.2)
/// By itself, iOS only makes the bar large again at the top of a page. This does so on the way back up.
@available(iOS 26, *)
private struct ShrinkingTabBar: ViewModifier {
	let shrinks: Bool
	@State private var _isScrollingUp = false
	
	func body(content: Content) -> some View {
		content
			.tabBarMinimizeBehavior(shrinks && !_isScrollingUp ? .onScrollDown : .never)
			.background {
				if shrinks { ScrollDirectionReader { _isScrollingUp = $0 } }
			}
	}
}
#endif

extension View {
	@ViewBuilder
	func tabBarShrinks(_ shrinks: Bool) -> some View {
		#if compiler(>=6.2)
		if #available(iOS 26, *) {
			modifier(ShrinkingTabBar(shrinks: shrinks))
		} else {
			self
		}
		#else
		self
		#endif
	}
}
