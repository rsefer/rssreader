import SwiftUI

struct MarkAllAsReadButton: View {
    @EnvironmentObject private var service: FreshRSSService

    var body: some View {
        Button {
            Task { await service.markAllAsRead() }
        } label: {
            Label("Mark All as Read", lucide: .squareCheckBig)
        }
        .help(service.displayedItems.count < service.items.count ? "Mark everything shown as read" : "Mark All as Read")
        .disabled(service.displayedUnreadCount == 0 || service.isLoading || service.isUpdatingReadStatus)
    }
}
