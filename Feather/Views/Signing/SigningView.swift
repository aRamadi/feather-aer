//
//  SigningView.swift
//  Feather
//
//  Created by samara on 14.04.2025.
//

import SwiftUI
import PhotosUI
import NimbleViews

// MARK: - View
struct SigningView: View {
	@Environment(\.dismiss) var dismiss
	@StateObject private var _optionsManager = OptionsManager.shared
	@ObservedObject private var _history = SigningHistory.shared
	
	@State private var _temporaryOptions: Options = OptionsManager.shared.options
	@State private var _temporaryCertificate: String
	@State private var _isAltPickerPresenting = false
	@State private var _isFilePickerPresenting = false
	@State private var _isImagePickerPresenting = false
	@State private var _isSigning = false
	@State private var _signingProgress = 0.0
	@State private var _selectedPhoto: PhotosPickerItem? = nil
	@State var appIcon: UIImage?
	@State private var _extensions: [AppExtension] = []
	@State private var _didLoad = false
	@State private var _groups: [SharedGroups.Group] = []
	/// Which groups other apps have.
	@State private var _groupUses: [SharedGroupUse] = []
	/// The options from before the ones in the history were used.
	@State private var _optionsBeforeUse: Options?
	/// Whether Separate Keychain was turned on because of the history.
	@State private var _didSeparateKeychain = false
	
	// MARK: Fetch
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var certificates: FetchedResults<CertificatePair>
	
	private func _selectedCert() -> CertificatePair? {
		certificates.first { $0.uuid == _temporaryCertificate }
	}
	
	/// Whether this is a copy of Feather, and so could update the one in use.
	private var _isFeather: Bool {
		app.identifier == Bundle.main.bundleIdentifier
			|| app.identifier?.hasPrefix("thewonderofyou.Feather") == true
	}
	
	/// The bundle identifier the selected certificate's profile was made for, or
	/// `nil` if it's a wildcard and so doesn't name a specific one.
	private func _certificateIdentifier() -> String? {
		guard
			let cert = _selectedCert(),
			let entitlements = Storage.shared.getProvisionFileDecoded(for: cert)?.Entitlements,
			let applicationIdentifier = entitlements["application-identifier"]?.value as? String,
			let separator = applicationIdentifier.firstIndex(of: ".")
		else {
			return nil
		}
		
		let identifier = String(applicationIdentifier[applicationIdentifier.index(after: separator)...])
		return identifier.isEmpty || identifier.contains("*") ? nil : identifier
	}
	
	private func _uniqueIdentifier() -> String? {
		SharedGroupUse.uniqueIdentifier(for: app.identifier, certificate: _certificateIdentifier())
	}
	
	/// The app groups that can be used in place of the app's own.
	private func _allowedGroups() -> [String] {
		guard let profile = _selectedCert().flatMap({ EntitlementsFile(certificate: $0) }) else { return [] }
		let edited = _temporaryOptions.appEntitlementsFile
			.flatMap { try? Data(contentsOf: $0) }
			.flatMap { try? EntitlementsFile(data: $0) }
		return SharedGroupsFix.usableGroups(in: (edited ?? profile).values)
			.filter { profile.allows($0, for: SharedGroups.key) }
	}
	
	/// The one that will be used.
	private func _sharedGroup(from allowed: [String]) -> String? {
		if let chosen = _temporaryOptions.sharedGroup, allowed.contains(chosen) { return chosen }
		return SharedGroupUse.group(for: app.identifier, name: app.name, allowed: allowed, uses: _groupUses)
	}
	
	var app: AppInfoPresentable
	private let _isAppleTVApp: Bool
	
	init(app: AppInfoPresentable) {
		self.app = app
		self._isAppleTVApp = AppleTVCheck.isAppleTVApp(app)
		__temporaryCertificate = State(initialValue: AppleTVCheck.certificateID(for: app, default: SelectedCertificate.id) ?? "")
	}
		
	// MARK: Body
	var body: some View {
		NBNavigationView("", displayMode: .inline) {
			Form {
				_customizationOptions(for: app)
				_historySection()
				_cert()
				_extensionsSection()
				_sharedDataSection()
				_customizationProperties(for: app)
				
				// horrible
				Rectangle()
					.foregroundStyle(.clear)
					.frame(height: 30)
					.listRowBackground(EmptyView())
			}
			.overlay {
				VStack(spacing: 0) {
					Spacer()
					NBVariableBlurView()
						.frame(height: UIDevice.current.userInterfaceIdiom == .pad ? 60 : 80)
						.rotationEffect(.degrees(180))
						.overlay {
							Group {
								if _isSigning {
									_progressBar()
								} else {
									Button {
										_start()
									} label: {
										NBSheetButton(title: .localized("Start Signing"), style: .prominent)
											.padding()
									}
									.buttonStyle(.plain)
								}
							}
							.offset(y: UIDevice.current.userInterfaceIdiom == .pad ? -20 : -40)
						}
				}
				.ignoresSafeArea(edges: .bottom)
			}

			.toolbar {
				NBToolbarButton(role: .dismiss)
				ToolbarItem(placement: .principal) {
					Image("Glyph")
						.resizable()
						.scaledToFit()
						.frame(height: 38)
				}
				NBToolbarButton(
					.localized("Reset"),
					style: .text,
					placement: .topBarTrailing
				) {
					_temporaryOptions = OptionsManager.shared.options
					_optionsBeforeUse = nil
					_didSeparateKeychain = false
					appIcon = nil
				}
			}
			.sheet(isPresented: $_isAltPickerPresenting) { SigningAlternativeIconView(app: app, appIcon: $appIcon, isModifing: .constant(true)) }
			.sheet(isPresented: $_isFilePickerPresenting) {
				FileImporterRepresentableView(
					allowedContentTypes:  [.image],
					onDocumentsPicked: { urls in
						guard let selectedFileURL = urls.first else { return }
						self.appIcon = UIImage.fromFile(selectedFileURL)?.resizeToSquare()
					}
				)
				.ignoresSafeArea()
			}
			.photosPicker(isPresented: $_isImagePickerPresenting, selection: $_selectedPhoto)
			.onChange(of: _selectedPhoto) { newValue in
				guard let newValue else { return }
				
				Task {
					if let data = try? await newValue.loadTransferable(type: Data.self),
					   let image = UIImage(data: data)?.resizeToSquare() {
						appIcon = image
					}
				}
			}
			.onChange(of: _temporaryCertificate) { _ in _certificateChanged() }
			.disabled(_isSigning)
			.animation(.smooth, value: _isSigning)
		}
		.task {
			await _history.importSignedApps()
			guard _groups.isEmpty, let url = Storage.shared.getAppDirectory(for: app) else { return }
			_groups = await Task.detached(priority: .userInitiated) { SharedGroups.find(in: url) }.value
		}
		.onAppear {
			let signed: [Signed] = (try? Storage.shared.context.fetch(Signed.fetchRequest())) ?? []
			if !_didLoad {
				_didLoad = true
				_separateKeychainIfNeeded()
			}
			
			_groupUses = signed
				.compactMap { Storage.shared.getAppDirectory(for: $0) }
				.compactMap { SharedGroupUse(signed: $0) } + SharedGroupUse.saved
			
			if let url = Storage.shared.getAppDirectory(for: app) {
				_extensions = AppExtension.all(in: url)
			}
			
			// ppq protection
			if
				_optionsManager.options.ppqProtection,
				let identifier = app.identifier,
				let cert = _selectedCert(),
				cert.ppQCheck
			{
				_temporaryOptions.appIdentifier = "\(identifier).\(_optionsManager.options.ppqString)"
			}
			
			if
				let currentBundleId = app.identifier,
				let newBundleId = _temporaryOptions.identifiers[currentBundleId]
			{
				_temporaryOptions.appIdentifier = newBundleId
			}
			
			if
				let currentName = app.name,
				let newName = _temporaryOptions.displayNames[currentName]
			{
				_temporaryOptions.appName = newName
			}
		}
	}
}

// MARK: - Extension: View
extension SigningView {
	@ViewBuilder
	private func _customizationOptions(for app: AppInfoPresentable) -> some View {
		NBSection(.localized("Customization")) {
			Menu {
				Button(.localized("Select Alternative Icon"), systemImage: "app.dashed") { _isAltPickerPresenting = true }
				Button(.localized("Choose from Files"), systemImage: "folder") { _isFilePickerPresenting = true }
				Button(.localized("Choose from Photos"), systemImage: "photo") { _isImagePickerPresenting = true }
			} label: {
				HStack(spacing: 10) {
					if let icon = appIcon {
						if _isAppleTVApp {
							Image(uiImage: icon.appleTVIcon).appleTVIconStyle()
						} else {
							Image(uiImage: icon).appIconStyle()
						}
					} else {
						FRAppIconView(app: app, size: 56)
					}
					if _isAppleTVApp {
						NBBadge("tvOS")
					}
				}
			}
			
			_infoCell(.localized("Name"), desc: _temporaryOptions.appName ?? app.name) {
				SigningPropertiesView(
					title: .localized("Name"),
					initialValue: _temporaryOptions.appName ?? (app.name ?? ""),
					bindingValue: $_temporaryOptions.appName
				)
			}
			_infoCell(.localized("Identifier"), desc: _temporaryOptions.appIdentifier ?? app.identifier) {
				SigningPropertiesView(
					title: .localized("Identifier"),
					initialValue: _temporaryOptions.appIdentifier ?? (app.identifier ?? ""),
					certificateIdentifier: _certificateIdentifier(),
					uniqueIdentifier: _uniqueIdentifier(),
					currentIdentifier: _isFeather ? Bundle.main.bundleIdentifier : nil,
					bindingValue: $_temporaryOptions.appIdentifier
				)
			}
			_infoCell(.localized("Version"), desc: _temporaryOptions.appVersion ?? app.version) {
				SigningPropertiesView(
					title: .localized("Version"),
					initialValue: _temporaryOptions.appVersion ?? (app.version ?? ""),
					bindingValue: $_temporaryOptions.appVersion
				)
			}
		}
	}
	
	/// How this app was last signed with the selected certificate.
	private func _lastRecord() -> SigningRecord? {
		guard let certificate = _selectedCert() else { return nil }
		return _history.last(
			identifier: app.identifier,
			name: app.name,
			isAppleTV: _isAppleTVApp,
			certificateID: SigningRecord.id(of: certificate),
			certificate: SigningRecord.name(of: certificate)
		)
	}
	
	/// Or an update would lose its logins.
	private func _separateKeychainIfNeeded() {
		guard
			!_temporaryOptions.separateKeychain,
			let last = _lastRecord(),
			KeychainSeparation.isSeparate(last.keychainGroups, identifier: last.signedIdentifier)
		else {
			return
		}
		_temporaryOptions.separateKeychain = true
		_didSeparateKeychain = true
	}
	
	/// What came from the history was for the other certificate.
	private func _certificateChanged() {
		if let before = _optionsBeforeUse {
			_temporaryOptions.appIdentifier = before.appIdentifier
			_temporaryOptions.fixSharedGroups = before.fixSharedGroups
			_temporaryOptions.sharedGroup = before.sharedGroup
			_temporaryOptions.appEntitlementsFile = before.appEntitlementsFile
			_optionsBeforeUse = nil
		}
		if _didSeparateKeychain {
			_temporaryOptions.separateKeychain = false
			_didSeparateKeychain = false
		}
		_separateKeychainIfNeeded()
	}
	
	@ViewBuilder
	private func _historySection() -> some View {
		if let record = _lastRecord() {
			Section {
				NavigationLink {
					SigningRecordView(record: record) { _use(record) }
				} label: {
					Label {
						VStack(alignment: .leading, spacing: 2) {
							Text(.localized("Last Signed With"))
							Text(verbatim: record.signedIdentifier ?? "")
								.font(.caption)
								.foregroundStyle(.secondary)
								.lineLimit(1)
								.truncationMode(.middle)
						}
					} icon: {
						Image(systemName: "clock.arrow.circlepath")
					}
				}
			} footer: {
				Text(.localized("With the certificate selected below."))
			}
		}
	}
	
	/// Sets up the app the way it was signed before.
	private func _use(_ record: SigningRecord) {
		if _optionsBeforeUse == nil { _optionsBeforeUse = _temporaryOptions }
		_temporaryOptions.appIdentifier = record.signedIdentifier
		_temporaryOptions.fixSharedGroups = record.isFixed
		_temporaryOptions.sharedGroup = record.isFixed ? record.sharedGroups.first : nil
		
		guard let profile = _selectedCert().flatMap({ EntitlementsFile(certificate: $0) }) else { return }
		let current = _temporaryOptions.appEntitlementsFile
			.flatMap { try? Data(contentsOf: $0) }
			.flatMap { try? EntitlementsFile(data: $0) } ?? profile
		if let file = record.entitlements(from: current, profile: profile) {
			let url = FileManager.default.temporaryDirectory
				.appendingPathComponent("FeatherEntitlements-\(UUID().uuidString)")
				.appendingPathExtension("entitlements")
			do {
				try file.xml().write(to: url, options: .atomic)
				_temporaryOptions.appEntitlementsFile = url
			} catch {
				UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
			}
		}
	}
	
	@ViewBuilder
	private func _cert() -> some View {
		NBSection(.localized("Signing")) {
			if let cert = _selectedCert() {
				NavigationLink {
					CertificatesView(selectedCert: $_temporaryCertificate, appleTVOnly: _isAppleTVApp)
				} label: {
					CertificatesCellView(
						cert: cert
					)
				}
			} else {
				Text(_isAppleTVApp ? .localized("No Apple TV Certificate") : .localized("No Certificate"))
					.font(.footnote)
					.foregroundColor(.disabled())
			}
		} footer: {
			if _isAppleTVApp {
				Text(.localized("This is an Apple TV app, so only certificates with a tvOS profile are shown."))
			}
		}
	}
	
	@ViewBuilder
	private func _extensionsSection() -> some View {
		if !_extensions.isEmpty {
			let hasProfile = _temporaryOptions.addProfileToExtensions && !_temporaryOptions.removeProvisioning
			
			NBSection(.localized("Extensions")) {
				ForEach(_extensions) { item in
					HStack {
						Label {
							VStack(alignment: .leading, spacing: 2) {
								Text(verbatim: item.name)
								Text(verbatim: item.identifier(replacing: app.identifier, with: _temporaryOptions.appIdentifier))
									.font(.caption)
									.foregroundStyle(.secondary)
									.lineLimit(1)
									.truncationMode(.middle)
							}
						} icon: {
							Image(systemName: "puzzlepiece.extension")
						}
						Spacer()
						Text(hasProfile ? .localized("Profile Inside") : .localized("No Profile"))
							.font(.footnote)
							.foregroundStyle(.secondary)
					}
				}
				
				Toggle(.localized("Add Profile to Extensions"), systemImage: "doc.badge.plus", isOn: $_temporaryOptions.addProfileToExtensions)
					.disabled(_temporaryOptions.removeProvisioning)
			} footer: {
				Text(.localized("Extensions are always signed with the app's certificate and entitlements. Some also need its profile inside them to find the data they share with the app. Turn it off if the app won't install."))
			}
		}
	}
	
	@ViewBuilder
	private func _sharedDataSection() -> some View {
		if !_groups.isEmpty || _temporaryOptions.fixSharedGroups {
			let allowed = _allowedGroups()
			let needsFix = _groups.isEmpty || !_groups.allSatisfy { allowed.contains($0.name) }
			
			NBSection(.localized("Shared App Data")) {
				ForEach(_groups) { group in
					Label {
						VStack(alignment: .leading, spacing: 2) {
							Text(verbatim: group.name)
								.lineLimit(1)
								.truncationMode(.middle)
							_groupStatus(group.name, allowed: allowed)
								.font(.caption)
						}
					} icon: {
						Image(systemName: "externaldrive")
					}
				}
				
				Toggle(.localized("Fix Shared App Data"), systemImage: "square.on.square.dashed", isOn: $_temporaryOptions.fixSharedGroups)
				
				if _temporaryOptions.fixSharedGroups, needsFix {
					if allowed.count > 1 {
						_groupPicker(allowed)
					}
					if let unique = _uniqueIdentifier(), !_usesCertificateIdentifier {
						Button(.localized("Use a Unique ID From the Certificate"), systemImage: "number") {
							_temporaryOptions.appIdentifier = unique
						}
					}
				}
			} footer: {
				Text(.localized("The app and its extensions share data through this. If your certificate doesn't allow it, the fix uses one that it does. Try it if widgets or Top Shelf stay empty. On Apple TV, the app may also need an ID from the certificate. Only one app can use the certificate's own, so a unique one lets you install more."))
			}
		}
	}
	
	private var _usesCertificateIdentifier: Bool {
		guard
			let certificate = _certificateIdentifier(),
			let current = _temporaryOptions.appIdentifier ?? app.identifier
		else {
			return false
		}
		return current == certificate || current.hasPrefix(certificate + ".")
	}
	
	@ViewBuilder
	private func _groupPicker(_ allowed: [String]) -> some View {
		Picker(selection: Binding(
			get: { _sharedGroup(from: allowed) ?? "" },
			set: { _temporaryOptions.sharedGroup = $0 }
		)) {
			ForEach(allowed, id: \.self) { group in
				let user = _groupUses.last { $0.group == group && !$0.isFor(identifier: app.identifier, name: app.name) }
				Text(verbatim: user.map { "\(group) (\($0.name ?? $0.identifier ?? "?"))" } ?? group)
					.tag(group)
			}
		} label: {
			Label(.localized("Group to Use"), systemImage: "externaldrive.badge.checkmark")
		}
	}
	
	private func _groupStatus(_ name: String, allowed: [String]) -> Text {
		if allowed.contains(name) {
			return Text(.localized("Allowed by the certificate")).foregroundColor(.green)
		}
		if _temporaryOptions.fixSharedGroups, let group = _sharedGroup(from: allowed) {
			return Text(verbatim: "→ \(group)").foregroundColor(.green)
		}
		if allowed.isEmpty {
			return Text(.localized("Your certificate has no shared groups")).foregroundColor(.orange)
		}
		return Text(.localized("Not allowed by the certificate")).foregroundColor(.orange)
	}
	
	@ViewBuilder
	private func _progressBar() -> some View {
		VStack(spacing: 8) {
			ProgressView(value: _signingProgress)
				.animation(.smooth, value: _signingProgress)
			Text(verbatim: "\(String.localized("Signing")) \(Int(_signingProgress * 100))%")
				.font(.footnote)
				.monospacedDigit()
				.foregroundStyle(.secondary)
		}
		.padding(.horizontal, 20)
		.frame(maxWidth: .infinity)
		.frame(height: 50)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
		.padding()
		.accessibilityElement(children: .combine)
	}
	
	@ViewBuilder
	private func _customizationProperties(for app: AppInfoPresentable) -> some View {
		NBSection(.localized("Advanced")) {
			DisclosureGroup(.localized("Modify")) {
				NavigationLink(.localized("Existing Dylibs")) {
					SigningDylibView(
						app: app,
						options: $_temporaryOptions.optional()
					)
				}
				
				NavigationLink(.localized("Frameworks & PlugIns")) {
					SigningFrameworksView(
						app: app,
						options: $_temporaryOptions.optional()
					)
				}
			
				NavigationLink {
					SigningEntitlementsView(
						app: app,
						certificate: _selectedCert(),
						bindingValue: $_temporaryOptions.appEntitlementsFile
					)
				} label: {
					LabeledContent(.localized("Entitlements")) {
						if _temporaryOptions.appEntitlementsFile != nil {
							Text(.localized("Edited"))
						}
					}
				}
				
				NavigationLink(.localized("Tweaks")) {
					SigningTweaksView(
						options: $_temporaryOptions
					)
				}
			}
			
			NavigationLink(.localized("Properties")) {
				Form { SigningOptionsView(
					options: $_temporaryOptions,
					temporaryOptions: _optionsManager.options
				)}
				.navigationTitle(.localized("Properties"))
			}
		}
	}
	
	@ViewBuilder
	private func _infoCell<V: View>(_ title: String, desc: String?, @ViewBuilder destination: () -> V) -> some View {
		NavigationLink {
			destination()
		} label: {
			LabeledContent(title) {
				Text(desc ?? .localized("Unknown"))
			}
		}
	}
}

// MARK: - Extension: View (import)
extension SigningView {
	private func _start() {
		guard
			_selectedCert() != nil || _temporaryOptions.signingOption != .default
		else {
			UIAlertController.showAlertWithOk(
				title: _isAppleTVApp ? .localized("No Apple TV Certificate") : .localized("No Certificate"),
				message: _isAppleTVApp
					? .localized("This is an Apple TV app, so it needs a certificate with a tvOS profile. Import one in Settings, then try again.")
					: .localized("Please go to settings and import a valid certificate"),
				isCancel: true
			)
			return
		}

		let generator = UIImpactFeedbackGenerator(style: .light)
		generator.impactOccurred()
		_signingProgress = 0
		_isSigning = true
		if _temporaryOptions.fixSharedGroups {
			_temporaryOptions.sharedGroup = _sharedGroup(from: _allowedGroups())
		}
		
		FR.signPackageFile(
			app,
			using: _temporaryOptions,
			icon: appIcon,
			certificate: _selectedCert(),
			progress: { _signingProgress = max(_signingProgress, $0) },
			notice: { message in
				// Once this screen has closed, as it would close along with it.
				DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
					UIAlertController.showAlertWithOk(title: .localized("Tweaks"), message: message)
				}
			}
		) { error in
			if let error {
				let ok = UIAlertAction(title: .localized("Dismiss"), style: .cancel) { _ in
					dismiss()
				}
				
				UIAlertController.showAlert(
					title: "Error",
					message: error.localizedDescription,
					actions: [ok]
				)
			} else {
				if
					_temporaryOptions.post_deleteAppAfterSigned,
					!app.isSigned
				{
					Storage.shared.deleteApp(for: app)
				}
				
				if _temporaryOptions.post_installAppAfterSigned {
					DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
						NotificationCenter.default.post(name: Notification.Name("Feather.installApp"), object: nil)
					}
				}
				dismiss()
			}
		}
	}
}
