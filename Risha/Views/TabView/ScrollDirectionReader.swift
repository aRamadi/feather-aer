//
//  ScrollDirectionReader.swift
//  Feather
//

import SwiftUI

/// Tells which way the user is scrolling, anywhere in the window.
struct ScrollDirectionReader: UIViewRepresentable {
	/// Called with whether it's back up, each time that changes.
	let onChange: (Bool) -> Void
	
	func makeCoordinator() -> Coordinator { Coordinator() }
	
	func makeUIView(context: Context) -> UIView {
		let view = WindowView()
		view.isUserInteractionEnabled = false
		view.onWindow = { [weak coordinator = context.coordinator] in coordinator?.attach(to: $0) }
		return view
	}
	
	func updateUIView(_ view: UIView, context: Context) {
		context.coordinator.onChange = onChange
	}
	
	static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
		coordinator.attach(to: nil)
	}
	
	private final class WindowView: UIView {
		var onWindow: ((UIWindow?) -> Void)?
		
		override func didMoveToWindow() {
			super.didMoveToWindow()
			onWindow?(window)
		}
	}
	
	final class Coordinator: NSObject, UIGestureRecognizerDelegate {
		var onChange: (Bool) -> Void = { _ in }
		private var _isUp: Bool?
		/// Where the finger last turned around.
		private var _turn: CGFloat = 0
		private lazy var _pan: UIPanGestureRecognizer = {
			let pan = UIPanGestureRecognizer(target: self, action: #selector(_moved))
			// Everything else keeps working as if this wasn't there.
			pan.cancelsTouchesInView = false
			pan.delaysTouchesEnded = false
			pan.delegate = self
			return pan
		}()
		
		func attach(to window: UIWindow?) {
			_pan.view?.removeGestureRecognizer(_pan)
			window?.addGestureRecognizer(_pan)
		}
		
		func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }
		
		@objc private func _moved(_ pan: UIPanGestureRecognizer) {
			let position = pan.translation(in: pan.view)
			if pan.state == .began { _turn = 0 }
			
			// The finger moves down to scroll up. A little is needed, as nobody holds it still.
			let distance = position.y - _turn
			if _isUp == true, distance > 0 { _turn = position.y }
			if _isUp == false, distance < 0 { _turn = position.y }
			guard abs(distance) > 10, abs(position.y) > abs(position.x), _isUp != (distance > 0) else { return }
			_isUp = distance > 0
			_turn = position.y
			onChange(distance > 0)
		}
	}
}
