//
//  AppleTVBrowser.swift
//  IDeviceKit
//

import Combine
import Foundation

/// Finds Apple TVs on the network. Use it from the main thread.
///
/// `NetService` is deprecated, but unlike Network.framework it gives us addresses,
/// which idevice needs, without having to open a connection to every device.
public final class AppleTVBrowser: NSObject, ObservableObject {
	/// Ones showing Settings > Remotes and Devices > Remote App and Devices.
	@Published public private(set) var pairable: [AppleTVService] = []
	/// Every device that takes connections from ones it's paired with. This
	/// includes iPhones, and other people's devices.
	@Published public private(set) var connectable: [AppleTVService] = []
	/// iOS refused to let us look, which is nearly always the Local Network setting.
	@Published public private(set) var isDenied = false
	
	private static let _pairableType = "_remotepairing-manual-pairing._tcp."
	private static let _connectableType = "_remotepairing._tcp."
	
	private var _browsers: [NetServiceBrowser] = []
	private var _services: [NetService] = []
	
	public func start() {
		guard _browsers.isEmpty else { return }
		isDenied = false
		
		for type in [Self._pairableType, Self._connectableType] {
			let browser = NetServiceBrowser()
			browser.delegate = self
			browser.searchForServices(ofType: type, inDomain: "local.")
			_browsers.append(browser)
		}
	}
	
	public func stop() {
		_browsers.forEach { $0.delegate = nil; $0.stop() }
		_services.forEach { $0.delegate = nil; $0.stop() }
		_browsers = []
		_services = []
		pairable = []
		connectable = []
	}
	
	/// Looks for a paired Apple TV until it's found, or `timeout` seconds pass.
	@MainActor
	public static func find(_ record: AppleTVRecord, timeout: TimeInterval = 15) async throws -> AppleTVService {
		let browser = AppleTVBrowser()
		browser.start()
		defer { browser.stop() }
		
		let deadline = Date().addingTimeInterval(timeout)
		while Date() < deadline {
			if let service = browser.connectable.first(where: { $0.belongs(to: record) }) {
				return service
			}
			if browser.isDenied {
				throw AppleTVError("Feather isn't allowed to use the local network. Turn it on in Settings > Privacy & Security > Local Network, then try again.")
			}
			try await Task.sleep(nanoseconds: 200_000_000)
		}
		throw AppleTVError("\(record.name) wasn't found. Check that it's awake and on the same Wi-Fi, and that any VPN on this device is off.")
	}
	
	private func _update() {
		func found(_ type: String) -> [AppleTVService] {
			// One device can be seen several times, through different interfaces.
			var seen: Set<String> = []
			return _services
				.filter { $0.type == type }
				.compactMap(Self._makeService)
				.filter { seen.insert($0.id).inserted }
				.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
		}
		pairable = found(Self._pairableType)
		connectable = found(Self._connectableType)
	}
	
	private static func _makeService(_ service: NetService) -> AppleTVService? {
		let addresses = (service.addresses ?? []).filter { _family(of: $0) != nil }
		guard !addresses.isEmpty else { return nil }
		
		return AppleTVService(
			id: service.name,
			hostName: service.hostName,
			addresses: addresses.filter { _family(of: $0) == AF_INET }
				+ addresses.filter { _family(of: $0) == AF_INET6 },
			txt: _parse(service.txtRecordData() ?? Data())
		)
	}
	
	private static func _family(of address: Data) -> Int32? {
		// sa_len, then sa_family.
		guard address.count >= MemoryLayout<sockaddr_in>.size else { return nil }
		let family = Int32(address[address.startIndex + 1])
		return family == AF_INET || family == AF_INET6 ? family : nil
	}
	
	/// Foundation's own parser crashes on entries without a value.
	static func _parse(_ data: Data) -> [String: String] {
		var result: [String: String] = [:]
		var rest = data[...]
		while let length = rest.popFirst(), length > 0, rest.count >= Int(length) {
			let entry = rest.prefix(Int(length))
			rest = rest.dropFirst(Int(length))
			let parts = entry.split(separator: UInt8(ascii: "="), maxSplits: 1, omittingEmptySubsequences: false)
			guard parts.count == 2 else { continue }
			result[String(decoding: parts[0], as: UTF8.self)] = String(decoding: parts[1], as: UTF8.self)
		}
		return result
	}
}

extension AppleTVBrowser: NetServiceBrowserDelegate, NetServiceDelegate {
	public func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
		service.delegate = self
		_services.append(service)
		service.resolve(withTimeout: 10)
	}
	
	public func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
		_services.removeAll { $0 == service }
		_update()
	}
	
	public func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
		isDenied = true
	}
	
	public func netServiceDidResolveAddress(_ sender: NetService) {
		_update()
	}
}
