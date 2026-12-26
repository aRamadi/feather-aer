//
//  SigningAppPropertiesView.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct SigningPropertiesView: View {
	@Environment(\.dismiss) var dismiss
	
	@State private var text: String = ""
	
	var saveButtonDisabled: Bool {
		text == initialValue
	}
	
	var title: String
	var initialValue: String 
	var certificateIdentifier: String? = nil
	var uniqueIdentifier: String? = nil
	var currentIdentifier: String? = nil
	@Binding var bindingValue: String?
	
	// MARK: Body
	var body: some View {
		NBList(title) {
			TextField(initialValue, text: $text)
				.textInputAutocapitalization(.none)
			
			if let certificateIdentifier {
				Section {
					Button(.localized("Use Certificate's Bundle ID"), systemImage: "checkmark.seal") {
						text = certificateIdentifier
					}
					.disabled(text == certificateIdentifier)
				} footer: {
					Text(verbatim: .localized("Signs the app as %@, so it can use features tied to that identifier, such as push notifications. Apps with the same identifier replace each other when installed.", arguments: certificateIdentifier))
				}
			}
			
			if let uniqueIdentifier {
				Section {
					Button(.localized("Use a Unique ID From the Certificate"), systemImage: "number") {
						text = uniqueIdentifier
					}
					.disabled(text == uniqueIdentifier)
				} footer: {
					Text(verbatim: .localized("Signs the app as %@, so it can be installed next to others that use the certificate's ID. This is new, and may not work for every app.", arguments: uniqueIdentifier))
				}
			}
			
			if let currentIdentifier {
				Section {
					Button(.localized("Update This Copy of Feather"), systemImage: "arrow.triangle.2.circlepath") {
						text = currentIdentifier
					}
					.disabled(text == currentIdentifier)
				} footer: {
					Text(verbatim: .localized("Signs it as %@, so installing it replaces the Feather you're using now and keeps its data. Use the certificate this copy was signed with.", arguments: currentIdentifier))
				}
			}
		}
		.toolbar {
			NBToolbarButton(
				.localized("Save"),
				style: .text,
				placement: .topBarTrailing,
				isDisabled: saveButtonDisabled
			) {
				if !saveButtonDisabled {
					bindingValue = text
					dismiss()
				}
			}
		}
		.onAppear {
			text = initialValue
		}
	}
}
