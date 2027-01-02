import Foundation
import Testing
@testable import SDC_RSS

/// Builds a service wired to a fake server, an isolated defaults suite, and in-memory secrets.
@MainActor
private struct Fixture {
    nonisolated static let items = """
        {"items":[
          {"id":"item-1","title":"First","published":1700000300,"canonical":[{"href":"https://news.example/1"}],"origin":{"title":"Example"}},
          {"id":"item-2","title":"Second","published":1700000200,"canonical":[{"href":"https://news.example/2"}],"origin":{"title":"Example"}}
        ]}
        """

    nonisolated static let twoFeeds = """
        {"items":[
          {"id":"item-1","title":"First","published":1700000300,"canonical":[{"href":"https://news.example/1"}],"origin":{"title":"One","streamId":"feed/1"}},
          {"id":"item-2","title":"Second","published":1700000200,"canonical":[{"href":"https://news.example/2"}],"origin":{"title":"Two","streamId":"feed/2"}}
        ]}
        """

    let service: FreshRSSService
    let transport: FakeTransport
    let store: FreshRSSStore
    let passwords: InMemoryPasswordStore
    private let suiteName: String

    init(
        serverURL: String = "https://rss.example.com",
        username: String = "reader",
        password: String? = "secret",
        suiteName: String = "rssreader-tests-\(UUID().uuidString)",
        editTagStatus: @escaping @Sendable () -> Int = { 200 },
        loginStatus: Int = 200,
        streamStatus: @escaping @Sendable () -> Int = { 200 },
        streamBody: String = Fixture.items,
        unreadIDs: @escaping @Sendable () -> [String]? = { nil },
        cache: FeedCache = .disabled
    ) {
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(serverURL, forKey: FreshRSSStore.Key.serverURL)
        defaults.set(username, forKey: FreshRSSStore.Key.username)
        self.suiteName = suiteName
        store = FreshRSSStore(defaults: defaults, cloud: nil, cache: cache)
        passwords = InMemoryPasswordStore(password: password)
        transport = FakeTransport { request in
            let path = request.url?.path ?? ""
            switch path {
            case let path where path.hasSuffix("/accounts/ClientLogin"):
                return (loginStatus, Data("Auth=tok\n"))
            case let path where path.hasSuffix("/subscription/list"):
                return (
                    200,
                    Data(
                        #"{"subscriptions":[{"id":"feed/1","title":"b feed","categories":[{"id":"user/-/label/Tech","label":"Tech"}]},{"id":"feed/2","title":"A feed"}]}"#
                    )
                )
            case let path where path.hasSuffix("/unread-count"):
                return (200, Data(#"{"max":1000,"unreadcounts":[{"id":"feed/1","count":3},{"id":"feed/2","count":1},{"id":"user/-/label/Tech","count":3}]}"#))
            case let path where path.hasSuffix("/stream/items/ids"):
                // `unreadIDs` answers the question of what is unread; `nil` leaves it at everything.
                if request.url?.query?.contains("xt=") == true, let unread = unreadIDs()
                {
                    let refs = unread.map { GReaderItemIDsResponse.Ref(id: $0) }
                    return (200, try! JSONEncoder().encode(GReaderItemIDsResponse(itemRefs: refs, continuation: nil)))
                }
                return (streamStatus(), Fixture.ids(in: streamBody, request: request))
            case let path where path.hasSuffix("/stream/items/contents"):
                return (200, Fixture.contents(of: streamBody, request: request))
            case let path where path.hasSuffix("/api/0/token"):
                return (200, Data("action-token"))
            case let path where path.hasSuffix("/edit-tag"):
                return (editTagStatus(), Data("OK"))
            default:
                return (404, Data())
            }
        }
        service = FreshRSSService(
            store: store,
            transport: transport,
            makeFreshTransport: { [transport] in transport },
            passwordStore: passwords,
            skippedItemsSync: NoOpSkippedItemsSync()
        )
    }

    private nonisolated static func ids(in body: String, request: URLRequest) -> Data {
        let stream = try! JSONDecoder().decode(GReaderStreamResponse.self, from: Data(body))
        let refs = stream.items.map { GReaderItemIDsResponse.Ref(id: $0.id) }
        return try! JSONEncoder().encode(GReaderItemIDsResponse(itemRefs: refs, continuation: stream.continuation))
    }

    private nonisolated static func contents(of body: String, request: URLRequest) -> Data {
        let stream = try! JSONDecoder().decode(GReaderStreamResponse.self, from: Data(body))
        let asked = Set(String(decoding: request.httpBody ?? Data(), as: UTF8.self).split(separator: "&").map { String($0.dropFirst(2)) })
        return try! JSONEncoder().encode(GReaderStreamResponse(items: stream.items.filter { asked.contains($0.id) }, continuation: nil))
    }

    func requests(to suffix: String) -> [URLRequest] {
        transport.requests.filter { $0.url?.path.hasSuffix(suffix) == true }
    }

    /// The stream (feed, folder or everything) the last list of IDs was asked for.
    var lastStream: String? {
        requests(to: "/stream/items/ids").last
            .flatMap { URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "s" }?.value }
    }

    /// A second service over the same storage, as after relaunching the app.
    func relaunch() -> FreshRSSService {
        FreshRSSService(
            store: store,
            transport: transport,
            passwordStore: passwords,
            skippedItemsSync: NoOpSkippedItemsSync()
        )
    }

    func tearDown() {
        store.defaults.removePersistentDomain(forName: suiteName)
    }
}

@MainActor
struct FreshRSSServiceTests {
    @Test func loadsSavedConnectionDetailsAtLaunch() {
        let fixture = Fixture()
        defer { fixture.tearDown() }

        #expect(fixture.service.serverURL == "https://rss.example.com")
        #expect(fixture.service.username == "reader")
        #expect(fixture.service.password == "secret")
        #expect(fixture.service.isConfigured)
    }

    @Test func authenticatingLoadsSubscriptionsAndUnreadItems() async {
        let fixture = Fixture()
        defer { fixture.tearDown() }

        await fixture.service.authenticate()

        #expect(fixture.service.isAuthenticated)
        #expect(fixture.service.errorMessage == nil)
        #expect(fixture.service.subscriptions.map(\.title) == ["A feed", "b feed"])
        #expect(fixture.service.items.map(\.id) == ["item-1", "item-2"])
        #expect(fixture.service.unreadCount == 2)
        #expect(fixture.service.lastSyncDate != nil)
    }

    @Test func choosingAModeClearsTheChosenFeed() {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        fixture.service.selectedSubscriptionID = "feed/1"

        fixture.service.show(.today)

        #expect(fixture.service.selectedSubscriptionID == nil)
        #expect(fixture.service.sidebarMode == .today)
    }

    @Test func rejectedCredentialsShowAnAuthenticationError() async {
        let fixture = Fixture(loginStatus: 403)
        defer { fixture.tearDown() }

        await fixture.service.authenticate()

        #expect(!fixture.service.isAuthenticated)
        #expect(fixture.service.errorMessage == FreshRSSError.authenticationFailed.errorDescription)
        #expect(fixture.service.items.isEmpty)
    }

    @Test func cleartextInternetServersExplainWhyTheyFail() async {
        let fixture = Fixture(serverURL: "http://rss.example.com")
        defer { fixture.tearDown() }

        await fixture.service.authenticate()

        #expect(!fixture.service.isAuthenticated)
        #expect(fixture.service.errorMessage?.contains("https://") == true)
        #expect(fixture.transport.requests.isEmpty)
    }

    @Test func unconfiguredServiceAsksForSettings() async {
        let fixture = Fixture(serverURL: "", password: nil)
        defer { fixture.tearDown() }

        await fixture.service.authenticate()

        #expect(fixture.service.errorMessage == FreshRSSError.notConfigured.errorDescription)
    }

    // MARK: Syncing

    @Test func overlappingSyncsShareOneRequest() async {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        let streamRequests = { fixture.requests(to: "/stream/items/ids").count }
        let before = streamRequests()

        async let first: Void = fixture.service.syncCurrentMode()
        async let second: Void = fixture.service.syncCurrentMode()
        _ = await (first, second)

        #expect(streamRequests() == before + 1)
        #expect(!fixture.service.isLoading)
    }

    @Test func aServerThatRepeatsItsContinuationDoesNotPageForever() async {
        let body = #"{"items":[{"id":"item-1","title":"First","published":1700000300,"canonical":[{"href":"https://news.example/1"}],"origin":{"title":"Example"}}],"continuation":"same"}"#
        let fixture = Fixture(streamBody: body)
        defer { fixture.tearDown() }

        await fixture.service.authenticate()

        #expect(fixture.requests(to: "/stream/items/ids").count == 2)
        #expect(fixture.service.items.map(\.id) == ["item-1"])
        #expect(!fixture.service.isLoading)
    }

    @Test func aSecondSyncDownloadsOnlyNewArticles() async {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        await fixture.service.authenticate()

        await fixture.service.syncCurrentMode()

        #expect(fixture.requests(to: "/stream/items/ids").count == 2)
        #expect(fixture.requests(to: "/stream/items/contents").count == 1)
        #expect(fixture.service.items.map(\.id) == ["item-1", "item-2"])
    }

    @Test func theServersReadStateAppliesToArticlesAlreadyHeld() async {
        let calls = CallCounter()
        // Signing in lists unread; then Archive lists everything and then what is unread: here, only the second article.
        let fixture = Fixture(unreadIDs: { calls.next() == 2 ? ["item-2"] : nil })
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        fixture.service.sidebarMode = .archive

        await fixture.service.syncCurrentMode()

        #expect(fixture.service.items.map(\.isRead) == [true, false])
        #expect(fixture.requests(to: "/stream/items/contents").count == 1)

        fixture.service.sidebarMode = .new
        await fixture.service.syncCurrentMode()
        #expect(fixture.service.items.map(\.isRead) == [false, false])
    }

    @Test func theFeedListIsAskedForOnlyWhenRefreshedByHand() async {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        await fixture.service.authenticate()

        await fixture.service.syncCurrentMode()
        #expect(fixture.requests(to: "/subscription/list").count == 1)
        #expect(fixture.requests(to: "/unread-count").count == 2)

        #expect(fixture.requests(to: "/stream/items/contents").count == 1)

        await fixture.service.syncCurrentMode(byHand: true)
        #expect(fixture.requests(to: "/subscription/list").count == 2)
        #expect(fixture.requests(to: "/stream/items/contents").count == 2, "A refresh by hand downloads held articles again")
    }

    // MARK: Read state

    @Test func markingReadSyncsToTheServer() async throws {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        let item = try #require(fixture.service.items.first)

        await fixture.service.markAsRead(item)

        #expect(fixture.service.isMarkedRead(item))
        #expect(fixture.service.pendingReadChanges.isEmpty)
        let editBody = fixture.transport.requests
            .first { $0.url?.path.hasSuffix("/edit-tag") == true }
            .flatMap { $0.httpBody.flatMap { String(data: $0, encoding: .utf8) } }
        #expect(editBody == "i=item-1&a=user%2F-%2Fstate%2Fcom.google%2Fread&T=action-token")
    }

    @Test func readUpdatesMadeDuringAnUpdateAreNotDropped() async throws {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        let first = try #require(fixture.service.items.first)
        let second = try #require(fixture.service.items.last)

        async let firstUpdate: Void = fixture.service.markAsRead(first)
        async let secondUpdate: Void = fixture.service.markAsRead(second)
        _ = await (firstUpdate, secondUpdate)

        let editRequests = fixture.transport.requests.filter { $0.url?.path.hasSuffix("/edit-tag") == true }
        #expect(editRequests.count == 2)
        #expect(fixture.service.pendingReadChanges.isEmpty)
        #expect(!fixture.service.isUpdatingReadStatus)
    }

    @Test func aReadUpdateReversedWhileQueuedKeepsTheLaterChange() async throws {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        let item = try #require(fixture.service.items.first)

        async let read: Void = fixture.service.markAsRead(item)
        async let unread: Void = fixture.service.markAsUnread(item)
        _ = await (read, unread)

        #expect(!fixture.service.isMarkedRead(item))
        #expect(fixture.service.pendingReadChanges.isEmpty)
    }

    @Test func failedReadUpdatesStayQueuedAcrossRelaunch() async throws {
        let fixture = Fixture(editTagStatus: { 500 })
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        let item = try #require(fixture.service.items.first)

        await fixture.service.markAsRead(item)

        #expect(fixture.service.pendingReadChanges == [item.id: true])
        #expect(fixture.service.isMarkedRead(item), "Optimistic state should survive a failed upload")
        #expect(fixture.service.errorMessage?.contains("waiting to sync") == true)

        let relaunched = fixture.relaunch()
        #expect(relaunched.pendingReadChanges == [item.id: true])
    }

    @Test func switchingAccountsClearsQueuedChanges() async throws {
        let fixture = Fixture(editTagStatus: { 500 })
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        await fixture.service.markAsRead(try #require(fixture.service.items.first))
        #expect(!fixture.service.pendingReadChanges.isEmpty)

        fixture.service.username = "someone-else"

        #expect(fixture.service.pendingReadChanges.isEmpty)
        #expect(fixture.service.lastSyncDate == nil)
    }

    @Test func markAllAsReadOnlyTouchesWhatTheListShows() async throws {
        let fixture = Fixture(streamBody: Fixture.twoFeeds)
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        fixture.service.selectedSubscriptionID = "feed/1"

        await fixture.service.markAllAsRead()

        let bodies = fixture.transport.requests
            .filter { $0.url?.path.hasSuffix("/edit-tag") == true }
            .compactMap { $0.httpBody.flatMap { String(data: $0, encoding: .utf8) } }
        #expect(bodies.count == 1)
        #expect(bodies.first?.contains("i=item-1") == true)
        #expect(bodies.first?.contains("item-2") == false)
        #expect(fixture.service.readUndo?.itemIDs == ["item-1"])
    }

    @Test func markAllAsReadFollowsTheSearch() async throws {
        let fixture = Fixture(streamBody: Fixture.twoFeeds)
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        fixture.service.searchText = "second"

        await fixture.service.markAllAsRead()

        #expect(fixture.service.readUndo?.itemIDs == ["item-2"])
    }

    @Test func undoingMarkAllAsReadMarksThoseArticlesUnreadOnTheServer() async throws {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        await fixture.service.markAllAsRead()
        #expect(fixture.service.readUndo != nil)

        await fixture.service.undoMarkAll()

        let bodies = fixture.transport.requests
            .filter { $0.url?.path.hasSuffix("/edit-tag") == true }
            .compactMap { $0.httpBody.flatMap { String(data: $0, encoding: .utf8) } }
        #expect(bodies.count == 2)
        #expect(bodies.last?.contains("r=user%2F-%2Fstate%2Fcom.google%2Fread") == true)
        #expect(fixture.service.readUndo == nil)
        #expect(fixture.service.pendingReadChanges.isEmpty)
    }

    // MARK: Session

    @Test func aRejectedTokenSignsInAgainOnce() async {
        let calls = CallCounter()
        let fixture = Fixture(streamStatus: { calls.next() == 1 ? 401 : 200 })
        defer { fixture.tearDown() }

        await fixture.service.authenticate()

        let logins = fixture.transport.requests.filter { $0.url?.path.hasSuffix("/accounts/ClientLogin") == true }
        #expect(logins.count == 2)
        #expect(fixture.service.items.count == 2)
        #expect(fixture.service.syncErrorMessage == nil)
    }

    @Test func switchingAccountsEndsTheOldSession() async {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        #expect(fixture.service.isAuthenticated)
        #expect(!fixture.service.items.isEmpty)

        fixture.service.serverURL = "https://other.example.com"

        #expect(!fixture.service.isAuthenticated)
        #expect(fixture.service.items.isEmpty)
        #expect(fixture.service.subscriptions.isEmpty)
    }

    // MARK: Skipped items

    @Test func skippedItemsPersistAndQueueForCloudSync() async throws {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        let item = try #require(fixture.service.items.first)

        fixture.service.markSkipped(item)

        #expect(fixture.service.isSkipped(item))
        #expect(!fixture.store.pendingSkippedChanges.isEmpty, "Changes stay queued while CloudKit is unavailable")
        #expect(fixture.relaunch().isSkipped(item))
    }

    // MARK: Auto refresh

    @Test func autoRefreshWaitsForTheConfiguredInterval() async {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        #expect(fixture.service.shouldAutoSync(), "Never synced yet")

        await fixture.service.authenticate()
        let syncedAt = fixture.service.lastSyncDate ?? .now

        #expect(fixture.service.lastSyncDate != nil)
        #expect(fixture.service.shouldAutoSync(now: Date()) == false)
        #expect(fixture.service.shouldAutoSync(now: syncedAt.addingTimeInterval(16 * 60)))
    }

    @Test func returningToTheAppRefreshesAfterAFewMinutesEvenWithALongInterval() async {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        fixture.service.autoRefreshIntervalMinutes = 60
        await fixture.service.authenticate()
        let syncedAt = fixture.service.lastSyncDate ?? .now

        #expect(fixture.service.shouldSyncOnForeground(now: syncedAt.addingTimeInterval(60)) == false)
        #expect(fixture.service.shouldSyncOnForeground(now: syncedAt.addingTimeInterval(6 * 60)))
        #expect(fixture.service.shouldAutoSync(now: syncedAt.addingTimeInterval(6 * 60)) == false)

        fixture.service.autoRefreshEnabled = false
        #expect(fixture.service.shouldSyncOnForeground(now: syncedAt.addingTimeInterval(6 * 60)) == false)
    }

    // MARK: Folders and unread counts

    @Test func syncingLoadsFoldersAndUnreadCounts() async {
        let fixture = Fixture()
        defer { fixture.tearDown() }

        await fixture.service.authenticate()

        #expect(fixture.service.subscriptions.first { $0.id == "feed/1" }?.categoryLabel == "Tech")
        #expect(fixture.service.unreadCount(forFeed: "feed/1") == 3)
        let grouping = FeedSubscription.grouped(fixture.service.subscriptions)
        #expect(grouping.categories.map(\.label) == ["Tech"])
        #expect(grouping.uncategorized.map(\.id) == ["feed/2"])
    }

    @Test func choosingAFolderShowsEveryFeedInIt() async {
        let fixture = Fixture(streamBody: Fixture.twoFeeds)
        defer { fixture.tearDown() }
        await fixture.service.authenticate()

        fixture.service.selectedSubscriptionID = "user/-/label/Tech"

        #expect(fixture.service.displayedItems.map(\.id) == ["item-1"])
        #expect(fixture.service.selectionTitle == "Tech")
    }

    @Test func choosingAFeedAsksTheServerForThatFeed() async {
        let fixture = Fixture(streamBody: Fixture.twoFeeds)
        defer { fixture.tearDown() }
        await fixture.service.authenticate()

        fixture.service.selectedSubscriptionID = "feed/2"
        await fixture.service.syncCurrentMode()

        #expect(fixture.lastStream == "feed/2")

        fixture.service.selectedSubscriptionID = "user/-/label/Tech"
        await fixture.service.syncCurrentMode()
        #expect(fixture.lastStream == "user/-/label/Tech")
    }

    @Test func aBackgroundRefreshSyncsEverythingEvenWithAFeedChosen() async {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        fixture.service.selectedSubscriptionID = "feed/2"

        await fixture.service.refreshInBackground()

        #expect(fixture.lastStream == "user/-/state/com.google/reading-list")
    }

    // MARK: Offline cache

    @Test func relaunchingWithoutAConnectionShowsTheLastSync() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("feed-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = Fixture(cache: FeedCache(directory: directory))
        defer { fixture.tearDown() }
        await fixture.service.authenticate()

        let relaunched = fixture.relaunch()
        for _ in 0..<100 where relaunched.items.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(relaunched.items.map(\.id) == ["item-1", "item-2"])
        #expect(relaunched.subscriptions.map(\.title) == ["A feed", "b feed"])
        #expect(relaunched.unreadCount(forFeed: "feed/1") == 3)
    }

    @Test func whatWasReadIsRememberedInTheCache() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("feed-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = Fixture(cache: FeedCache(directory: directory))
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        let first = try #require(fixture.service.items.first)

        await fixture.service.markAsRead(first)
        try await Task.sleep(for: .seconds(2.5))

        let account = SkippedItems.accountKey(serverURL: fixture.service.normalizedServerURL, username: "reader")
        let cached = try #require(FeedCache(directory: directory).loadItems(mode: .new, account: account))
        #expect(cached.first { $0.id == first.id }?.isRead == true)
    }

    // MARK: Keychain

    @Test func keychainWriteFailuresAreShownToTheUser() {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        fixture.passwords.saveError = KeychainHelper.KeychainError.saveFailed(-34018)

        fixture.service.password = "new-secret"

        #expect(fixture.service.errorMessage?.contains("Keychain") == true)
    }

    @Test func keychainReadFailuresAreShownToTheUser() {
        let passwords = InMemoryPasswordStore(password: "secret")
        passwords.loadError = KeychainHelper.KeychainError.retrieveFailed(-25308)
        let service = FreshRSSService(
            store: FreshRSSStore(defaults: UserDefaults(suiteName: "rssreader-tests-\(UUID().uuidString)")!, cloud: nil),
            passwordStore: passwords,
            skippedItemsSync: NoOpSkippedItemsSync()
        )

        #expect(service.errorMessage?.contains("Keychain") == true)
        #expect(service.password.isEmpty)
    }

    @Test func successfulPasswordChangesAreStored() {
        let fixture = Fixture()
        defer { fixture.tearDown() }

        fixture.service.password = "rotated"

        #expect(fixture.passwords.password == "rotated")
        #expect(fixture.service.errorMessage == nil)
    }
}

/// Changes what the fake server does part way through a test.
private nonisolated final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool

    init(_ value: Bool) { self.value = value }

    var isOn: Bool {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

/// Read state and saved credentials must survive syncs, failures and a closing Settings window.
@MainActor
struct FreshRSSSyncReconciliationTests {
    @Test func aReadMadeOfflineIsSentByTheNextSync() async throws {
        let isOffline = Flag(true)
        let fixture = Fixture(editTagStatus: { isOffline.isOn ? 503 : 200 })
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        let item = try #require(fixture.service.items.first)
        await fixture.service.markAsRead(item)
        #expect(fixture.service.pendingReadChanges == [item.id: true])
        let attempts = fixture.requests(to: "/edit-tag").count

        isOffline.isOn = false
        await fixture.service.syncCurrentMode()

        #expect(fixture.requests(to: "/edit-tag").count == attempts + 1)
        #expect(fixture.service.pendingReadChanges.isEmpty)
    }

    @Test func aSyncKeepsTheSelectedArticleTheServerNoLongerLists() async throws {
        let onlySecondIsUnread = Flag(false)
        let fixture = Fixture(unreadIDs: { onlySecondIsUnread.isOn ? ["item-2"] : nil })
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        let first = try #require(fixture.service.items.first)
        fixture.service.retainedItemIDs = [first.id]
        await fixture.service.markAsRead(first)

        onlySecondIsUnread.isOn = true
        await fixture.service.syncCurrentMode()

        #expect(fixture.service.items.map(\.id) == ["item-1", "item-2"])
        #expect(fixture.service.isMarkedRead(try #require(fixture.service.items.first)))

        fixture.service.retainedItemIDs = []
        await fixture.service.syncCurrentMode()

        #expect(fixture.service.items.map(\.id) == ["item-2"])
    }

    @Test func aBackgroundRefreshKeepsTheSelectedArticleWithAFeedChosen() async throws {
        let onlySecondIsUnread = Flag(false)
        let fixture = Fixture(streamBody: Fixture.twoFeeds, unreadIDs: { onlySecondIsUnread.isOn ? ["item-2"] : nil })
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        fixture.service.selectedSubscriptionID = "feed/1"
        await fixture.service.syncCurrentMode()
        let first = try #require(fixture.service.items.first { $0.id == "item-1" })
        fixture.service.retainedItemIDs = [first.id]
        await fixture.service.markAsRead(first)

        onlySecondIsUnread.isOn = true
        await fixture.service.refreshInBackground()
        #expect(fixture.service.items.map(\.id) == ["item-1", "item-2"])

        // Back in the app, the next sync narrows to the chosen feed again.
        await fixture.service.syncCurrentMode()
        #expect(fixture.service.items.contains { $0.id == first.id })

        // Another feed's list does not take it along.
        fixture.service.selectedSubscriptionID = "feed/2"
        await fixture.service.syncCurrentMode()
        #expect(!fixture.service.items.contains { $0.id == first.id })
    }

    @Test func anArticleReadDuringASyncStaysRead() async throws {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        let item = try #require(fixture.service.items.first)

        let isHeld = Flag(false)
        let release = Flag(false)
        fixture.transport.hold = { request in
            guard request.url?.path.hasSuffix("/stream/items/ids") == true else { return }
            isHeld.isOn = true
            while !release.isOn { try? await Task.sleep(for: .milliseconds(10)) }
        }
        let sync = Task { await fixture.service.syncCurrentMode() }
        while !isHeld.isOn { try await Task.sleep(for: .milliseconds(10)) }

        await fixture.service.markAsRead(item)
        #expect(fixture.service.pendingReadChanges.isEmpty)
        release.isOn = true
        await sync.value

        let synced = try #require(fixture.service.items.first { $0.id == item.id })
        #expect(fixture.service.isMarkedRead(synced))
    }

    @Test func markingAllAsUnreadCanBeUndone() async {
        let fixture = Fixture()
        defer { fixture.tearDown() }
        await fixture.service.authenticate()
        await fixture.service.markAsRead(fixture.service.items)
        await fixture.service.markAllAsUnread()
        #expect(fixture.service.readUndo?.markedRead == false)

        await fixture.service.undoMarkAll()

        #expect(fixture.requests(to: "/edit-tag").count == 3)
        #expect(fixture.service.pendingReadChanges.isEmpty)
    }

    @Test func anEmptyOrUnchangedPasswordIsNeverSaved() {
        let fixture = Fixture()
        defer { fixture.tearDown() }

        fixture.passwords.password = "stored elsewhere"
        fixture.service.password = "secret"
        fixture.service.password = ""

        #expect(fixture.passwords.password == "stored elsewhere")
    }

    @Test func aServerErrorAtSignInIsNotAWrongPassword() async {
        let fixture = Fixture(loginStatus: 503)
        defer { fixture.tearDown() }

        await fixture.service.authenticate()

        #expect(fixture.service.errorMessage == FreshRSSError.serverError(503).errorDescription)
    }
}
