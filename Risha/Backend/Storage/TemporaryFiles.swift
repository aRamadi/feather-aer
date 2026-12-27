//
//  TemporaryFiles.swift
//  Feather
//

import Foundation

/// A file or folder that's only needed while something is being done.
struct TemporaryFile: Identifiable, Equatable {
	enum Kind {
		case importing, signing, installing, tweak, shared, picked, backup, deleted, download, update, entitlements, other
	}
	
	let url: URL
	let kind: Kind
	/// The app or file it's from, if that can be told.
	let detail: String?
	let size: Int64
	let date: Date?
	
	var id: String { url.lastPathComponent }
	
	/// Anything newer could still be in use.
	func isRecent(at now: Date = Date()) -> Bool {
		guard let date else { return true }
		return now.timeIntervalSince(date) <= StorageUsage.age
	}
	
	/// The largest first.
	static func all(in folder: URL = FileManager.default.temporaryDirectory) -> [TemporaryFile] {
		let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
		return files.map { url in
			let dates = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
			return TemporaryFile(
				url: url,
				kind: kind(of: url.lastPathComponent),
				detail: _detail(of: url),
				size: StorageUsage.size(of: url),
				date: [dates?.creationDate, dates?.contentModificationDate].compactMap { $0 }.max()
			)
		}
		.sorted { ($0.size, $1.id) > ($1.size, $0.id) }
	}
	
	/// - Returns: The names of those that couldn't be deleted.
	static func delete(_ files: [TemporaryFile]) -> [String] {
		files.filter {
			try? FileManager.default.removeItem(at: $0.url)
			// It could have been gone already.
			return FileManager.default.fileExists(atPath: $0.url.path)
		}
		.map(\.id)
	}
	
	static func kind(of name: String) -> Kind {
		let kinds: [(String, Kind)] = [
			("FeatherImport_", .importing), ("FeatherSigning_", .signing), ("FeatherInstall_", .installing),
			("FeatherTweak_", .tweak), ("FeatherShared_", .shared), ("Backup-", .backup), ("Deleted-", .deleted),
			("CFNetworkDownload_", .download), ("FeatherDownloads", .download), ("FeatherUpdate-", .update),
			("FeatherEntitlements-", .entitlements),
		]
		if let kind = kinds.first(where: { name.hasPrefix($0.0) })?.1 { return kind }
		if name.hasSuffix(SharedFile.inboxSuffix) { return .picked }
		if name.hasSuffix("." + Backup.fileExtension) { return .backup }
		if name.lowercased().hasSuffix(".ipa") { return .download }
		return .other
	}
	
	/// The name of an app or package that's in it.
	private static func _detail(of url: URL) -> String? {
		let files = FileManager.default
		// It can also be in a folder of its own in there.
		let inside = ((try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [])
			.sorted { $0.lastPathComponent < $1.lastPathComponent }
		for folder in [url] + inside where folder.pathExtension != "app" {
			let names = ((try? files.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
			let known = names.first {
				["app", "ipa", "tipa", "dylib", "deb", Backup.fileExtension].contains(($0 as NSString).pathExtension.lowercased())
					&& !$0.hasPrefix("Archive.")
			}
			if let known { return known }
		}
		return nil
	}
}
