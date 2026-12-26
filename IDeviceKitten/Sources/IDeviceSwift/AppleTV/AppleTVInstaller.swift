//
//  AppleTVInstaller.swift
//  IDeviceKit
//

import Foundation
import IDevice

/// Sends an app to a paired Apple TV and installs it.
public final class AppleTVInstaller: @unchecked Sendable {
	public enum Progress: Sendable {
		case sending(Double)
		case installing(Double)
		/// Something worth putting in a log.
		case step(String)
	}
	
	private static let _directory = "PublicStaging"
	private static let _chunk = 1024 * 1024
	
	private let _onProgress: @Sendable (Progress) -> Void
	private let _lock = NSLock()
	private var _isCancelled = false
	
	public init(onProgress: @escaping @Sendable (Progress) -> Void) {
		self._onProgress = onProgress
	}
	
	/// Cancelling the task stops it sending. Once the Apple TV has started
	/// installing, it finishes by itself.
	public func install(
		_ package: URL,
		on record: AppleTVRecord,
		hostName: String
	) async throws {
		_onProgress(.step("Looking for the Apple TV on the network"))
		let service = try await AppleTVBrowser.find(record)
		_onProgress(.step("Found it, connecting"))
		
		try await withTaskCancellationHandler {
			try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
				Thread.detachNewThread {
					continuation.resume(with: Result {
						try self._install(package, on: record, service: service, hostName: hostName)
					})
				}
			}
		} onCancel: {
			_lock.lock()
			_isCancelled = true
			_lock.unlock()
		}
	}
	
	private func _checkCancelled() throws {
		_lock.lock()
		defer { _lock.unlock() }
		if _isCancelled { throw CancellationError() }
	}
	
	private func _install(
		_ package: URL,
		on record: AppleTVRecord,
		service: AppleTVService,
		hostName: String
	) throws {
		let tunnel = try AppleTVTunnel(to: service, record: record, hostName: hostName)
		_onProgress(.step("Connected"))
		try _checkCancelled()
		
		var files: OpaquePointer?
		try AppleTVTunnel.check(afc_client_connect_rsd(tunnel.adapter, tunnel.handshake, &files))
		defer { afc_client_free(files) }
		
		try AppleTVTunnel.check(afc_make_directory(files, Self._directory))
		let path = "/\(Self._directory)/\(UUID().uuidString).ipa"
		defer { try? AppleTVTunnel.check(afc_remove_path(files, path)) }
		
		try _send(package, to: path, using: files)
		_onProgress(.step("The Apple TV has the whole app"))
		try _checkCancelled()
		
		_onProgress(.installing(0))
		var installer: OpaquePointer?
		try AppleTVTunnel.check(installation_proxy_connect_rsd(tunnel.adapter, tunnel.handshake, &installer))
		_onProgress(.step("Asked the Apple TV to install it"))
		defer { installation_proxy_client_free(installer) }
		
		try AppleTVTunnel.check(installation_proxy_install_with_callback(
			installer, path, nil,
			{ progress, context in
				guard let context else { return }
				Unmanaged<AppleTVInstaller>.fromOpaque(context).takeUnretainedValue()
					._onProgress(.installing(min(1, Double(progress) / 100)))
			},
			Unmanaged.passUnretained(self).toOpaque()
		))
	}
	
	private func _send(_ package: URL, to path: String, using files: OpaquePointer?) throws {
		let source = try FileHandle(forReadingFrom: package)
		defer { try? source.close() }
		let size = try source.seekToEnd()
		try source.seek(toOffset: 0)
		
		var file: OpaquePointer?
		try AppleTVTunnel.check(afc_file_open(files, path, AfcWrOnly, &file))
		
		do {
			var sent: UInt64 = 0
			_onProgress(.sending(0))
			while let chunk = try source.read(upToCount: Self._chunk), !chunk.isEmpty {
				try _checkCancelled()
				try chunk.withUnsafeBytes {
					try AppleTVTunnel.check(afc_file_write(file, $0.bindMemory(to: UInt8.self).baseAddress, $0.count))
				}
				sent += UInt64(chunk.count)
				_onProgress(.sending(Double(sent) / Double(max(size, 1))))
			}
		} catch {
			try? AppleTVTunnel.check(afc_file_close(file))
			throw error
		}
		try AppleTVTunnel.check(afc_file_close(file))
	}
}
