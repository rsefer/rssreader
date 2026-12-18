import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Launch arguments that put the demo app on a specific screen, so `scripts/screenshots.sh` can
/// capture it without driving the UI. Only honored in demo mode.
///
///     -demo-screen feed|web   feed list only (default), or open an article on its web tab
///     -demo-item <n>                 index of the article to open (default 0)
///     -demo-appearance light|dark    force the color scheme
enum DemoScreenshotConfig {
    enum Screen: String {
        case feed, web

        var detailTab: DetailTab? {
            switch self {
            case .feed: return nil
            case .web: return .web
            }
        }
    }

    private static func value(after flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    static var screen: Screen {
        guard AppBootstrap.isDemoMode, let raw = value(after: "-demo-screen") else { return .feed }
        return Screen(rawValue: raw) ?? .feed
    }

    private static var itemSelector: String {
        value(after: "-demo-item") ?? "0"
    }

    /// `-demo-info`: show the article's info pane when it opens.
    static var showsInfo: Bool {
        AppBootstrap.isDemoMode && ProcessInfo.processInfo.arguments.contains("-demo-info")
    }

    /// `-demo-settings`: open Settings on launch, for capturing it.
    static var opensSettings: Bool {
        AppBootstrap.isDemoMode && ProcessInfo.processInfo.arguments.contains("-demo-settings")
    }

    static var colorScheme: ColorScheme? {
        guard AppBootstrap.isDemoMode else { return nil }
        switch value(after: "-demo-appearance") {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    /// The article to open once the feed has loaded, or nil to stay on the list.
    static func itemID(in items: [FeedItem]) -> String? {
        guard screen != .feed else { return nil }
        if let index = Int(itemSelector) {
            return items.indices.contains(index) ? items[index].id : nil
        }
        return items.first { $0.url?.host?.contains(itemSelector) == true }?.id
    }

    /// WebKit stops painting occluded windows, and macOS won't let a background launch take focus,
    /// so float the Mac window above everything for capture.
    @MainActor
    static func bringToFrontIfNeeded() {
        #if os(macOS)
        guard AppBootstrap.isDemoMode else { return }
        for window in NSApp.windows {
            window.level = .floating
            window.orderFrontRegardless()
        }
        #endif
    }
}
