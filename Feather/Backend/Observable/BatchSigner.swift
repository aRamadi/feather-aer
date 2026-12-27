//
//  BatchSigner.swift
//  Feather
//

import Foundation

/// Signs several apps, one after the other. One that fails doesn't stop the rest.
@MainActor
final class BatchSigner: ObservableObject {
	enum State: Equatable {
		case waiting
		case signing(Double)
		case signed
		case failed(String)
		
		var isFinished: Bool {
			switch self {
			case .waiting, .signing: false
			case .signed, .failed: true
			}
		}
	}
	
	struct Item: Identifiable {
		let id: String
		let name: String
		var state: State = .waiting
		/// Something to know about an app that was signed.
		var notice: String?
	}
	
	typealias Sign = (
		_ id: String,
		_ progress: @escaping (Double) -> Void,
		_ notice: @escaping (String) -> Void
	) async throws -> Void
	
	@Published private(set) var items: [Item]
	@Published private(set) var isSigning = false
	@Published private(set) var isStopping = false
	
	init(items: [Item]) {
		self.items = items
	}
	
	var isFinished: Bool { !isSigning && !items.isEmpty && items.allSatisfy { $0.state.isFinished } }
	var signed: [Item] { items.filter { $0.state == .signed } }
	/// What's left to do, including those that failed.
	var left: [Item] { items.filter { $0.state != .signed } }
	
	/// Finishes the current app, then stops.
	func stop() {
		if isSigning { isStopping = true }
	}
	
	func run(_ sign: Sign) async {
		guard !isSigning else { return }
		isSigning = true
		isStopping = false
		defer {
			isSigning = false
			isStopping = false
		}
		
		for item in left { _set(item.id) { $0.state = .waiting; $0.notice = nil } }
		for item in left {
			guard !isStopping else { return }
			_set(item.id) { $0.state = .signing(0) }
			do {
				try await sign(item.id) { [weak self] value in
					self?._set(item.id) {
						// It could arrive after it's done.
						if case .signing(let now) = $0.state { $0.state = .signing(max(now, value)) }
					}
				} _: { [weak self] message in
					self?._set(item.id) { $0.notice = message }
				}
				_set(item.id) { $0.state = .signed }
			} catch {
				_set(item.id) { $0.state = .failed(error.localizedDescription) }
			}
		}
	}
	
	private func _set(_ id: String, _ change: (inout Item) -> Void) {
		guard let index = items.firstIndex(where: { $0.id == id }) else { return }
		change(&items[index])
	}
	
	/// Those that would replace each other when installed.
	nonisolated static func clashes(_ identifiers: [String: String]) -> Set<String> {
		let groups = Dictionary(grouping: identifiers.keys) { identifiers[$0] ?? "" }
		return Set(groups.values.filter { $0.count > 1 }.flatMap { $0 })
	}
}
