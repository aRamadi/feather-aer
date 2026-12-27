//
//  UpdateManager.swift
//  Feather
//
//  Created by Dominic on 24.05.2026.
//

import AltSourceKit
import CoreData
import Foundation
import NimbleJSON

struct AppUpdate: Identifiable, Equatable {
	let id: String
	let localUUID: String
	let localVersion: String?
	let remoteVersion: String
	let appName: String
	let bundleIdentifier: String
	let downloadURL: URL
	let sourceURL: URL
	let sourceProvenance: SourceAppProvenance
}

@MainActor
final class UpdateManager: ObservableObject {
	static let shared = UpdateManager()
	
	typealias RepositoryDataHandler = Result<ASRepository, Error>
	
	@Published private(set) var updates: [String: AppUpdate] = [:]
	@Published private(set) var isChecking = false
	@Published private(set) var lastCheckedDate: Date?
	/// Sources that didn't load.
	@Published private(set) var failedSources: [String] = []
	
	private let _dataService = NBFetchService()
	
	nonisolated private static let _ignoredKey = "Feather.updates.ignored"
	/// Apps whose updates aren't shown, and what they're called.
	@Published private(set) var ignored: [String: String]
	
	private init() {
		ignored = UserDefaults.standard.dictionary(forKey: Self._ignoredKey) as? [String: String] ?? [:]
	}
	
	func ignore(_ update: AppUpdate) {
		ignored[Self._appKey(update)] = update.appName
		UserDefaults.standard.set(ignored, forKey: Self._ignoredKey)
	}
	
	func stopIgnoring(_ key: String) {
		ignored[key] = nil
		UserDefaults.standard.set(ignored, forKey: Self._ignoredKey)
	}
	
	nonisolated private static func _appKey(_ update: AppUpdate) -> String {
		"\(_normalizedSourceURL(update.sourceURL))|\(update.bundleIdentifier)"
	}
	
	func update(for app: AppInfoPresentable) -> AppUpdate? {
		guard let uuid = app.uuid else { return nil }
		return updates[uuid]
	}
	
	/// The updates to show: each app once, and not if its newer version is in the library already.
	func available(metadata: [AppSourceMetadata]) -> [AppUpdate] {
		let owned = metadata.compactMap { item -> String? in
			guard
				let url = item.sourceRepositoryURL,
				let identifier = item.sourceAppIdentifier,
				let version = item.sourceAppVersion
			else {
				return nil
			}
			return Self._key(url, identifier, version)
		}
		return Self.unique(updates.values.filter { ignored[Self._appKey($0)] == nil }, owned: Set(owned))
	}
	
	nonisolated static func unique(_ updates: [AppUpdate], owned: Set<String>) -> [AppUpdate] {
		let groups = Dictionary(grouping: updates) { _key($0.sourceURL, $0.bundleIdentifier, $0.remoteVersion) }
		return groups
			.filter { !owned.contains($0.key) }
			.compactMap { _, copies in
				// Of several old ones, the newest.
				copies.max {
					let order = ($0.localVersion ?? "").compare($1.localVersion ?? "", options: .numeric)
					return order == .orderedSame ? $0.localUUID < $1.localUUID : order == .orderedAscending
				}
			}
			.sorted {
				let order = $0.appName.localizedStandardCompare($1.appName)
				return order == .orderedSame ? $0.localUUID < $1.localUUID : order == .orderedAscending
			}
	}
	
	nonisolated private static func _key(_ url: URL, _ identifier: String, _ version: String) -> String {
		"\(_normalizedSourceURL(url))|\(identifier)|\(version)"
	}
	
	func checkForUpdates(
		sources: [AltSource],
		localApps: [AppInfoPresentable]
	) async {
		guard !isChecking else { return }
		
		isChecking = true
		defer {
			isChecking = false
			lastCheckedDate = Date()
		}
		
		let repositories = await _fetchRepositories(from: sources)
		updates = _findUpdates(repositories: repositories, localApps: localApps)
	}
	
	private func _fetchRepositories(from sources: [AltSource]) async -> [(AltSource, ASRepository)] {
		var repositories: [(AltSource, ASRepository)] = []
		var failed: [String] = []
		
		// A few at a time, as going through them one by one takes long.
		for start in stride(from: 0, to: sources.count, by: 4) {
			let batch = sources[start..<min(start + 4, sources.count)]
				.compactMap { source in source.sourceURL.map { (source, $0) } }
			let requests = batch.map { source, url in
				(source, url, Task { await self._fetchRepository(from: url) })
			}
			for (source, url, request) in requests {
				if let repository = await request.value {
					repositories.append((source, repository))
				} else {
					failed.append(source.name ?? url.absoluteString)
				}
			}
		}
		
		failedSources = failed
		return repositories
	}
	
	private func _fetchRepository(from url: URL) async -> ASRepository? {
		await withCheckedContinuation { continuation in
			_dataService.fetch(from: url) { (result: RepositoryDataHandler) in
				switch result {
				case .success(let repository):
					continuation.resume(returning: repository)
				case .failure:
					continuation.resume(returning: nil)
				}
			}
		}
	}
	
	private func _findUpdates(
		repositories: [(AltSource, ASRepository)],
		localApps: [AppInfoPresentable]
	) -> [String: AppUpdate] {
		var foundUpdates: [String: AppUpdate] = [:]
		let metadataByUUID = Storage.shared.getSourceMetadata().reduce(into: [String: AppSourceMetadata]()) {
			$0[$1.appUUID] = $1
		}
		let metadataCandidates = localApps.compactMap { app -> SourceMetadataCandidate? in
			guard
				let uuid = app.uuid,
				let metadata = metadataByUUID[uuid]
			else {
				return nil
			}
			return SourceMetadataCandidate(appUUID: uuid, app: app, metadata: metadata)
		}
		
		for localApp in localApps {
			guard let localUUID = localApp.uuid else {
				continue
			}
			
			let sourceAppIdentifier: String
			let sourceAppVersion: String?
			let storedSourceURL: URL
			if let directMetadata = metadataByUUID[localUUID] {
				guard
					let metadataSourceAppIdentifier = directMetadata.sourceAppIdentifier,
					let metadataSourceURL = directMetadata.sourceRepositoryURL
				else {
					continue
				}
				
				sourceAppIdentifier = metadataSourceAppIdentifier
				sourceAppVersion = directMetadata.sourceAppVersion
				storedSourceURL = metadataSourceURL
			} else if let fallback = _fallbackMetadataCandidate(
				for: localApp,
				localUUID: localUUID,
				candidates: metadataCandidates
			) {
				guard
					let metadataSourceAppIdentifier = fallback.metadata.sourceAppIdentifier,
					let metadataSourceURL = fallback.metadata.sourceRepositoryURL
				else {
					continue
				}
				
				sourceAppIdentifier = metadataSourceAppIdentifier
				sourceAppVersion = fallback.metadata.sourceAppVersion
				storedSourceURL = metadataSourceURL
				Storage.shared.copySourceMetadata(
					from: fallback.appUUID,
					to: localUUID,
					kind: localApp.isSigned ? .signed : .imported
				)
			} else if
				let localSourceURL = localApp.source,
				let localIdentifier = localApp.identifier
			{
				sourceAppIdentifier = localIdentifier
				sourceAppVersion = localApp.version
				storedSourceURL = localSourceURL
			} else {
				continue
			}
			
			for (source, repository) in repositories {
				guard let sourceURL = source.sourceURL else {
					continue
				}
				
				guard _matchesStoredRepository(storedSourceURL: storedSourceURL, sourceURL: sourceURL) else {
					continue
				}
				
				guard let remoteApp = repository.apps.first(where: { $0.id == sourceAppIdentifier }) else {
					continue
				}
				
				guard let remoteVersion = remoteApp.currentVersion, !remoteVersion.isEmpty else {
					continue
				}
				
				guard remoteVersion != sourceAppVersion else {
					continue
				}
				
				guard let downloadURL = remoteApp.currentDownloadUrl else {
					continue
				}
				
				guard let provenance = SourceAppProvenance(
					sourceURL: sourceURL,
					repository: repository,
					app: remoteApp
				) else {
					continue
				}
				
				foundUpdates[localUUID] = AppUpdate(
					id: localUUID,
					localUUID: localUUID,
					localVersion: sourceAppVersion ?? localApp.version,
					remoteVersion: remoteVersion,
					appName: remoteApp.currentName,
					bundleIdentifier: sourceAppIdentifier,
					downloadURL: downloadURL,
					sourceURL: sourceURL,
					sourceProvenance: provenance
				)
				break
			}
		}
		
		return foundUpdates
	}
	
	private func _matchesStoredRepository(
		storedSourceURL: URL,
		sourceURL: URL
	) -> Bool {
		Self._normalizedSourceURL(storedSourceURL) == Self._normalizedSourceURL(sourceURL)
	}
	
	nonisolated private static func _normalizedSourceURL(_ url: URL) -> String {
		var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
		let scheme = components?.scheme?.lowercased()
		let host = components?.host?.lowercased()
		components?.scheme = scheme
		components?.host = host
		components?.fragment = nil
		
		let normalized = components?.url ?? url
		let absoluteString = normalized.absoluteString
		return absoluteString.hasSuffix("/") ? String(absoluteString.dropLast()) : absoluteString
	}
	
	private func _fallbackMetadataCandidate(
		for localApp: AppInfoPresentable,
		localUUID: String,
		candidates: [SourceMetadataCandidate]
	) -> SourceMetadataCandidate? {
		guard
			localApp.isSigned,
			let localIdentifier = localApp.identifier,
			let localVersion = localApp.version
		else {
			return nil
		}
		
		return candidates.first {
			$0.appUUID != localUUID &&
			!$0.app.isSigned &&
			$0.app.identifier == localIdentifier &&
			$0.app.version == localVersion
		}
	}
}

private struct SourceMetadataCandidate {
	let appUUID: String
	let app: AppInfoPresentable
	let metadata: AppSourceMetadata
}
