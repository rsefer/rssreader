import SwiftUI

struct MarkAllAsUnreadButton: View {
    @EnvironmentObject private var service: FreshRSSService

    var body: some View {
        Button("Mark All as Unread", lucide: .circleDashed) {
            Task { await service.markAllAsUnread() }
        }
        .help("Mark All as Unread")
        .disabled(service.isLoading || service.isUpdatingReadStatus)
    }
}
