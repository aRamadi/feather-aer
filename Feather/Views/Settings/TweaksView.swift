//
//  TweaksView.swift
//  Feather
//

import SwiftUI
import NimbleViews

// MARK: - View
/// The tweaks kept in Feather.
struct TweaksView: View {
	@ObservedObject private var _library = TweakLibrary.shared
	@State private var _isAddingPresenting = false
	
	// MARK: Body
	var body: some View {
		NBList(.localized("Tweaks")) {
			Section {
				if _library.all.isEmpty {
					Text(.localized("No saved tweaks."))
						.foregroundStyle(.secondary)
				}
				ForEach(_library.all) { tweak in
					TweakRowView(tweak: tweak)
						.swipeActions {
							TweakDeleteButton(tweak: tweak)
						}
				}
			} footer: {
				Text(.localized("Add .dylib and .deb files here once, then choose them under Modify > Tweaks when you sign an app. They're also in Feather's Tweaks folder in Files."))
			}
		}
		.toolbar {
			NBToolbarButton(
				systemImage: "plus",
				style: .icon,
				placement: .topBarTrailing
			) {
				_isAddingPresenting = true
			}
		}
		.addsTweaks(isPresented: $_isAddingPresenting)
		.onAppear { _library.reload() }
		.animation(.smooth, value: _library.all)
	}
}

// MARK: - View
struct TweakRowView: View {
	let tweak: SavedTweak
	
	var body: some View {
		Label {
			VStack(alignment: .leading, spacing: 2) {
				Text(verbatim: tweak.name)
					.lineLimit(2)
				Text(verbatim: ByteCountFormatter.string(fromByteCount: tweak.size, countStyle: .file))
					.font(.caption)
					.foregroundStyle(.secondary)
			}
		} icon: {
			Image(systemName: tweak.url.pathExtension.lowercased() == "deb" ? "shippingbox" : "wrench.and.screwdriver")
		}
	}
}

// MARK: - View
struct TweakDeleteButton: View {
	let tweak: SavedTweak
	var onDelete: () -> Void = {}
	
	var body: some View {
		Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
			do {
				try TweakLibrary.shared.delete(tweak)
				onDelete()
			} catch {
				UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
			}
		}
	}
}

// MARK: - Modifier
/// Picks files to keep, asking before replacing any.
private struct TweakImporter: ViewModifier {
	@Binding var isPresented: Bool
	let onAdd: ([URL]) -> Void
	
	@State private var _waiting: [URL] = []
	@State private var _isAsking = false
	
	func body(content: Content) -> some View {
		content
			.sheet(isPresented: $isPresented) {
				FileImporterRepresentableView(
					allowedContentTypes: [.dylib, .deb],
					allowsMultipleSelection: true,
					onDocumentsPicked: { urls in
						let saved = urls.filter { TweakLibrary.shared.has($0.lastPathComponent) }
						_add(urls.filter { !saved.contains($0) })
						_waiting = saved
						// Once the picker has closed, as it can't be shown on top of it.
						if !_waiting.isEmpty {
							DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { _isAsking = true }
						}
					}
				)
				.ignoresSafeArea()
			}
			.alert(.localized("Replace Saved Tweaks?"), isPresented: $_isAsking) {
				Button(.localized("Replace"), role: .destructive) {
					_add(_waiting)
					_waiting = []
				}
				Button(.localized("Cancel"), role: .cancel) { _waiting = [] }
			} message: {
				Text(verbatim: _waiting.map(\.lastPathComponent).joined(separator: "\n"))
			}
	}
	
	private func _add(_ files: [URL]) {
		var added: [URL] = []
		var problems: [String] = []
		for file in files {
			do {
				added.append(try TweakLibrary.shared.add(file))
			} catch {
				problems.append("\(file.lastPathComponent): \(error.localizedDescription)")
			}
		}
		if !added.isEmpty { onAdd(added) }
		if !problems.isEmpty {
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
				UIAlertController.showAlertWithOk(title: .localized("Error"), message: problems.joined(separator: "\n"))
			}
		}
	}
}

extension View {
	/// - Parameter onAdd: Gets the saved copies.
	func addsTweaks(isPresented: Binding<Bool>, onAdd: @escaping ([URL]) -> Void = { _ in }) -> some View {
		modifier(TweakImporter(isPresented: isPresented, onAdd: onAdd))
	}
}
