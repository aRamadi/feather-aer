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
