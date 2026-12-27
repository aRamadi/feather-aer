//
//  SwiftAR.swift
//  SwiftAR
//
//  Created by nekohaxx on 8/18/24.
//

import Foundation

/// Reads the kind of archive a .deb is. A damaged one throws an error.
struct AR {
	private static let _magic = Data("!<arch>\n".utf8)
	private static let _headerSize = 60
	
	private let _data: Data
	
	init(with url: URL) throws {
		_data = try Data(contentsOf: url)
	}
	
	func extract() throws -> [ARFileModel] {
		guard _data.starts(with: Self._magic) else {
			throw ARError.badArchive("Invalid magic")
		}
		
		var offset = Self._magic.count
		var files: [ARFileModel] = []
		while offset < _data.count {
			let content = offset + Self._headerSize
			guard content <= _data.count else {
				throw ARError.badArchive("Incomplete header")
			}
			guard let size = Int(_text(at: offset + 48, count: 10)), size >= 0, size <= _data.count - content else {
				throw ARError.badArchive("Invalid size")
			}
			var name = _text(at: offset, count: 16)
			// Some tools end names with one.
			if name.hasSuffix("/") { name.removeLast() }
			guard !name.isEmpty, !name.contains("/") else {
				throw ARError.badArchive("Invalid name")
			}
			
			files.append(ARFileModel(name: name, content: _data.subdata(in: content..<content + size)))
			// The next one starts at an even place.
			offset = content + size + size % 2
		}
		return files
	}
	
	private func _text(at offset: Int, count: Int) -> String {
		String(decoding: _data[offset..<offset + count].prefix { $0 != UInt8(ascii: " ") }, as: UTF8.self)
	}
}

enum ARError: LocalizedError {
	case badArchive(String)
	
	var errorDescription: String? {
		switch self {
		case .badArchive(let reason): .localized("This .deb is damaged:") + " \(reason)"
		}
	}
}
