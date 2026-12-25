//
//  LocalCAProfileServer.swift
//  Feather
//
//  Serves the public root certificate over loopback HTTP, so that Safari can
//  offer to install it. iOS has no API for an app to do this itself.
//

import Foundation
import Network

final class LocalCAProfileServer {
	private let _der: Data
	private let _queue = DispatchQueue(label: "Feather.LocalCAProfileServer")
	private var _listener: NWListener?
	
	init(der: Data) {
		self._der = der
	}
	
	/// `completion` is called once, on the main queue.
	func start(completion: @escaping (Result<URL, Error>) -> Void) throws {
		let parameters = NWParameters.tcp
		parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
		let listener = try NWListener(using: parameters)
		var completion: ((Result<URL, Error>) -> Void)? = completion
		
		listener.stateUpdateHandler = { [weak listener] state in
			let result: Result<URL, Error>
			switch state {
			case .ready:
				guard let port = listener?.port?.rawValue else { return }
				result = .success(URL(string: "http://127.0.0.1:\(port)/FeatherLocalCA.cer")!)
			case .failed(let error):
				result = .failure(error)
			default:
				return
			}
			let callback = completion
			completion = nil
			DispatchQueue.main.async { callback?(result) }
		}
		
		listener.newConnectionHandler = { [_der, _queue] connection in
			connection.start(queue: _queue)
			connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { data, _, _, error in
				guard error == nil, let data else {
					connection.cancel()
					return
				}
				
				let isCertificate = data.starts(with: Data("GET /FeatherLocalCA.cer ".utf8))
				let body = isCertificate ? _der : Data()
				let head = [
					isCertificate ? "HTTP/1.1 200 OK" : "HTTP/1.1 404 Not Found",
					"Content-Type: application/x-x509-ca-cert",
					"Content-Length: \(body.count)",
					"Cache-Control: no-store",
					"Connection: close",
					"\r\n",
				].joined(separator: "\r\n")
				
				connection.send(
					content: Data(head.utf8) + body,
					contentContext: .finalMessage,
					isComplete: true,
					completion: .contentProcessed { _ in connection.cancel() }
				)
			}
		}
		
		_listener = listener
		listener.start(queue: _queue)
	}
	
	func stop() {
		_listener?.cancel()
		_listener = nil
	}
}
