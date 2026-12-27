//
//  SigningLogWriter.swift
//  Feather
//

import Foundation

/// Adds to the log of one app that's being signed, from any thread. There can be hundreds
/// of lines a second, so they're shown a few times a second instead of one by one.
final class SigningLogWriter: @unchecked Sendable {
	let id: UUID
	
	private let _logs: InstallLogs
	private let _lock = NSLock()
	private var _waiting: [InstallLog.Line] = []
	private var _isScheduled = false
	
	init(id: UUID, logs: InstallLogs) {
		self.id = id
		self._logs = logs
	}
	
	func add(_ text: String, _ level: InstallLog.Level = .step) {
		_lock.lock()
		_waiting.append(.init(date: Date(), text: text, level: level))
		let isFirst = !_isScheduled
		_isScheduled = true
		_lock.unlock()
		
		guard isFirst else { return }
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
			MainActor.assumeIsolated { self._show() }
		}
	}
	
	@MainActor
	func finish(_ outcome: InstallLog.Outcome, _ text: String) {
		_show()
		_logs.finish(outcome, text, id: id)
	}
	
	@MainActor
	private func _show() {
		_lock.lock()
		let lines = _waiting
		_waiting = []
		_isScheduled = false
		_lock.unlock()
		if !lines.isEmpty { _logs.add(lines, to: id) }
	}
}
