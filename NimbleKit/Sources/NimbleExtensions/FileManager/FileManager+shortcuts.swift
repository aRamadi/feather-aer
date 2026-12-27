//
//  FileManager+bundle.swift
//  Feather
//
//  Created by samara on 16.04.2025.
//

import Foundation.NSFileManager

extension FileManager {
	public func getPath(in directory: URL, for pathExtension: String) -> URL? {
		guard let contents = try? contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
			return nil
		}
		
		return contents.first(where: { $0.pathExtension == pathExtension })
	}
	
	public func removeFileIfNeeded(at url: URL) throws {
		if self.fileExists(atPath: url.path) {
			try self.removeItem(at: url)
		}
	}
	
	public func moveFileIfNeeded(from sourceURL: URL, to destinationURL: URL) throws {
		if !self.fileExists(atPath: destinationURL.path) {
			try self.moveItem(at: sourceURL, to: destinationURL)
		}
	}
	
	public func createDirectoryIfNeeded(at url: URL) throws {
		if !self.fileExists(atPath: url.path) {
			try self.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
		}
	}
	
	public func decodeAndWrite(base64: String, pathComponent: String) -> URL? {
		let raw = base64.replacingOccurrences(of: " ", with: "+")
		guard let data = Data(base64Encoded: raw) else { return nil }
		let dir = self.temporaryDirectory.appendingPathComponent(UUID().uuidString + pathComponent)
		try? data.write(to: dir)
		return dir
	}
}
