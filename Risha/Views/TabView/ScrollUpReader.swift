//
//  ScrollUpReader.swift
//  Feather
//

import SwiftUI

/// Tells when the user scrolls back up, anywhere in the window.
struct ScrollUpReader: UIViewRepresentable {
	/// Called each time they get a little further up.
	let action: (UIWindow) -> Void
	
	func makeCoordinator() -> Coordinator { Coordinator(action: action) }
	
	func makeUIView(context: Context) -> UIView {
		let view = WindowView()
		view.isUserInteractionEnabled = false
		view.onWindow = { [weak coordinator = context.coordinator] in coordinator?.attach(to: $0) }
		return view
	}
	
	func updateUIView(_ view: UIView, context: Context) {}
	
	static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
		coordinator.attach(to: nil)
	}
	
	/// Follows a finger, which moves down to scroll up.
	struct Travel {
		static let step: CGFloat = 20
		/// The furthest up it's been since it last counted.
		private var _top: CGFloat = 0
		
		/// - Returns: Whether it moved down by another step.
		mutating func moved(to position: CGPoint) -> Bool {
			_top = min(_top, position.y)
			guard position.y - _top >= Self.step else { return false }
			_top = position.y
			return true
		}
	}
	
	private final class WindowView: UIView {
		var onWindow: ((UIWindow?) -> Void)?
		
		override func didMoveToWindow() {
			super.didMoveToWindow()
			onWindow?(window)
		}
	}
	
	final class Coordinator: NSObject, UIGestureRecognizerDelegate {
		private let _action: (UIWindow) -> Void
		private var _travel = Travel()
		private lazy var _pan: UIPanGestureRecognizer = {
			let pan = UIPanGestureRecognizer(target: self, action: #selector(_moved))
			// Everything else keeps working as if this wasn't there.
			pan.cancelsTouchesInView = false
			pan.delaysTouchesEnded = false
			pan.delegate = self
			return pan
		}()
		
		init(action: @escaping (UIWindow) -> Void) {
			_action = action
		}
		
		func attach(to window: UIWindow?) {
			_pan.view?.removeGestureRecognizer(_pan)
			window?.addGestureRecognizer(_pan)
		}
		
		func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }
		
		@objc private func _moved(_ pan: UIPanGestureRecognizer) {
			if pan.state == .began { _travel = Travel() }
			guard
				pan.state == .began || pan.state == .changed,
				_travel.moved(to: pan.translation(in: pan.view)),
				let window = pan.view as? UIWindow
			else {
				return
			}
			_action(window)
		}
	}
}
