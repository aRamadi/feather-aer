//
//  AppleTVStore.swift
//  Risha
//
//  The Apple TVs that have been paired. A pairing includes a private key, so they
//  aren't kept in the documents directory, which is visible in Files.
//

import Combine
import Foundation
import Security
import UIKit
import IDeviceSwift

@MainActor
final class AppleTVStore: ObservableObject {
	static let shared = AppleTVStore()
	
	@Published private(set) var records: [AppleTVRecord] = []
	
	static let item = PrivateItem(service: "Risha.AppleTV", account: "paired", oldService: OldNames.appleTV)
	private static let _hostNameKey = "Risha.appleTV.hostName"
	
	private init() {
		records = (try? Self._read()) ?? []
	}
	
	/// What an Apple TV lists this device as. Pairing again under the same name
	/// replaces the last one, so it can't be shared with someone else's device.
	var hostName: String {
		if let name = UserDefaults.standard.string(forKey: Self._hostNameKey) { return name }
		let name = "Risha on \(UIDevice.current.model) \(UUID().uuidString.prefix(4))"
		UserDefaults.standard.set(name, forKey: Self._hostNameKey)
		return name
	}
	
	func add(_ record: AppleTVRecord) throws {
		// Read again, so that a failed read earlier can't wipe the others.
		try _write(Self._read().filter { $0.id != record.id } + [record])
	}
	
	func forget(_ record: AppleTVRecord) throws {
		try _write(Self._read().filter { $0.id != record.id })
	}
	
	private static func _read() throws -> [AppleTVRecord] {
		do {
			guard let data = try item.read() else { return [] }
			return try JSONDecoder().decode([AppleTVRecord].self, from: data)
		} catch let failure as PrivateItem.Failure {
			throw _error(failure.status)
		}
	}
	
	private func _write(_ new: [AppleTVRecord]) throws {
		do {
			try Self.item.write(JSONEncoder().encode(new))
		} catch let failure as PrivateItem.Failure {
			throw Self._error(failure.status)
		}
		records = new
	}
	
	private static func _error(_ status: OSStatus) -> AppleTVError {
		let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
		return AppleTVError("Couldn't access the paired Apple TVs: \(message) (\(status))")
	}
}
