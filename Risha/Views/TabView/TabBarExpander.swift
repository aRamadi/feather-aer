//
//  TabBarExpander.swift
//  Feather
//
//  Going through the scroll interaction is based on kara-ui by hzblj (MIT):
//  https://github.com/hzblj/kara-ui
//

import UIKit

/// Makes a tab bar that shrank large again. By itself, iOS only does that at the top of a page or
/// when it's tapped, and turning shrinking off and on again keeps it from shrinking in time.
@available(iOS 26, *)
@MainActor
enum TabBarExpander {
	static func expand(in window: UIWindow) {
		guard
			let root = window.rootViewController,
			// Then it's the sheet that's being scrolled.
			root.presentedViewController == nil,
			let bar = _controller(in: root)?.tabBar
		else {
			return
		}
		if let button = shrunkButton(in: bar) {
			// The same as tapping it, with iOS's own animation.
			button.sendActions(for: .primaryActionTriggered)
		} else {
			_expandByInteraction(bar)
		}
	}
	
	private static func _controller(in root: UIViewController) -> UITabBarController? {
		var left = [root]
		while !left.isEmpty {
			let controller = left.removeFirst()
			if let found = controller as? UITabBarController { return found }
			left += controller.children
		}
		return nil
	}
	
	/// While it's small, a tab bar only has the one button. Otherwise it has one for each tab.
	static func shrunkButton(in bar: UIView) -> UIControl? {
		func controls(in view: UIView) -> [UIControl] {
			guard !view.isHidden, view.alpha > 0.01 else { return [] }
			if let control = view as? UIControl { return [control] }
			return view.subviews.flatMap { controls(in: $0) }
		}
		let found = controls(in: bar)
		guard
			found.count == 1,
			(20...80).contains(found[0].bounds.width),
			found[0].allControlEvents.contains(.primaryActionTriggered)
		else {
			return nil
		}
		return found[0]
	}
	
	/// What tapping the status bar does to it. Only if all of it is there and says that it's small.
	private static func _expandByInteraction(_ bar: UITabBar) {
		func value(_ name: String, of object: Any) -> Any? {
			Mirror(reflecting: object).children.first { $0.label == name }?.value
		}
		let selector = NSSelectorFromString("_observeScrollViewWillScrollToTop:")
		guard
			let variable = class_getInstanceVariable(UITabBar.self, "_visualProvider"),
			let provider = object_getIvar(bar, variable),
			let interaction = value("scrollAwayInteraction", of: provider) as? NSObject,
			interaction.responds(to: selector),
			let progress = value("progress", of: interaction) as? CGFloat, progress > 0,
			let scrollView = value("contentScrollView", of: interaction) as? UIScrollView
		else {
			return
		}
		typealias Action = @convention(c) (AnyObject, Selector, UIScrollView) -> Bool
		_ = unsafeBitCast(interaction.method(for: selector), to: Action.self)(interaction, selector, scrollView)
	}
}
