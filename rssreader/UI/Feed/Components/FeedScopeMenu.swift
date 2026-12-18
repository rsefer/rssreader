#if os(macOS)
import SwiftUI

/// The list's title, which is also where you change what the list shows: New, Today or Archive, or a single feed. Nothing else
/// in the window needs the room, so the choice stays a click away without a sidebar of its own.
struct FeedScopeMenu: View {
	@EnvironmentObject private var service: FreshRSSService

	private var selectedSubscription: FeedSubscription? {
		service.subscriptions.first { $0.id == service.selectedSubscriptionID }
	}

	private func icon(for mode: SidebarMode) -> String {
		switch mode {
		case .new: return "tray"
		case .today: return "sun.max"
		case .archive: return "archivebox"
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

	var body: some View {
		Menu {
			Section("Library") {
				ForEach(SidebarMode.allCases) { mode in
					Toggle(isOn: Binding(
						get: { service.sidebarMode == mode && service.selectedSubscriptionID == nil },
						set: { _ in show(mode: mode) }
					)) {
						Label(mode.rawValue, systemImage: icon(for: mode))
					}
				}
			}
			if !service.subscriptions.isEmpty {
				Section("Feeds") {
					ForEach(service.subscriptions) { subscription in
						Toggle(subscription.title, isOn: Binding(
							get: { service.selectedSubscriptionID == subscription.id },
							set: { _ in show(subscription: subscription) }
						))
					}
				}
			}
		} label: {
			HStack(spacing: 6) {
				Text(selectedSubscription?.title ?? service.sidebarMode.rawValue)
					.font(Theme.title)
					.tracking(-0.5)
					.foregroundStyle(Theme.primary)
					.lineLimit(1)
				Image(systemName: "chevron.down")
					.font(.system(size: 11, weight: .semibold))
					.foregroundStyle(Theme.tertiary)
			}
			.contentShape(Rectangle())
		}
		.menuStyle(.button)
		.buttonStyle(.plain)
		.menuIndicator(.hidden)
		.fixedSize()
		.help("Choose New, Today, Archive or a feed")
		.accessibilityLabel("Showing \(selectedSubscription?.title ?? service.sidebarMode.rawValue)")
		.accessibilityHint("Choose New, Today, Archive or a feed")
	}
}
#endif
