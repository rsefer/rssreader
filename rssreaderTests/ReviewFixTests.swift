import Foundation
import Testing
@testable import SDC_RSS

@MainActor
struct SkippedLimitTests {
    private func id(_ number: Int) -> String {
        GReaderItemIDsResponse.itemID(forRef: String(number))
    }

    @Test func theOldestSkippedIDsGoWhenTheListIsFull() {
        let remote = Set((1...SkippedItems.limit).map(id))
        let newest = id(SkippedItems.limit + 1)

        let synced = SkippedItems.synchronizedIDs(remoteIDs: remote, localIDs: [], pendingChanges: [newest: true], isInitialSync: false)

        #expect(synced.count == SkippedItems.limit)
        #expect(synced.contains(newest))
        #expect(!synced.contains(id(1)))
        #expect(synced.contains(id(2)))
    }

    @Test func aListWithinTheLimitKeepsEveryID() {
        let remote = Set((1...SkippedItems.limit).map(id))

        #expect(SkippedItems.synchronizedIDs(remoteIDs: remote, localIDs: [], pendingChanges: [:], isInitialSync: true) == remote)
    }

    @Test func markingPastTheLimitDropsTheOldestLocally() {
        var items = SkippedItems(accounts: ["account": (1...SkippedItems.limit).map(id)])

        items.insert(id(SkippedItems.limit + 1), account: "account")

        #expect(items.accounts["account"]?.count == SkippedItems.limit)
        #expect(!items.contains(id(1), account: "account"))
    }
}

@MainActor
struct KarakeepKeyTests {
    private func defaults(server: String?) -> UserDefaults {
        let defaults = UserDefaults(suiteName: "karakeep-tests-\(UUID().uuidString)")!
        defaults.set(server, forKey: "rssreader_karakeep_server")
        return defaults
    }

    @Test func aKeyFromICloudKeychainIsCopiedToThisDeviceAndLeftThere() throws {
        let keys = InMemoryAPIKeyStore(shared: "old-key")
        let service = KarakeepService(defaults: defaults(server: "https://keep.example.com"), keys: keys)

        #expect(keys.local == "old-key")
        #expect(try service.loadAPIKey() == "old-key")

        try service.disconnect()

        #expect(keys.local == nil)
        #expect(keys.shared == "old-key", "Other devices may still use it")
        #expect(try service.loadAPIKey() == "")
    }

    @Test func savingKeepsTheKeyOnThisDevice() throws {
        let keys = InMemoryAPIKeyStore(shared: "old-key")
        let service = KarakeepService(defaults: defaults(server: nil), keys: keys)

        try service.configure(server: "https://keep.example.com", apiKey: "new-key")

        #expect(keys.local == "new-key")
        #expect(keys.shared == "old-key")
        #expect(try service.loadAPIKey() == "new-key")
    }
}

struct LinkPolicyTests {
    private func action(_ link: String, on page: String? = "https://news.example/story") -> EmbeddedWebNavigationPolicy.LinkAction {
        EmbeddedWebNavigationPolicy.action(for: URL(string: link)!, on: page.flatMap(URL.init(string:)))
    }

    @Test func onlyWebAndMailLinksLeaveTheApp() {
        #expect(action("https://other.example/x") == .openExternally)
        #expect(action("mailto:editor@news.example") == .openExternally)
        #expect(action("smb://server/share") == .block)
        #expect(action("shortcuts://run-shortcut?name=x") == .block)
        #expect(action("file:///etc/hosts") == .block)
    }

    @Test func footnotesStayOnThePage() {
        #expect(action("https://news.example/story#note-1") == .embed)
        #expect(action("https://news.example/other#note-1") == .openExternally)
        #expect(action("https://news.example/story") == .openExternally)
    }

    @Test func feedLinksWithOtherSchemesAreDropped() throws {
        let json = #"{"id":"a","canonical":[{"href":"smb://server/share"}]}"#
        let item = try JSONDecoder().decode(GReaderItem.self, from: Data(json.utf8))

        #expect(FeedItemMapper().makeFeedItem(from: item)?.url == nil)
    }
}

@MainActor
struct PreviewServiceTests {
    @Test func previewsUseThrowawayStorage() {
        let service = AppBootstrap.makePreviewService()

        #expect(service.passwordStore is InMemoryPasswordStore)
        #expect(service.store.cloud == nil)
        #expect(service.store.defaults !== UserDefaults.standard)
        #expect(!service.isConfigured)
    }
}
