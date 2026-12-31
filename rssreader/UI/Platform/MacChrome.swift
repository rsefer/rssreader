#if os(macOS)
import SeferBrand
import SeferUI
import SwiftUI

enum MacSidebar {
    static let hiddenKey = "sidebarHidden"
    static let widthKey = "listWidth"
    static let widths = 320.0...560.0
    static let defaultWidth = 400.0

    /// The search field is in the list, so a hidden list comes back first.
    @MainActor static func searchArticles() {
        let wasHidden = UserDefaults.standard.bool(forKey: hiddenKey)
        UserDefaults.standard.set(false, forKey: hiddenKey)
        Task { @MainActor in
            if wasHidden { try? await Task.sleep(for: .milliseconds(100)) }
            NotificationCenter.default.post(name: .focusFeedSearch, object: nil)
        }
    }
}

/// What the hidden list leaves behind (the brand's `SidebarRail`): search, New, Today and Archive as icons, and a warning when a
/// sync needs attention. Each brings the list back, since that is where its result shows.
struct MacSidebarRail: View {
    @AppStorage(MacSidebar.hiddenKey) private var sidebarHidden = false
    @EnvironmentObject private var service: FreshRSSService

    var body: some View {
        SidebarRail(showSidebar: { sidebarHidden = false }) {
            SidebarRailButton("Search articles", icon: "search", help: "Search articles (⌘K)") { MacSidebar.searchArticles() }
            SidebarRailGap()
            ForEach(Array(SidebarMode.allCases.enumerated()), id: \.element) { index, mode in
                SidebarRailButton(
                    mode.rawValue, icon: mode.icon.rawValue, help: "\(mode.rawValue) (⌘\(index + 1))",
                    isSelected: service.sidebarMode == mode && service.selectedSubscriptionID == nil
                ) {
                    service.selectedSubscriptionID = nil
                    service.sidebarMode = mode
                    sidebarHidden = false
                }
            }
        } footer: {
            warning
        }
    }

    /// The sidebar's status lines, as one icon. A click syncs again.
    @ViewBuilder
    private var warning: some View {
        let pending = service.pendingReadChanges.count
        if let problem = service.errorMessage ?? service.syncErrorMessage ?? (pending > 0 ? "\(pending) read update(s) pending" : nil) {
            SidebarRailButton(problem) {
                Task { await service.refreshCurrentMode() }
            } icon: {
                Lucide("triangle-alert", size: 16).foregroundStyle(service.syncErrorMessage == nil ? Brand.warning : Brand.danger)
            }
        }
    }
}

/// The brand's `PageHeader` at the top of the article's sheet, in place of the window's toolbar. With the list collapsed it also
/// holds the list's own actions (the rail brings the list back).
struct MacHeader<Leading: View, Centre: View, Trailing: View>: View {
    let openSettings: () -> Void
    @ViewBuilder var leading: Leading
    @ViewBuilder var centre: Centre
    @ViewBuilder var trailing: Trailing

    @AppStorage(MacSidebar.hiddenKey) private var sidebarHidden = false
    @EnvironmentObject private var service: FreshRSSService

    var body: some View {
        PageHeader {
            if sidebarHidden {
                HStack(spacing: 14) {
                    GlobalActionsButtons(openSettings: openSettings)
                        .environmentObject(service)
                }
                .headerControls()
            }
            leading.headerControls()
        } centre: {
            centre
        } trailing: {
            trailing.headerControls()
        }
        // The article fills the sheet, so its header does too, rather than stopping at the page's column.
        .environment(\.brandHeaderWidth, .infinity)
    }
}

/// An existing `Label` button drawn as a header's muted icon; the title is still what VoiceOver says.
private struct HeaderLabelStyle: LabelStyle {
    @Environment(\.brandTheme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon.frame(width: 26, height: 26)
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(theme.mutedForeground)
        .contentShape(Rectangle())
    }
}

extension View {
    func headerControls() -> some View {
        labelStyle(HeaderLabelStyle()).buttonStyle(.hoverIcon)
    }
}

/// The list's trailing edge: drag to make it wider or narrower.
struct SidebarResizeHandle: View {
    static let thickness = 8.0

    @Binding var width: Double
    @State private var dragStart: Double?

    private func set(_ value: Double) {
        width = min(max(value, MacSidebar.widths.lowerBound), MacSidebar.widths.upperBound)
    }

    var body: some View {
        Color.clear
            .frame(width: Self.thickness)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = dragStart ?? width
                        dragStart = start
                        set(start + drag.translation.width)
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .accessibilityElement()
            .accessibilityLabel("List width")
            .accessibilityValue("\(Int(width)) points")
            .accessibilityAdjustableAction { set(width + ($0 == .increment ? 20 : -20)) }
    }
}
#endif
