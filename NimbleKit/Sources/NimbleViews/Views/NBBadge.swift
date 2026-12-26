//
//  NBBadge.swift
//  NimbleKit
//

import SwiftUI

/// A small label, such as the platform an app is for.
public struct NBBadge: View {
	private let _title: String
	
	public init(_ title: String) {
		self._title = title
	}
	
	public var body: some View {
		Text(_title)
			.font(.caption2.weight(.semibold))
			.foregroundColor(.secondary)
			.lineLimit(1)
			.fixedSize()
			.padding(.horizontal, 6)
			.padding(.vertical, 2)
			.background(Capsule().fill(Color.secondary.opacity(0.18)))
	}
}
