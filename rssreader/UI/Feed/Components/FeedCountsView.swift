import SeferBrand
import SwiftUI

struct FeedCountsView: View {
    @EnvironmentObject private var service: FreshRSSService
    private var countLabel: String {
        let totalCount = service.displayedItems.count
        let unreadCount = service.displayedUnreadCount

        if totalCount == 0 {
            return service.sidebarMode.emptyLabel
        }

        return unreadCount == 0 ? "All read" : "\(unreadCount) unread"
    }

    var body: some View {
        Text(service.isAuthenticated ? countLabel : "Not connected")
            .font(BrandFont.tiny)
            .foregroundStyle(Brand.mutedForeground)
            .lineLimit(1)
            .contentTransition(.numericText())
            .softAnimation(.softFade, value: countLabel)
            .help("Unread and total articles in this list")
    }

}
