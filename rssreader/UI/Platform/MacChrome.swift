#if os(macOS)
import SeferBrand
import SeferUI
import SwiftUI

enum MacSidebar {
    static let hiddenKey = "sidebarHidden"
    static let widthKey = "listWidth"
    static let widths = 320.0...560.0
    static let defaultWidth = 400.0
}

/// The brand's `PageHeader` at the top of the article's sheet, in place of the window's toolbar. With the list collapsed it also
/// holds the button that brings it back and the list's own actions.
struct MacHeader<Leading: View, Centre: View, Trailing: View>: View {
    let openSettings: () -> Void
    @ViewBuilder var leading: Leading
    @ViewBuilder var centre: Centre
    @ViewBuilder var trailing: Trailing

    @AppStorage(MacSidebar.hiddenKey) private var sidebarHidden = false
    @EnvironmentObject private var service: FreshRSSService

    var body: some View {
        PageHeader(showSidebar: sidebarHidden ? { sidebarHidden = false } : nil) {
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
