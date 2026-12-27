import SeferUI
import SwiftUI

#if os(macOS)
struct AppCommands: Commands {
    let service: FreshRSSService

    var body: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .sidebar) { SidebarCommand() }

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
                    SearchArticlesCommand()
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

/// View → Hide Sidebar, ⌘B.
private struct SidebarCommand: View {
    @AppStorage(MacSidebar.hiddenKey) private var hidden = false

    var body: some View {
        Button(hidden ? "Show Sidebar" : "Hide Sidebar", lucide: .panelLeft) { hidden.toggle() }
            .keyboardShortcut("b", modifiers: .command)
    }
}

/// ⌘K: the search field is in the list, so a collapsed list comes back first.
private struct SearchArticlesCommand: View {
    @AppStorage(MacSidebar.hiddenKey) private var hidden = false

    var body: some View {
        Button("Search Articles", lucide: .search) {
            let wasHidden = hidden
            hidden = false
            Task { @MainActor in
                if wasHidden { try? await Task.sleep(for: .milliseconds(100)) }
                NotificationCenter.default.post(name: .focusFeedSearch, object: nil)
            }
        }
        .keyboardShortcut("k", modifiers: .command)
    }
}
#endif
