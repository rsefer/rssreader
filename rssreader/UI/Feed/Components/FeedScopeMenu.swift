import SeferBrand
import SeferUI
import SwiftUI

/// The list's title, which is also where you change what the list shows: New, Today or Archive, or a single feed. Nothing else
/// in the window needs the room, so the choice stays a click away without a sidebar of its own.
struct FeedScopeMenu: View {
    @EnvironmentObject private var service: FreshRSSService
    var font = BrandFont.toolbarTitle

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

    private func show(selection id: String) {
        Task { @MainActor in service.selectedSubscriptionID = id }
    }

    private var currentTitle: String {
        service.selectionTitle ?? service.sidebarMode.rawValue
    }

    private func isShowing(_ mode: SidebarMode) -> Binding<Bool> {
        Binding(
            get: { service.sidebarMode == mode && service.selectedSubscriptionID == nil },
            set: { _ in show(mode: mode) }
        )
    }

    private func isShowing(selection id: String) -> Binding<Bool> {
        Binding(
            get: { service.selectedSubscriptionID == id },
            set: { _ in show(selection: id) }
        )
    }

    /// In New, a feed with nothing unread has nothing to show, so it stays out of the way (unless it is what you are looking at).
    private var visibleSubscriptions: [FeedSubscription] {
        guard service.sidebarMode == .new, service.hasUnreadCounts else { return service.subscriptions }
        return service.subscriptions.filter {
            service.unreadCount(forFeed: $0.id) > 0 || $0.id == service.selectedSubscriptionID
        }
    }

    private func feedToggle(_ subscription: FeedSubscription) -> some View {
        Toggle(isOn: isShowing(selection: subscription.id)) {
            Label(subscription.title, lucide: .newspaper)
        }
    }

    private var label: some View {
        HStack(spacing: 6) {
            Text(currentTitle)
                .font(font)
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
            let groups = FeedSubscription.grouped(visibleSubscriptions)
            ForEach(groups.categories) { category in
                Menu(category.label) {
                    MenuGroups {
                        MenuGroup {
                            Toggle(isOn: isShowing(selection: category.id)) {
                                Label("All in \(category.label)", lucide: .inbox)
                            }
                        }
                        MenuGroup {
                            ForEach(category.feeds) { feedToggle($0) }
                        }
                    }
                }
            }
            if !groups.uncategorized.isEmpty {
                Section(groups.categories.isEmpty ? "Feeds" : "Other Feeds") {
                    ForEach(groups.uncategorized) { feedToggle($0) }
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
        .help("Choose New, Today, Archive, a folder or a feed")
        .accessibilityLabel("Showing \(currentTitle)")
        .accessibilityHint("Choose New, Today, Archive, a folder or a feed")
    }
}
