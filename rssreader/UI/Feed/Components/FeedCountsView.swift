import SeferBrand
import SwiftUI

struct FeedCountsView: View {
    @EnvironmentObject private var service: FreshRSSService
    /// "64 unread" in place of "65 items • 64 unread", for a header with little room.
    var short = false

    private var countLabel: String {
        let totalCount = service.displayedItems.count
        let unreadCount = service.displayedUnreadCount

        if totalCount == 0 {
            switch service.sidebarMode {
            case .new:
                return "No new items"
            case .today:
                return "No items today"
            case .archive:
                return "No archived items"
            }
        }

        if short {
            return unreadCount == 0 ? "All read" : "\(unreadCount) unread"
        }

        let itemLabel = totalCount == 1 ? "item" : "items"
        return "\(totalCount) \(itemLabel) • \(unreadCount) unread"
    }

    var body: some View {
        Text(service.isAuthenticated ? countLabel : "Not connected")
            .font(short ? BrandFont.tiny : BrandFont.small)
            .foregroundStyle(Brand.mutedForeground)
            .lineLimit(1)
            .contentTransition(.numericText())
            .softAnimation(.softFade, value: countLabel)
            .help(short ? "Unread and total articles in this list" : "")
    }

}
