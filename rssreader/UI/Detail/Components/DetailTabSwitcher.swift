import SeferBrand
import SeferUI
import SwiftUI

struct DetailTabSwitcher: View {
    @Binding var activeTab: DetailTab
    let isAISummaryAvailable: Bool

    private var tabs: [DetailTab] {
        DetailTab.allCases.filter { $0 != .aiSummary || isAISummaryAvailable }
    }

    var body: some View {
        #if os(macOS)
        CalmSegments(selection: $activeTab, options: tabs.map { ($0, $0.rawValue) })
        #else
        HStack(spacing: 8) {
            ForEach(tabs, id: \.self) { tab in
                Button {
                    activeTab = tab
                } label: {
                    tab.icon.view(size: 17)
                        .frame(width: 40, height: 32)
                        .foregroundStyle(activeTab == tab ? Brand.foreground : Brand.mutedForeground)
                        .background {
                            if activeTab == tab {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(Brand.selected)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.rawValue)
            }
        }
        .softAnimation(.softSettle, value: activeTab)
        #endif
    }
}
