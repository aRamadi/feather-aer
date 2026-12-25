//
//  Server.swift
//  feather
//
//  Created by samara on 22.08.2024.
//  Copyright © 2024 Lakr Aream. All Rights Reserved.
//  ORIGINALLY LICENSED UNDER GPL-3.0, MODIFIED FOR USE FOR FEATHER
//

import Foundation
import Vapor
import NIOSSL
import NIOTLS
import SwiftUI
import IDeviceSwift

// MARK: - Class
class ServerInstaller: Identifiable, ObservableObject {
	let id = UUID()
	let port = Int.random(in: 4000...8000)
	private var _needsShutdown = false
	
	var packageUrl: URL?
	/// Set when installing over ourselves.
	var selfUpdate: SelfUpdateHandOff?
	var app: AppInfoPresentable
	@ObservedObject var viewModel: InstallerStatusViewModel
	private var _server: Application?
	private var _setupError: Error?

	init(app: AppInfoPresentable, viewModel: InstallerStatusViewModel) throws {
		self.app = app
		self.viewModel = viewModel
		try _setup()
		try _configureRoutes()
		try _server?.server.start()
		_needsShutdown = true
	}
	
	deinit {
		_shutdownServer()
	}
	
	private func _setup() throws {
		do {
			self._server = try setupApp(port: port)
		} catch {
			// Reported by `checkReady()`, once an install is attempted.
			self._setupError = error
		}
	}
		
	private func _configureRoutes() throws {
		_server?.get("*") { [weak self] req in
			guard let self else { return Response(status: .badGateway) }
			switch req.url.path {
			case plistEndpoint.path:
				self._updateStatus(.sendingManifest)
				return Response(status: .ok, version: req.version, headers: [
					"Content-Type": "text/xml",
				], body: .init(data: installManifestData))
			case displayImageSmallEndpoint.path:
				return Response(status: .ok, version: req.version, headers: [
					"Content-Type": "image/png",
				], body: .init(data: displayImageSmallData))
			case displayImageLargeEndpoint.path:
				return Response(status: .ok, version: req.version, headers: [
					"Content-Type": "image/png",
				], body: .init(data: displayImageLargeData))
			case payloadEndpoint.path:
				guard let packageUrl = packageUrl else {
					return Response(status: .notFound)
				}
				
				self._updateStatus(.sendingPayload)
				
				// Asking for just the size doesn't count as downloading it.
				let selfUpdate = req.method == .GET ? self.selfUpdate : nil
				let range = Self._requestedRange(req, of: packageUrl)
				selfUpdate?.began(range)
				
				return req.fileio.streamFile(
					at: packageUrl.path
				) { result in
					if case .success = result {
						selfUpdate?.ended(range, delivered: true)
					} else {
						selfUpdate?.ended(range, delivered: false)
					}
					
					switch result {
					case .success:
						self._updateStatus(.installing)
					case .failure(let error):
						self._updateStatus(.broken(error))
					}

				}
			case "/install":
				var headers = HTTPHeaders()
				headers.add(name: .contentType, value: "text/html")
				return Response(status: .ok, headers: headers, body: .init(string: self.html))
			default:
				return Response(status: .notFound)
			}
		}
	}
	
	nonisolated private static func _requestedRange(_ req: Request, of file: URL) -> Range<Int> {
		let size = packageSize(file)
		
		guard
			let header = req.headers.range,
			header.unit == .bytes,
			header.ranges.count == 1,
			let range = header.ranges.first
		else {
			return 0..<size
		}
		
		switch range {
		case .start(let start):
			return min(max(start, 0), size)..<size
		case .tail(let length):
			return max(size - max(length, 0), 0)..<size
		case .within(let start, let end):
			let lower = min(max(start, 0), size)
			return lower..<max(lower, min(end + 1, size))
		}
	}
	
	nonisolated static func packageSize(_ file: URL) -> Int {
		let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
		return (attributes?[.size] as? NSNumber)?.intValue ?? 0
	}
	
	/// Throws if iOS would be unable to install from this server. Without this
	/// the install would wait forever, as iOS doesn't tell us it failed.
	func checkReady() throws {
		if let _setupError {
			throw _setupError
		}
		
		guard getServerMethod() == 0, Self.activeCustomCertificate() == nil else {
			return
		}
		
		guard try Self.isLocalCertificateTrusted() else {
			throw ServerInstallerError(description: .localized("The local certificate isn't trusted yet. Go to Settings > Installation in Feather and follow the steps under Install Local Certificate."))
		}
	}
	
	private func _shutdownServer() {
		guard _needsShutdown else { return }
		
		_needsShutdown = false
		_server?.server.shutdown()
		_server?.shutdown()
	}
	
	private func _updateStatus(_ newStatus: InstallerStatusViewModel.InstallerStatus) {
		DispatchQueue.main.async {
			self.viewModel.status = newStatus
		}
	}
		
	func getServerMethod() -> Int {
		UserDefaults.standard.integer(forKey: "Feather.serverMethod")
	}
	
	func getIPFix() -> Bool {
		UserDefaults.standard.bool(forKey: "Feather.ipFix")
	}
}
