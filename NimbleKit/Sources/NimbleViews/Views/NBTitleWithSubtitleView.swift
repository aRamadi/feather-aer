//
//  FRTitleWithSubtitleView.swift
//  Feather
//
//  Created by samara on 3.05.2025.
//

import SwiftUI

public struct NBTitleWithSubtitleView: View {
	private let _title: String
	private let _subtitle: String
	private var _linelimit: Int? = nil
	private let _badge: String?
	
	public init(title: String, subtitle: String, linelimit: Int? = nil, badge: String? = nil) {
		self._title = title
		self._subtitle = subtitle
		self._linelimit = linelimit
		self._badge = badge
	}
	
	public var body: some View {
		VStack(alignment: .leading, spacing: 2) {
			HStack(spacing: 6) {
				Text(_title)
					.font(.headline)
					.foregroundColor(.primary)
				if let _badge {
					NBBadge(_badge)
				}
			}
			Text(_subtitle)
				.font(.subheadline)
				.foregroundColor(.secondary)
		}
		.padding(.vertical, 2)
		.lineLimit(_linelimit)
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}
