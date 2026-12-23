import SeferUI
import SwiftUI

#if os(macOS)
struct AppCommands: Commands {
    let service: FreshRSSService

    var body: some Commands {
        CommandGroup(replacing: .newItem) {}

        CommandMenu("Feeds") {
            MenuGroups {
                MenuGroup {
                    SyncButton()
                        .environmentObject(service)
                    MarkAllAsReadButton()
                        .environmentObject(service)
                    MarkAllAsUnreadButton()
                        .environmentObject(service)
                }
                MenuGroup {
                    PreviousNextItemButtons()
                }
                MenuGroup {
                    Button("Search Articles", lucide: .search) {
                        NotificationCenter.default.post(name: .focusFeedSearch, object: nil)
                    }
                    .keyboardShortcut("k", modifiers: .command)
                }
                MenuGroup {
                    Button("New", lucide: .inbox) {
                        service.sidebarMode = .new
                    }
                    .keyboardShortcut("1", modifiers: .command)

                    Button("Today", lucide: .sun) {
                        service.sidebarMode = .today
                    }
                    .keyboardShortcut("2", modifiers: .command)

                    Button("Archive", lucide: .archive) {
                        service.sidebarMode = .archive
                    }
                    .keyboardShortcut("3", modifiers: .command)
                }
            }
        }
    }
}
#endif
