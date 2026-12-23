import SeferUI
import SwiftUI

struct FeedItemContextMenu: View {
    @EnvironmentObject private var service: FreshRSSService
    @State private var isHeaderVisible = false

    let item: FeedItem
    let contextItems: [FeedItem]
    let onOpen: () -> Void

    private var anyUnread: Bool {
        contextItems.contains(where: { !service.isMarkedRead($0) })
    }

    private var anyRead: Bool {
        contextItems.contains(where: { service.isMarkedRead($0) })
    }

    private var isBatch: Bool {
        contextItems.count > 1
    }

    var body: some View {
        MenuGroups {
            if isBatch {
                MenuGroup {
                    Button {
                        Task { await service.markAsRead(contextItems) }
                    } label: {
                        Label("Mark Selection as Read", lucide: .checkCheck)
                    }
                    .disabled(!anyUnread)

                    Button {
                        Task { await service.markAsUnread(contextItems) }
                    } label: {
                        Label("Mark Selection as Unread", lucide: .circleDashed)
                    }
                    .disabled(!anyRead)
                }
            } else {
                MenuGroup {
                    Button(action: onOpen) {
                        Label("Open", lucide: .fileSearch)
                    }
                }
                MenuGroup {
                    ItemActionsButtons(item: item, isHeaderVisible: $isHeaderVisible)
                }
            }
        }
    }
}
