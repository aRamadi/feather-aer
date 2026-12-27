//
//  TweaksView.swift
//  Feather
//

import SwiftUI
import UniformTypeIdentifiers
import NimbleViews

// MARK: - View
/// The tweaks kept in Feather.
struct TweaksView: View {
	@ObservedObject private var _library = TweakLibrary.shared
	
	// MARK: Body
	var body: some View {
		NBList(.localized("Tweaks")) {
			Section {
				if _library.all.isEmpty {
					Text(.localized("No saved tweaks."))
						.foregroundStyle(.secondary)
				}
				ForEach(_library.all) { tweak in
					NavigationLink {
						TweakDetailView(tweak: tweak)
					} label: {
						TweakRowView(tweak: tweak, rule: _library.rules[tweak.name])
					}
					.swipeActions {
						TweakDeleteButton(tweak: tweak)
					}
				}
			} footer: {
				Text(.localized("Add .dylib, .deb, .framework, .bundle and .appex files, then choose them under Modify > Tweaks when you sign an app. A .zip or folder of them becomes a group, which is added as one. Tap a tweak to have it added by itself. They're also in Risha's Tweaks folder in Files."))
			}
		}
		.addsTweaks(to: _library)
		.onAppear { _library.reload() }
		.animation(.smooth, value: _library.all)
	}
}

// MARK: - View
/// What's in a tweak, and which apps get it by themselves.
struct TweakDetailView: View {
	let tweak: SavedTweak
	
	var body: some View {
		if tweak.kind == .group {
			TweakGroupView(tweak: tweak)
		} else {
			NBList(tweak.name) {
				Section {
					TweakRowView(tweak: tweak)
				} footer: {
					Text(verbatim: tweak.kind.explanation)
				}
				TweakRuleSections(tweak: tweak)
			}
		}
	}
}

// MARK: - View
private struct TweakGroupView: View {
	let tweak: SavedTweak
	@StateObject private var _contents: TweakLibrary
	
	init(tweak: SavedTweak) {
		self.tweak = tweak
		self.__contents = StateObject(wrappedValue: TweakLibrary(directory: tweak.url))
	}
	
	var body: some View {
		NBList(tweak.name) {
			Section {
				if _contents.all.isEmpty {
					Text(.localized("Nothing in it yet."))
						.foregroundStyle(.secondary)
				}
				ForEach(_contents.all) { item in
					TweakRowView(tweak: item)
						.swipeActions {
							TweakDeleteButton(tweak: item, library: _contents)
						}
				}
			} header: {
				Text(.localized("Contents"))
			} footer: {
				Text(verbatim: tweak.kind.explanation)
			}
			TweakRuleSections(tweak: tweak)
		}
		.addsTweaks(to: _contents)
		.onAppear { _contents.reload() }
		.animation(.smooth, value: _contents.all)
	}
}

// MARK: - View
/// Sets which apps get a tweak without choosing it.
private struct TweakRuleSections: View {
	let tweak: SavedTweak
	
	@ObservedObject private var _library = TweakLibrary.shared
	@FetchRequest(
		entity: Imported.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Imported.name, ascending: true)]
	) private var _imported: FetchedResults<Imported>
	@State private var _newIdentifier = ""
	
	private var _rule: Binding<TweakRule> {
		Binding(
			get: { _library.rules[tweak.name] ?? TweakRule() },
			set: { _library.setRule($0, for: tweak) }
		)
	}
	
	/// The ones in the Library, and any chosen before.
	private var _apps: [(identifier: String, name: String)] {
		var names = _rule.wrappedValue.apps
		for app in _imported {
			if let identifier = app.identifier { names[identifier] = app.name ?? identifier }
		}
		return names
			.map { (identifier: $0.key, name: $0.value) }
			.sorted { ($0.name.lowercased(), $0.identifier) < ($1.name.lowercased(), $1.identifier) }
	}
	
	var body: some View {
		Section {
			Toggle(.localized("Every iPhone and iPad App"), isOn: _rule.isForEveryApp)
		} header: {
			Text(.localized("Add Automatically"))
		} footer: {
			Text(.localized("Chosen for you when you sign an app, and you can still turn it off there. Apple TV apps and Risha itself are left out."))
		}
		
		Section {
			ForEach(_apps, id: \.identifier) { app in
				_row(app)
			}
			HStack {
				TextField(text: $_newIdentifier) { Text(verbatim: "com.example.app") }
					.textInputAutocapitalization(.never)
					.autocorrectionDisabled()
					.onSubmit(_add)
				Button(.localized("Add"), action: _add)
					.disabled(_trimmed.isEmpty)
			}
		} header: {
			Text(.localized("Only These Apps"))
		} footer: {
			Text(.localized("Uses the bundle ID the app had before you signed it."))
		}
	}
	
	private var _trimmed: String {
		_newIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	
	private func _add() {
		guard !_trimmed.isEmpty else { return }
		_rule.wrappedValue.apps[_trimmed] = _trimmed
		_newIdentifier = ""
	}
	
	@ViewBuilder
	private func _row(_ app: (identifier: String, name: String)) -> some View {
		let isChosen = _rule.wrappedValue.apps[app.identifier] != nil
		
		Button {
			_rule.wrappedValue.apps[app.identifier] = isChosen ? nil : app.name
		} label: {
			HStack {
				VStack(alignment: .leading, spacing: 2) {
					Text(verbatim: app.name)
					if app.name != app.identifier {
						Text(verbatim: app.identifier)
							.font(.caption)
							.foregroundStyle(.secondary)
					}
				}
				Spacer()
				Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
					.foregroundColor(isChosen ? .accentColor : .secondary)
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(isChosen ? .isSelected : [])
	}
}

// MARK: - View
struct TweakRowView: View {
	let tweak: SavedTweak
	var rule: TweakRule?
	
	var body: some View {
		Label {
			VStack(alignment: .leading, spacing: 2) {
				Text(verbatim: tweak.name)
					.lineLimit(2)
				Text(verbatim: _details)
					.font(.caption)
					.foregroundStyle(.secondary)
			}
		} icon: {
			Image(systemName: tweak.kind.systemImage)
		}
	}
	
	private var _details: String {
		var parts = [tweak.kind.title, ByteCountFormatter.string(fromByteCount: tweak.size, countStyle: .file)]
		if let rule, !rule.isOff {
			parts.append(rule.isForEveryApp ? .localized("Every app") : .localized("Chosen apps"))
		}
		return parts.joined(separator: " • ")
	}
}

extension SavedTweak.Kind {
	var title: String {
		switch self {
		case .dylib: .localized("Library")
		case .deb: .localized("Package")
		case .framework: .localized("Framework")
		case .bundle: .localized("Resources")
		case .appex: .localized("Extension")
		case .group: .localized("Group")
		}
	}
	
	var systemImage: String {
		switch self {
		case .dylib: "wrench.and.screwdriver"
		case .deb: "shippingbox"
		case .framework: "building.columns"
		case .bundle: "photo.on.rectangle"
		case .appex: "puzzlepiece.extension"
		case .group: "folder"
		}
	}
	
	var explanation: String {
		switch self {
		case .dylib: .localized("The app loads it when it opens.")
		case .deb: .localized("The libraries, frameworks and resources in it are added to the app.")
		case .framework: .localized("It's put in the app's Frameworks folder, and the app loads it when it opens.")
		case .bundle: .localized("Images and other files for a tweak. It does nothing without the tweak that uses it.")
		case .appex: .localized("It's added as one of the app's extensions, with an ID that starts with the app's.")
		case .group: .localized("Everything in it is added to the app together.")
		}
	}
}

// MARK: - View
struct TweakDeleteButton: View {
	let tweak: SavedTweak
	var library: TweakLibrary = .shared
	var onDelete: () -> Void = {}
	
	var body: some View {
		Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
			do {
				try library.delete(tweak)
				onDelete()
			} catch {
				UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
			}
		}
	}
}

// MARK: - Modifier
/// A menu that picks tweaks to keep, asking before replacing any.
private struct TweakImporter: ViewModifier {
	private enum Picker: String, Identifiable {
		case files, folder
		var id: String { rawValue }
	}
	
	let library: TweakLibrary
	let onAdd: ([URL]) -> Void
	
	@State private var _picker: Picker?
	@State private var _waiting: [URL] = []
	@State private var _isAsking = false
	@State private var _isNaming = false
	@State private var _groupName = ""
	
	func body(content: Content) -> some View {
		content
			.toolbar {
				ToolbarItem(placement: .topBarTrailing) {
					Menu {
						Button(.localized("Choose Files or .zip"), systemImage: "doc") { _picker = .files }
						Button(.localized("Choose a Folder, Framework or Bundle"), systemImage: "folder") { _picker = .folder }
						// Groups in groups would only be confusing.
						if library === TweakLibrary.shared {
							Button(.localized("New Group"), systemImage: "folder.badge.plus") {
								_groupName = ""
								_isNaming = true
							}
						}
					} label: {
						Label(.localized("Add"), systemImage: "plus")
							.labelStyle(.iconOnly)
					}
				}
			}
			.sheet(item: $_picker) { picker in
				FileImporterRepresentableView(
					allowedContentTypes: picker == .files ? [.dylib, .deb, .zip] : [.folder, .directory],
					allowsMultipleSelection: picker == .files,
					asCopy: picker == .files,
					onDocumentsPicked: _picked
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
				Text(verbatim: _waiting.map(TweakLibrary.savedName).joined(separator: "\n"))
			}
			.alert(.localized("New Group"), isPresented: $_isNaming) {
				TextField(.localized("Name"), text: $_groupName)
				Button(.localized("Add")) { _addGroup() }
				Button(.localized("Cancel"), role: .cancel) {}
			} message: {
				Text(.localized("Open it afterwards to put tweaks in it."))
			}
	}
	
	private func _picked(_ urls: [URL]) {
		let saved = urls.filter { library.has(TweakLibrary.savedName(for: $0)) }
		_add(urls.filter { !saved.contains($0) })
		_waiting = saved
		// Once the picker has closed, as it can't be shown on top of it.
		if !_waiting.isEmpty {
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { _isAsking = true }
		}
	}
	
	private func _addGroup() {
		guard !_groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
		do {
			try library.addGroup(named: _groupName)
		} catch {
			_show([error.localizedDescription])
		}
	}
	
	private func _add(_ files: [URL]) {
		var added: [URL] = []
		var problems: [String] = []
		for file in files {
			do {
				added.append(try library.add(file))
			} catch {
				problems.append("\(file.lastPathComponent): \(error.localizedDescription)")
			}
		}
		if !added.isEmpty { onAdd(added) }
		if !problems.isEmpty { _show(problems) }
	}
	
	private func _show(_ problems: [String]) {
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
			UIAlertController.showAlertWithOk(title: .localized("Error"), message: problems.joined(separator: "\n"))
		}
	}
}

extension View {
	/// Adds a + menu.
	/// - Parameter onAdd: Gets the saved copies.
	func addsTweaks(to library: TweakLibrary, onAdd: @escaping ([URL]) -> Void = { _ in }) -> some View {
		modifier(TweakImporter(library: library, onAdd: onAdd))
	}
}
