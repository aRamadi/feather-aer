//
//  InstallHelpView.swift
//  Feather
//

import SwiftUI
import NimbleViews

// MARK: - View
/// Explains what iOS says when it doesn't install an app, as it doesn't tell Risha.
struct InstallHelpView: View {
	// MARK: Body
	var body: some View {
		List {
			ForEach(InstallProblem.shown, id: \.message) { item in
				Section {
					ForEach(item.problems, id: \.self) { problem in
						VStack(alignment: .leading, spacing: 4) {
							Text(verbatim: problem.title)
								.font(.headline)
							Text(verbatim: problem.advice())
								.font(.subheadline)
								.foregroundStyle(.secondary)
						}
						.padding(.vertical, 2)
					}
				} header: {
					Text(verbatim: item.message)
						.textCase(nil)
				}
			}
		}
		.navigationTitle(.localized("If iOS Shows an Error"))
		.navigationBarTitleDisplayMode(.inline)
	}
}
