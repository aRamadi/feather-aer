//
//  StorageUsageView.swift
//  Feather
//

import SwiftUI
import CoreData
import NimbleViews

// MARK: - Model
@MainActor
final class StorageMeter: ObservableObject {
	@Published private(set) var usage: StorageUsage?
	/// What's free on this device.
	@Published private(set) var free: Int64?
	@Published private(set) var isBusy = false
	
	/// Whether something is using the files that would be deleted.
	var isInUse: Bool {
		!DownloadManager.shared.downloads.isEmpty
			|| InstallManager.shared.installs.contains { $0.isActive }
			|| SelfUpdater.shared.state != .idle
	}
	
	func measure() async {
		let known = _known()
		let folders = StorageUsage.Folders.feather
		usage = await Task.detached(priority: .userInitiated) { StorageUsage.measure(folders, known: known) }.value
		free = try? URL.documentsDirectory
			.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
			.volumeAvailableCapacityForImportantUsage
	}
	
	func freeUp() async {
		guard !isBusy, !isInUse else { return }
		isBusy = true
		let known = _known()
		let folders = StorageUsage.Folders.feather
		ResetView.clearNetworkCache()
		await Task.detached(priority: .userInitiated) {
			for item in StorageUsage.disposable(in: folders, known: known) {
				try? FileManager.default.removeItem(at: item)
			}
			// The caches are emptied in the background.
			try? await Task.sleep(nanoseconds: 700_000_000)
		}.value
		await measure()
		isBusy = false
	}
	
	private func _known() -> Set<String>? {
		guard
			Storage.shared.problem == nil,
			let signed = try? Storage.shared.context.fetch(NSFetchRequest<Signed>(entityName: "Signed")),
			let imported = try? Storage.shared.context.fetch(NSFetchRequest<Imported>(entityName: "Imported"))
		else {
			return nil
		}
		return Set(signed.compactMap(\.uuid) + imported.compactMap(\.uuid))
	}
}

extension StorageUsage.Kind {
	var title: String {
		switch self {
		case .signed: .localized("Signed Apps")
		case .imported: .localized("Imported Apps")
		case .archives: .localized("Archives")
		case .tweaks: .localized("Tweaks")
		case .certificates: .localized("Certificates")
		case .caches: .localized("Downloaded Icons & Data")
		case .temporary: .localized("Temporary Files")
		case .leftovers: .localized("Leftovers")
		case .other: .localized("Other")
		}
	}
	
	var color: Color {
		switch self {
		case .signed: .blue
		case .imported: .indigo
		case .archives: .teal
		case .tweaks: .orange
		case .certificates: .green
		case .caches: .pink
		case .temporary: .yellow
		case .leftovers: .red
		case .other: .gray
		}
	}
}

extension Int64 {
	fileprivate var asSize: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}

// MARK: - View
/// What takes up space in Feather.
struct StorageUsageView: View {
	@StateObject private var _meter = StorageMeter()
	@State private var _isAsking = false
	
	// MARK: Body
	var body: some View {
		NBList(.localized("Storage Used")) {
			if let usage = _meter.usage {
				_total(usage)
				_kinds(usage)
				_cleanUp(usage)
			} else {
				HStack {
					Text(.localized("Measuring…"))
						.foregroundStyle(.secondary)
					Spacer()
					ProgressView()
				}
			}
		}
		// Also on the way back from deleting something.
		.onAppear { Task { await _meter.measure() } }
		.refreshable { await _meter.measure() }
		.confirmationDialog(.localized("Free Up Space"), isPresented: $_isAsking, titleVisibility: .visible) {
			Button(.localized("Delete"), role: .destructive) {
				Task { await _meter.freeUp() }
			}
			Button(.localized("Cancel"), role: .cancel) {}
		} message: {
			Text(.localized("Deletes downloaded icons and data, temporary files and leftovers. Your apps, archives, tweaks and certificates stay."))
		}
	}
	
	@ViewBuilder
	private func _total(_ usage: StorageUsage) -> some View {
		Section {
			VStack(alignment: .leading, spacing: 10) {
				Text(verbatim: usage.total.asSize)
					.font(.title2.bold())
				GeometryReader { proxy in
					HStack(spacing: 0) {
						ForEach(StorageUsage.Kind.allCases, id: \.self) { kind in
							kind.color
								.frame(width: proxy.size.width * CGFloat(usage.sizes[kind] ?? 0) / CGFloat(max(usage.total, 1)))
						}
					}
				}
				.frame(height: 14)
				.clipShape(Capsule())
				.accessibilityHidden(true)
			}
			.padding(.vertical, 4)
			
			if let free = _meter.free {
				LabeledContent(.localized("Free on This Device"), value: free.asSize)
			}
		}
	}
	
	@ViewBuilder
	private func _kinds(_ usage: StorageUsage) -> some View {
		Section {
			ForEach(StorageUsage.Kind.allCases, id: \.self) { kind in
				let size = usage.sizes[kind] ?? 0
				if size > 0 || kind == .temporary {
					switch kind {
					case .signed:
						NavigationLink { StorageAppsView(kind: kind, sizes: usage.apps) } label: { _row(kind, size: size) }
					case .imported:
						NavigationLink { StorageAppsView(kind: kind, sizes: usage.apps) } label: { _row(kind, size: size) }
					case .archives:
						NavigationLink { StorageArchivesView() } label: { _row(kind, size: size) }
					case .tweaks:
						NavigationLink { TweaksView() } label: { _row(kind, size: size) }
					case .temporary:
						NavigationLink { TemporaryFilesView() } label: { _row(kind, size: size) }
					default:
						_row(kind, size: size)
					}
				}
			}
		} footer: {
			Text(.localized("Signing keeps the imported app too, so it's here twice. If you won't sign it again, you can delete the import. Leftovers are from imports or signing that didn't finish."))
		}
	}
	
	@ViewBuilder
	private func _row(_ kind: StorageUsage.Kind, size: Int64) -> some View {
		HStack {
			Circle()
				.fill(kind.color)
				.frame(width: 10, height: 10)
			Text(verbatim: kind.title)
			Spacer()
			Text(verbatim: size.asSize)
				.foregroundStyle(.secondary)
		}
	}
	
	@ViewBuilder
	private func _cleanUp(_ usage: StorageUsage) -> some View {
		Section {
			Button(role: .destructive) {
				if _meter.isInUse {
					UIAlertController.showAlertWithOk(
						title: .localized("Free Up Space"),
						message: .localized("Wait for your downloads and installs to finish, then try again.")
					)
				} else {
					_isAsking = true
				}
			} label: {
				HStack {
					Label(.localized("Free Up Space"), systemImage: "trash")
					Spacer()
					if _meter.isBusy {
						ProgressView()
					} else {
						Text(verbatim: usage.reclaimable.asSize)
							.foregroundStyle(.secondary)
					}
				}
			}
			.disabled(_meter.isBusy || usage.reclaimable == 0)
		} footer: {
			Text(.localized("Files from the last hour are kept, as they may still be needed."))
		}
	}
}

// MARK: - View
/// The apps that take the most space first.
private struct StorageAppsView: View {
	let kind: StorageUsage.Kind
	let sizes: [String: Int64]
	
	@FetchRequest(entity: Signed.entity(), sortDescriptors: [], animation: .snappy) private var _signed: FetchedResults<Signed>
	@FetchRequest(entity: Imported.entity(), sortDescriptors: [], animation: .snappy) private var _imported: FetchedResults<Imported>
	
	private var _apps: [AppInfoPresentable] {
		let apps = kind == .signed
			? _signed.map { $0 as AppInfoPresentable }
			: _imported.map { $0 as AppInfoPresentable }
		return apps.sorted { _size($0) > _size($1) }
	}
	
	private func _size(_ app: AppInfoPresentable) -> Int64 {
		app.uuid.flatMap { sizes[$0] } ?? 0
	}
	
	var body: some View {
		NBList(kind.title, displayMode: .inline) {
			Section {
				ForEach(_apps, id: \.uuid) { app in
					HStack(spacing: 14) {
						FRAppIconView(app: app, size: 44)
						VStack(alignment: .leading, spacing: 2) {
							Text(verbatim: app.name ?? .localized("Unknown"))
								.lineLimit(1)
							Text(verbatim: app.version ?? "")
								.font(.caption)
								.foregroundStyle(.secondary)
						}
						Spacer()
						Text(verbatim: _size(app).asSize)
							.font(.subheadline)
							.foregroundStyle(.secondary)
					}
					.swipeActions {
						Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
							Storage.shared.deleteApp(for: app)
						}
					}
				}
			} footer: {
				Text(.localized("Swipe left to delete one from your Library. What's installed on your device stays."))
			}
		}
	}
}

// MARK: - View
private struct StorageArchivesView: View {
	private struct Archive: Identifiable {
		let url: URL
		let size: Int64
		var id: URL { url }
	}
	
	@State private var _archives: [Archive] = []
	
	var body: some View {
		NBList(.localized("Archives"), displayMode: .inline) {
			Section {
				if _archives.isEmpty {
					Text(.localized("None found."))
						.foregroundStyle(.secondary)
				}
				ForEach(_archives) { archive in
					HStack {
						Text(verbatim: archive.url.lastPathComponent)
							.lineLimit(2)
						Spacer()
						Text(verbatim: archive.size.asSize)
							.font(.subheadline)
							.foregroundStyle(.secondary)
					}
					.swipeActions {
						Button(.localized("Delete"), systemImage: "trash", role: .destructive) { _delete(archive) }
					}
				}
			} footer: {
				Text(.localized("Files Risha made when you exported or shared an app. Swipe left to delete one."))
			}
		}
		.onAppear(perform: _load)
	}
	
	private func _load() {
		let files = (try? FileManager.default.contentsOfDirectory(at: FileManager.default.archives, includingPropertiesForKeys: nil)) ?? []
		_archives = files
			.map { Archive(url: $0, size: StorageUsage.size(of: $0)) }
			.sorted { $0.size > $1.size }
	}
	
	private func _delete(_ archive: Archive) {
		do {
			try FileManager.default.removeItem(at: archive.url)
		} catch {
			UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
		}
		_load()
	}
}
