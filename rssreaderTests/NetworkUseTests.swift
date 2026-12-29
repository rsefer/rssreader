import Foundation
import Network
import Testing
import WebKit
@testable import SDC_RSS

/// What the app asks the network for, and how often.
@MainActor
struct NetworkUseTests {
    private nonisolated static let body = #"""
        {"items":[{"id":"item-1","title":"First","published":1700000300,
        "canonical":[{"href":"https://www.techmeme.com/261127/p1"}],"origin":{"title":"Techmeme"}}]}
        """#

    private nonisolated static func server() -> FakeTransport {
        FakeTransport { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/ClientLogin") { return (200, Data("Auth=tok\n")) }
            if path.hasSuffix("/subscription/list") { return (200, Data(#"{"subscriptions":[]}"#)) }
            if path.hasSuffix("/unread-count") { return (200, Data(#"{"unreadcounts":[]}"#)) }
            if path.hasSuffix("/items/ids") { return (200, Data(#"{"itemRefs":[{"id":"item-1"}]}"#)) }
            if path.hasSuffix("/items/contents") { return (200, Data(body)) }
            return (200, Data("<html></html>"))
        }
    }

    private func service(_ transport: FakeTransport, passwords: InMemoryPasswordStore, store: FreshRSSStore) -> FreshRSSService {
        store.defaults.set("https://rss.example.com", forKey: FreshRSSStore.Key.serverURL)
        store.defaults.set("reader", forKey: FreshRSSStore.Key.username)
        return FreshRSSService(
            store: store, transport: transport, makeFreshTransport: { transport }, passwordStore: passwords,
            skippedItemsSync: NoOpSkippedItemsSync(), karakeepKeys: InMemoryAPIKeyStore())
    }

    private func count(_ transport: FakeTransport, _ suffix: String) -> Int {
        transport.requests.filter { $0.url?.path.hasSuffix(suffix) == true }.count
    }

    @Test func launchSignsInOnceAndARelaunchNotAtAll() async {
        let transport = Self.server()
        let passwords = InMemoryPasswordStore(password: "secret")
        var store = FreshRSSStore.ephemeral()
        store.cache = FeedCache(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))

        let first = service(transport, passwords: passwords, store: store)
        async let launch: Void = first.authenticateSilently()
        async let foreground: Void = first.syncCurrentMode()
        _ = await (launch, foreground)
        #expect(count(transport, "/ClientLogin") == 1)
        #expect(count(transport, "/subscription/list") == 1)
        // The cache write runs before the sync returns.
        let second = service(transport, passwords: passwords, store: store)
        await second.authenticateSilently()
        #expect(count(transport, "/ClientLogin") == 1)
        #expect(count(transport, "/subscription/list") == 1)
        #expect(second.isAuthenticated)
    }

    @Test func aNewPasswordForgetsTheSavedSession() async {
        let passwords = InMemoryPasswordStore(password: "secret")
        let service = service(Self.server(), passwords: passwords, store: .ephemeral())
        await service.authenticate()
        #expect(passwords.token != nil)

        service.password = "changed"

        #expect(passwords.token == nil)
    }

    @Test func techmemePagesAreFetchedOnlyForArticlesOnScreen() async throws {
        let transport = Self.server()
        let service = service(transport, passwords: InMemoryPasswordStore(password: "secret"), store: .ephemeral())
        await service.authenticate()
        #expect(count(transport, "/261127/p1") == 0)

        service.itemAppeared("item-1")
        try await Task.sleep(for: .milliseconds(200))

        #expect(count(transport, "/261127/p1") == 1)
        let request = try #require(transport.requests.last { $0.url?.path.hasSuffix("/p1") == true })
        #expect(!request.allowsExpensiveNetworkAccess)
    }

    @Test func skippedLabelsAreSentTogether() async throws {
        let cloud = CountingSync()
        let store = FreshRSSStore.ephemeral()
        let service = FreshRSSService(
            store: store, transport: Self.server(), passwordStore: InMemoryPasswordStore(), skippedItemsSync: cloud,
            karakeepKeys: InMemoryAPIKeyStore())
        try await Task.sleep(for: .milliseconds(100))
        let atLaunch = cloud.calls

        service.markSkipped(.test(id: "a"))
        service.markSkipped(.test(id: "b"))
        try await Task.sleep(for: .milliseconds(100))
        #expect(cloud.calls == atLaunch)

        service.flushSkippedItems()
        try await Task.sleep(for: .milliseconds(100))
        #expect(cloud.calls == atLaunch + 1)
    }

    @Test func extractionBlocksPicturesAndReaderViewThenLoadsThem() async throws {
        let server = try await PageServer.start()
        defer { server.stop() }
        let page = try #require(URL(string: "http://127.0.0.1:\(server.port)/article"))

        let coordinator = ReaderWebView.ReaderCoordinator()
        var extracted: String?
        coordinator.onExtract = { extracted = $0 }
        coordinator.updateContext(url: page, fallbackHTML: nil)
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(coordinator, name: ReaderWebView.messageHandlerName)
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 600, height: 800), configuration: configuration)
        webView.navigationDelegate = coordinator
        coordinator.load(page, in: webView, cachedHTML: nil)

        for _ in 0..<100 where !server.paths.contains("/photo.png") {
            try await Task.sleep(for: .milliseconds(100))
        }

        #expect(extracted?.contains("/photo.png") == true)
        #expect(!server.paths.contains("/style.css"))
        #expect(!server.paths.contains("/tracker.js"))
        // Asked for once, by Reader view rather than by the page.
        #expect(server.paths.filter { $0 == "/photo.png" }.count == 1)
    }
}

@MainActor
private final class CountingSync: SkippedItemsSyncing {
    var calls = 0

    func synchronizeSkippedItems(account: String, localIDs: Set<String>, changes: [String: Bool], isInitialSync: Bool) async -> Set<String>? {
        calls += 1
        return localIDs
    }
}

/// A one-page web server on this machine; "localhost" stands in for another site.
private nonisolated final class PageServer: @unchecked Sendable {
    private let listener: NWListener
    private let lock = NSLock()
    private var recorded: [String] = []

    var paths: [String] { lock.withLock { recorded } }
    var port: UInt16 { listener.port?.rawValue ?? 0 }

    private init() throws {
        listener = try NWListener(using: .tcp, on: .any)
    }

    static func start() async throws -> PageServer {
        let server = try PageServer()
        server.listener.newConnectionHandler = { [weak server] connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                server?.answer(data, on: connection)
            }
        }
        server.listener.start(queue: .global())
        for _ in 0..<50 where server.port == 0 {
            try await Task.sleep(for: .milliseconds(20))
        }
        return server
    }

    func stop() { listener.cancel() }

    private func answer(_ data: Data?, on connection: NWConnection) {
        let request = String(decoding: data ?? Data(), as: UTF8.self)
        let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
        lock.withLock { recorded.append(path) }
        let paragraph = "<p>" + String(repeating: "A sentence of the article, long enough to count. ", count: 8) + "</p>"
        let html = """
            <html><head><title>Article</title><link rel="stylesheet" href="/style.css">
            <script src="http://localhost:\(port)/tracker.js"></script></head>
            <body><article><h1>Article</h1>\(paragraph)<img src="/photo.png" width="400" height="300">\(paragraph)\(paragraph)</article></body></html>
            """
        let body = path == "/article" ? html : ""
        let response = "HTTP/1.1 200 OK\r\nContent-Type: \(path == "/article" ? "text/html" : "application/octet-stream")\r\n"
            + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
}
