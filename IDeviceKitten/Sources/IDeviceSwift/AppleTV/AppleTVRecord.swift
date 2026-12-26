//
//  AppleTVRecord.swift
//  IDeviceKit
//

import Foundation

/// An Apple TV that has been paired. `pairing` holds this device's private key
/// for it, so keep these somewhere safe.
public struct AppleTVRecord: Codable, Identifiable, Equatable, Sendable {
	public var id: String { udid }
	public let udid: String
	public let name: String
	public let model: String
	/// Its name on the network, e.g. `Living-Room.local.`
	public let hostName: String?
	/// What it signs its network announcements with.
	public let identityKey: Data
	public let pairing: Data
	
	public init(udid: String, name: String, model: String, hostName: String?, identityKey: Data, pairing: Data) {
		self.udid = udid
		self.name = name
		self.model = model
		self.hostName = hostName
		self.identityKey = identityKey
		self.pairing = pairing
	}
}

/// A pairing service seen on the network.
public struct AppleTVService: Identifiable, Equatable, Sendable {
	/// The name of the device, or for ones already paired, a random identifier.
	public let id: String
	public let hostName: String?
	/// `sockaddr`s, including the port, IPv4 first.
	public let addresses: [Data]
	public let txt: [String: String]
	
	public init(id: String, hostName: String?, addresses: [Data], txt: [String: String]) {
		self.id = id
		self.hostName = hostName
		self.addresses = addresses
		self.txt = txt
	}
	
	public var displayName: String {
		if let name = txt["name"], !name.isEmpty { return name }
		guard UUID(uuidString: id) != nil, let hostName else { return id }
		return hostName
			.replacingOccurrences(of: ".local.", with: "")
			.replacingOccurrences(of: "-", with: " ")
	}
	
	/// Services don't say whose they are, other than by a tag only devices paired
	/// with them can check.
	public func belongs(to record: AppleTVRecord) -> Bool {
		let identifier = txt["identifier"] ?? id
		if let expected = AppleTVAuthTag.make(key: record.identityKey, identifier: identifier) {
			let tags = txt.filter { $0.key.hasPrefix("authTag") }.values
			if tags.contains(where: { Data(base64Encoded: $0) == expected }) { return true }
		}
		guard let hostName, let known = record.hostName else { return false }
		return hostName.caseInsensitiveCompare(known) == .orderedSame
	}
}

public struct AppleTVError: LocalizedError, CustomStringConvertible, Sendable {
	public let description: String
	public var errorDescription: String? { description }
	
	public init(_ description: String) {
		self.description = description
	}
}
