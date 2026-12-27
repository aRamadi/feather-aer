//
//  AboutView.swift
//  Feather
//
//  Created by samara on 30.04.2025.
//

import SwiftUI
import NimbleViews
import NimbleJSON

// MARK: - Extension: Model
extension AboutView {
	struct CreditsModel: Codable, Hashable {
		let name: String?
		let desc: String?
		let github: String
	}
}

// MARK: - View
struct AboutView: View {
	@State private var _credits: [CreditsModel] = [
		.init(name: "aRamadi", desc: "Feather-AER Developer", github: "aRamadi"),
		.init(name: "C", desc: "Feather - Original Project", github: "claration"),
		.init(name: "Asami", desc: "Developer", github: "Nyasami"),
		.init(name: "Lakhan Lothiyi", desc: "AltStore Repositories", github: "llsc12"),
	]
	
	private let _sourceURL = "https://github.com/aRamadi/feather-aer"
	private let _licenseURL = "https://github.com/aRamadi/feather-aer/blob/main/LICENSE"
	private let _originalURL = "https://github.com/claration/feather"
	
	// MARK: Body
	var body: some View {
		NBList(.localized("About")) {
			Section {
				VStack {
					FRAppIconView(size: 72)
					
					Text(Bundle.main.exec)
						.font(.largeTitle)
						.bold()
						.foregroundStyle(Color.accentColor)
					
					HStack(spacing: 4) {
						Text(.localized("Version"))
						Text(verbatim: "\(Bundle.main.version) - AER")
					}
					.font(.footnote)
					.foregroundStyle(.secondary)
				}
			}
			.frame(maxWidth: .infinity)
			.listRowBackground(EmptyView())
			
			NBSection(.localized("Credits")) {
				ForEach(_credits, id: \.github) { credit in
					_credit(name: credit.name, desc: credit.desc, github: credit.github)
				}
				.transition(.slide)
			}
			
			NBSection(.localized("Sources & Licenses")) {
				_link(.localized("Source Code"), systemImage: "chevron.left.forwardslash.chevron.right", url: _sourceURL)
				_link(.localized("License (GPL-3.0)"), systemImage: "doc.text", url: _licenseURL)
				_link(.localized("Based on Feather"), systemImage: "arrow.triangle.branch", url: _originalURL)
			} footer: {
				Text(.localized("Feather-AER is free software under the GPL-3.0 license, derived from Feather by claration. Fix File Picker is based on RyukSign by Ryuk."))
			}
			
			NBSection(.localized("About This Project")) {
				Text(.localized("Feather-AER is a personal project, developed with AI assistance (\"vibe coded\") for the maintainer's own use. It's shared as is, without warranty, and isn't affiliated with the original Feather project."))
					.font(.footnote)
					.foregroundStyle(.secondary)
			}
		}
	}
}

// MARK: - Extension: view
extension AboutView {
	@ViewBuilder
	private func _link(_ title: String, systemImage: String, url: String) -> some View {
		Button {
			UIApplication.open(url)
		} label: {
			HStack {
				Label(title, systemImage: systemImage)
				Spacer()
				Image(systemName: "arrow.up.right")
					.foregroundColor(.secondary.opacity(0.65))
			}
		}
	}
	
	@ViewBuilder
	private func _credit(
		name: String?,
		desc: String?,
		github: String
	) -> some View {
		Button {
			UIApplication.open("https://github.com/\(github)")
		} label: {
			HStack {
				FRIconCellView(
					title: name ?? github,
					subtitle: desc ?? "",
					iconUrl: URL(string: "https://github.com/\(github).png")!,
					size: 45,
					isCircle: true
				)
				
				Image(systemName: "arrow.up.right")
					.foregroundColor(.secondary.opacity(0.65))
			}
		}
	}
}
