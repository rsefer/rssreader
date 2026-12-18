import SwiftUI

struct DetailTabSwitcher: View {
	@Binding var activeTab: DetailTab
	let isAISummaryAvailable: Bool

	private var tabs: [DetailTab] {
		DetailTab.allCases.filter { $0 != .aiSummary || isAISummaryAvailable }
	}

	var body: some View {
		#if os(macOS)
		Picker("Mode", selection: $activeTab) {
			ForEach(tabs, id: \.self) { tab in
				Image(systemName: tab.icon)
					.help(tab.rawValue)
					.accessibilityLabel(tab.rawValue)
					.tag(tab)
			}
		}
		.pickerStyle(.segmented)
		.fixedSize()
		#else
		HStack(spacing: 8) {
			ForEach(tabs, id: \.self) { tab in
				Button {
					activeTab = tab
				} label: {
					Image(systemName: tab.icon)
						.font(.system(size: 17, weight: .medium))
						.frame(width: 40, height: 32)
						.foregroundStyle(activeTab == tab ? Theme.primary : Theme.secondary)
						.background {
							if activeTab == tab {
								RoundedRectangle(cornerRadius: 18, style: .continuous)
									.fill(Theme.selected)
							}
						}
				}
				.buttonStyle(.plain)
				.accessibilityLabel(tab.rawValue)
			}
		}
		#endif
	}
}
