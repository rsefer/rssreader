import SeferBrand
import SwiftUI

/// The list's title, which is also where you change what the list shows: New, Today or Archive, or a single feed. Nothing else
/// in the window needs the room, so the choice stays a click away without a sidebar of its own.
struct FeedScopeMenu: View {
    @EnvironmentObject private var service: FreshRSSService

    private var selectedSubscription: FeedSubscription? {
        service.subscriptions.first { $0.id == service.selectedSubscriptionID }
    }

    private func icon(for mode: SidebarMode) -> LucideIcon {
        switch mode {
        case .new: return .inbox
        case .today: return .sun
        case .archive: return .archive
        }
    }

    // A selection must not publish while a view is updating, so the writes are deferred (as the iOS picker's are).
    private func show(mode: SidebarMode) {
        Task { @MainActor in
            service.selectedSubscriptionID = nil
            service.sidebarMode = mode
        }
    }

    private func show(subscription: FeedSubscription) {
        Task { @MainActor in service.selectedSubscriptionID = subscription.id }
    }

    private var currentTitle: String {
        selectedSubscription?.title ?? service.sidebarMode.rawValue
    }

    private func isShowing(_ mode: SidebarMode) -> Binding<Bool> {
        Binding(
            get: { service.sidebarMode == mode && service.selectedSubscriptionID == nil },
            set: { _ in show(mode: mode) }
        )
    }

    private func isShowing(_ subscription: FeedSubscription) -> Binding<Bool> {
        Binding(
            get: { service.selectedSubscriptionID == subscription.id },
            set: { _ in show(subscription: subscription) }
        )
    }

    private var label: some View {
        HStack(spacing: 6) {
            Text(currentTitle)
                .font(BrandFont.listTitle)
                .foregroundStyle(Brand.foreground)
                .lineLimit(1)
            LucideIcon.chevronDown.view(size: 12)
                .foregroundStyle(Brand.subtleForeground)
        }
        .contentShape(Rectangle())
    }

    var body: some View {
        Menu {
            Section("Library") {
                ForEach(SidebarMode.allCases) { mode in
                    Toggle(isOn: isShowing(mode)) {
                        Label(mode.rawValue, lucide: icon(for: mode))
                    }
                }
            }
            if !service.subscriptions.isEmpty {
                Section("Feeds") {
                    ForEach(service.subscriptions) { subscription in
                        Toggle(subscription.title, isOn: isShowing(subscription))
                    }
                }
            }
        } label: {
            label
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .focusable(false)
        .focusEffectDisabled()
        .fixedSize()
        .help("Choose New, Today, Archive or a feed")
        .accessibilityLabel("Showing \(currentTitle)")
        .accessibilityHint("Choose New, Today, Archive or a feed")
    }
}
