import SwiftUI

@MainActor
enum AppBootstrap {
    static func configure() {
        // Keep remote image caching lightweight: memory-only, no persistent disk cache.
        URLCache.shared = URLCache(memoryCapacity: 24 * 1024 * 1024, diskCapacity: 0, diskPath: nil)
    }

    /// True when the app is only a host process for the unit-test bundle.
    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// True when launched with `-demo-data` (or `RSSREADER_DEMO=1`): the app runs against a bundled
    /// snapshot of public headlines instead of a FreshRSS account. Used for screenshots.
    static var isDemoMode: Bool {
        ProcessInfo.processInfo.arguments.contains("-demo-data")
            || ProcessInfo.processInfo.environment["RSSREADER_DEMO"] == "1"
    }

    static func makeService() -> FreshRSSService {
        if isDemoMode, let service = makeDemoService() {
            return service
        }
        if isRunningTests {
            // An unsigned test host has no CloudKit or Keychain entitlements.
            return FreshRSSService(store: .ephemeral(), passwordStore: InMemoryPasswordStore(), skippedItemsSync: NoOpSkippedItemsSync())
        }
        return FreshRSSService()
    }

    /// Isolated from the user's saved settings, Keychain, and iCloud; nothing is written back.
    private static func makeDemoService() -> FreshRSSService? {
        guard let snapshot = DemoFeedSnapshot.loadBundled() else { return nil }
        let server = DemoFeedServer(snapshot: snapshot)
        let service = FreshRSSService(
            store: .ephemeral(),
            transport: server,
            makeFreshTransport: { server },
            passwordStore: InMemoryPasswordStore(password: "demo"),
            skippedItemsSync: NoOpSkippedItemsSync()
        )
        service.serverURL = "https://reader.example.com"
        service.username = "demo"
        return service
    }

    static func makePreviewService(itemCount: Int = 10) -> FreshRSSService {
        let service = FreshRSSService()

        // Clear credentials so isConfigured returns false and no real network
        // calls are made when the preview canvas initialises the view hierarchy.
        service.serverURL = ""
        service.username = ""
        service.password = ""

        service.subscriptions = PreviewSampleData.subscriptions
        service.items = PreviewSampleData.items(count: itemCount)
        service.sidebarMode = .new
        service.isAuthenticated = true
        service.errorMessage = nil
        service.selectedSubscriptionID = nil

        return service
    }
}
