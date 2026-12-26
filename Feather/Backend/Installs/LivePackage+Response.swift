//
//  LivePackage+Response.swift
//  Feather
//

import Foundation
import NIOCore
import Vapor

extension LivePackage {
	private static let _chunkSize = 1 << 20
	
	/// Sends all of it, or just `range` if that's what was asked for.
	func response(
		to req: Request,
		range: Range<Int>,
		onCompleted: @escaping @Sendable (Result<Void, Error>) -> Void
	) -> Response {
		var headers: HTTPHeaders = ["Content-Type": "application/octet-stream", "Accept-Ranges": "bytes"]
		guard !range.isEmpty else {
			headers.replaceOrAdd(name: .contentRange, value: "bytes */\(size)")
			return Response(status: .rangeNotSatisfiable, headers: headers)
		}
		
		let isPart = req.headers.range?.ranges.count == 1
		if isPart {
			headers.replaceOrAdd(name: .contentRange, value: "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(size)")
		}
		
		let isHead = req.method == .HEAD
		let pool = req.application.threadPool
		let eventLoop = req.eventLoop
		let allocator = req.byteBufferAllocator
		
		return Response(status: isPart ? .partialContent : .ok, headers: headers, body: .init(stream: { writer in
			@Sendable func send(from offset: Int) {
				guard offset < range.upperBound else {
					writer.write(.end, promise: nil)
					onCompleted(.success(()))
					return
				}
				
				let count = min(Self._chunkSize, range.upperBound - offset)
				pool.runIfActive(eventLoop: eventLoop) { () throws -> ByteBuffer in
					var buffer = allocator.buffer(capacity: count)
					try buffer.writeWithUnsafeMutableBytes(minimumWritableBytes: count) { bytes in
						try self.read(into: UnsafeMutableRawBufferPointer(rebasing: bytes[0..<count]), at: offset)
						return count
					}
					return buffer
				}.flatMap { buffer in
					writer.write(.buffer(buffer))
				}.whenComplete { result in
					switch result {
					case .success:
						send(from: offset + count)
					case .failure(let error):
						writer.write(.error(error), promise: nil)
						onCompleted(.failure(error))
					}
				}
			}
			
			if isHead {
				// Only the headers were asked for.
				writer.write(.end, promise: nil)
			} else {
				send(from: range.lowerBound)
			}
		}, count: range.count, byteBufferAllocator: allocator))
	}
}
