//
//  InstallLog.swift
//  Feather
//

import Foundation

/// What happened during one install.
struct InstallLog: Codable, Identifiable, Equatable {
	struct Line: Codable, Equatable {
		var date: Date
		var text: String
	}
	
	enum Outcome: String, Codable {
		case installed, failed, stopped
	}
	
	static let lineLimit = 500
	
	var id = UUID()
	var date: Date
	var name: String
	var identifier: String
	var version: String?
	var isAppleTV: Bool
	/// What not to put in the log, as it may be shared, and what to say instead.
	var privateName: String?
	var lines: [Line] = []
	/// `nil` while it's going, or if Feather closed before the end.
	var outcome: Outcome?
	
	mutating func add(_ text: String, at date: Date = Date()) {
		var text = text
		if let privateName, !privateName.isEmpty {
			text = text.replacingOccurrences(of: privateName, with: "the Apple TV")
		}
		lines.append(Line(date: date, text: text))
		// Keeps the start, which says what's being installed.
		if lines.count > Self.lineLimit { lines.remove(at: Self.lineLimit / 4) }
	}
	
	/// The log as text, with how long after the start each step was.
	var text: String {
		let header = [
			"\(name) \(version ?? "") (\(identifier))",
			"To: \(isAppleTV ? "Apple TV" : "this device")",
			"Started: \(date.formatted(.iso8601))",
			"Result: \(outcome?.rawValue ?? "none")"
		]
		return (header + [""] + lines.map { "\(time(of: $0))  \($0.text)" }).joined(separator: "\n")
	}
	
	func time(of line: Line) -> String {
		let seconds = max(0, Int(line.date.timeIntervalSince(date)))
		return String(format: "%d:%02d", seconds / 60, seconds % 60)
	}
	
	/// Newest first, without the oldest ones.
	static func adding(_ log: InstallLog, to all: [InstallLog]) -> [InstallLog] {
		Array(([log] + all).prefix(20))
	}
}

/// Notices when an install stops making progress.
struct StallWatch {
	enum Event: Equatable {
		case none
		/// iOS paused Feather for this many seconds, so nothing could happen.
		case paused(Int)
		case stalled
		case resumed
	}
	
	let limit: TimeInterval
	/// Checks further apart than this mean Feather wasn't running.
	let longestGap: TimeInterval
	private(set) var isStalled = false
	
	private var _progress: String?
	private var _idle: TimeInterval = 0
	private var _lastCheck: Date?
	
	init(limit: TimeInterval = 120, longestGap: TimeInterval = 30) {
		self.limit = limit
		self.longestGap = longestGap
	}
	
	/// - Parameter progress: Anything that changes when the install gets further, or `nil`
	///   while it's waiting for the user.
	mutating func check(_ progress: String?, at now: Date = Date()) -> Event {
		let gap = _lastCheck.map { now.timeIntervalSince($0) } ?? 0
		_lastCheck = now
		
		if progress == nil || progress != _progress {
			let wasStalled = isStalled
			_progress = progress
			_idle = 0
			isStalled = false
			return wasStalled ? .resumed : .none
		}
		if gap > longestGap { return .paused(Int(gap)) }
		
		_idle += max(0, gap)
		if !isStalled, _idle >= limit {
			isStalled = true
			return .stalled
		}
		return .none
	}
}

/// The logs of the last installs. Written as they go, so they're there after a crash.
@MainActor
final class InstallLogs: ObservableObject {
	static let shared = InstallLogs()
	
	@Published private(set) var all: [InstallLog] = []
	
	private let _file: URL
	private let _queue = DispatchQueue(label: "Feather.installLogs", qos: .utility)
	
	init(file: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("InstallLogs.json")) {
		_file = file
		if let data = try? Data(contentsOf: file) {
			all = (try? JSONDecoder().decode([InstallLog].self, from: data)) ?? []
		}
	}
	
	func start(_ log: InstallLog) {
		all = InstallLog.adding(log, to: all)
		_store()
	}
	
	func add(_ text: String, to id: UUID?) {
		_change(id) { $0.add(text) }
	}
	
	/// Only the first outcome counts.
	func finish(_ outcome: InstallLog.Outcome, _ text: String, id: UUID?) {
		_change(id) {
			guard $0.outcome == nil else { return }
			$0.add(text)
			$0.outcome = outcome
		}
	}
	
	func delete(_ log: InstallLog) {
		all.removeAll { $0.id == log.id }
		_store()
	}
	
	/// Waits until everything is written.
	func flush() {
		_queue.sync {}
	}
	
	private func _change(_ id: UUID?, _ change: (inout InstallLog) -> Void) {
		guard let index = all.firstIndex(where: { $0.id == id }) else { return }
		change(&all[index])
		_store()
	}
	
	private func _store() {
		_queue.async { [all, _file] in
			try? FileManager.default.createDirectory(at: _file.deletingLastPathComponent(), withIntermediateDirectories: true)
			try? JSONEncoder().encode(all).write(to: _file, options: .atomic)
		}
	}
}
