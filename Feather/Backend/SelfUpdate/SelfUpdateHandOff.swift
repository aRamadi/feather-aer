//
//  SelfUpdateHandOff.swift
//  Feather
//
//  Works out when iOS has the whole package, and so no longer needs us.
//

import Foundation

/// iOS won't replace an app until it closes, but closing too early cuts off the
/// download it's making from us. It can also ask for the package in parts, or
/// resume a dropped download, so finishing one response isn't enough to go by.
final class SelfUpdateHandOff: @unchecked Sendable {
	private let _size: Int
	private let _settle: TimeInterval
	private let _onReady: @MainActor () -> Void
	private let _queue = DispatchQueue(label: "Feather.SelfUpdateHandOff")
	
	private var _delivered = IndexSet()
	private var _interrupted: [Range<Int>] = []
	private var _active = 0
	private var _generation = 0
	private var _isDone = false
	
	/// - Parameters:
	///   - size: Size of the package, in bytes.
	///   - settle: How long to wait after the last byte, for it to be received.
	///   - onReady: Called once, on the main actor.
	init(size: Int, settle: TimeInterval = 3, onReady: @escaping @MainActor () -> Void) {
		self._size = size
		self._settle = settle
		self._onReady = onReady
	}
	
	func began(_ range: Range<Int>) {
		_queue.async { [self] in
			_active += 1
			_generation += 1
			
			// Resuming part way through means everything before it arrived.
			for interrupted in _interrupted where interrupted.contains(range.lowerBound) {
				_delivered.insert(integersIn: interrupted.lowerBound..<range.lowerBound)
			}
		}
	}
	
	func ended(_ range: Range<Int>, delivered: Bool) {
		_queue.async { [self] in
			_active -= 1
			_generation += 1
			
			if delivered {
				_delivered.insert(integersIn: range)
			} else {
				_interrupted.append(range)
			}
			
			_scheduleIfReady()
		}
	}
	
	private func _scheduleIfReady() {
		guard _isReady else { return }
		let generation = _generation
		
		_queue.asyncAfter(deadline: .now() + _settle) { [weak self] in
			guard let self, _generation == generation, _isReady else { return }
			_isDone = true
			let onReady = _onReady
			Task { @MainActor in onReady() }
		}
	}
	
	private var _isReady: Bool {
		!_isDone && _active == 0 && _size > 0 && _delivered.contains(integersIn: 0..<_size)
	}
}
