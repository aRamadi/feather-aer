//
//  TabbarView.swift
//  feather
//
//  Created by samara on 23.03.2025.
//

import SwiftUI

struct TabbarView: View {
	@State private var selectedTab: TabEnum = TabBarSettings.launchTab
	@AppStorage(TabBarSettings.showsNamesKey) private var _showsNames = true
	@ObservedObject private var _updater = SelfUpdater.shared

	var body: some View {
		TabView(selection: $selectedTab) {
			ForEach(TabEnum.defaultTabs, id: \.hashValue) { tab in
				TabEnum.view(for: tab)
					.tabItem {
						TabBarLabel(tab: tab, showsName: _showsNames)
					}
					.badge(tab == .settings && _updater.hasNews ? 1 : 0)
					.tag(tab)
			}
		}
	}
}
