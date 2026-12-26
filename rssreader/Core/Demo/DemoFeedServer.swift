import Foundation

/// A snapshot of public headlines (see `scripts/build_demo_feed.py`) served through a fake
/// FreshRSS server, so the whole app runs against realistic content with no account.
nonisolated struct DemoFeedSnapshot: Decodable, Sendable {
    struct Feed: Decodable, Sendable {
        let id: String
        let title: String
        let htmlUrl: String
    }

    struct Entry: Decodable, Sendable {
        let id: String
        let feedID: String
        let title: String
        let url: String
        let author: String
        let published: Int
        let summary: String
        let image: String
    }

    let feeds: [Feed]
    let items: [Entry]

    static func loadBundled() -> DemoFeedSnapshot? {
        guard let url = Bundle.main.url(forResource: "DemoFeed", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else {
            return nil
        }
        return try? JSONDecoder().decode(DemoFeedSnapshot.self, from: data)
    }
}

/// Answers the GReader endpoints the app uses from a `DemoFeedSnapshot`, keeping read state in memory.
nonisolated final class DemoFeedServer: HTTPTransport, @unchecked Sendable {
    static let readState = "user/-/state/com.google/read"

    private let lock = NSLock()
    private let snapshot: DemoFeedSnapshot
    private let publishedDates: [String: Int]
    private let latency: Duration
    private var readIDs: Set<String> = []

    /// `latency` mimics a real server round trip; without it the feed appears before the network
    /// is ready at launch and the first thumbnails fail to load.
    ///
    /// The snapshot lists publications interleaved. Real timestamps cluster by publication, so the
    /// demo spaces articles out in snapshot order, newest a few minutes old, whenever it launches.
    init(snapshot: DemoFeedSnapshot, now: Date = .now, latency: Duration = .milliseconds(600)) {
        self.snapshot = snapshot
        self.latency = latency
        var elapsed = 4 * 60
        var dates: [String: Int] = [:]
        for (index, entry) in snapshot.items.enumerated() {
            dates[entry.id] = Int(now.timeIntervalSince1970) - elapsed
            elapsed += (6 + (index * 7) % 14) * 60
        }
        publishedDates = dates
    }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        try await Task.sleep(for: latency)
        let path = url.path
        let body: Data

        if path.hasSuffix("/accounts/ClientLogin") {
            body = Data("SID=demo\nLSID=null\nAuth=demo\n".utf8)
        } else if path.hasSuffix("/reader/api/0/token") {
            body = Data("demo-action-token".utf8)
        } else if path.hasSuffix("/subscription/list") {
            body = try subscriptionList()
        } else if path.hasSuffix("/unread-count") {
            body = try unreadCounts()
        } else if path.hasSuffix("/stream/items/ids") {
            body = try itemIDs(query: url)
        } else if path.hasSuffix("/stream/items/contents") {
            body = try itemContents(request.httpBody)
        } else if path.hasSuffix("/edit-tag") {
            applyEditTag(request.httpBody)
            body = Data("OK".utf8)
        } else {
            return (Data(), response(for: url, status: 404))
        }
        return (body, response(for: url, status: 200))
    }

    private func response(for url: URL, status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
    }

    private func subscriptionList() throws -> Data {
        let subscriptions = snapshot.feeds.map { feed in
            let folder = Self.folder(for: feed.title)
            return GReaderSubscriptionItem(
                id: feed.id, title: feed.title,
                categories: [GReaderCategory(id: "\(FeedSubscription.categoryPrefix)\(folder)", label: folder)])
        }
        return try JSONEncoder().encode(GReaderSubscriptionListResponse(subscriptions: subscriptions))
    }

    /// Folders for the demo's feeds, so screenshots show the grouped menu.
    private static func folder(for feedTitle: String) -> String {
        switch feedTitle {
        case "ESPN": return "Sports"
        case "WIRED", "The Verge", "Ars Technica", "Apple Newsroom": return "Tech"
        default: return "News"
        }
    }

    private func unreadCounts() throws -> Data {
        let currentReadIDs = lock.withLock { readIDs }
        var counts: [String: Int] = [:]
        for entry in snapshot.items where !currentReadIDs.contains(entry.id) {
            counts[entry.feedID, default: 0] += 1
        }
        let entries = counts.map { ["id": $0.key, "count": $0.value] as [String: Any] }
        return try JSONSerialization.data(withJSONObject: ["max": 1000, "unreadcounts": entries])
    }

    private func itemIDs(query url: URL) throws -> Data {
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let excludesRead = queryItems.contains { $0.name == "xt" && $0.value == Self.readState }
        let oldestAllowed = queryItems.first { $0.name == "ot" }?.value.flatMap(Int.init)
        let requested = queryItems.first { $0.name == "s" }?.value
        let stream = requested == "user/-/state/com.google/reading-list" ? nil : requested
        let currentReadIDs = lock.withLock { readIDs }

        let refs = snapshot.items
            .filter { entry in stream.map { matches(entry, stream: $0) } ?? true }
            .filter { !(excludesRead && currentReadIDs.contains($0.id)) }
            .filter { entry in oldestAllowed.map { publishedDate(of: entry) >= $0 } ?? true }
            .sorted { publishedDate(of: $0) > publishedDate(of: $1) }
            .map { GReaderItemIDsResponse.Ref(id: $0.id) }

        return try JSONEncoder().encode(GReaderItemIDsResponse(itemRefs: refs, continuation: nil))
    }

    private func itemContents(_ form: Data?) throws -> Data {
        let requested = Set(Self.formPairs(form).filter { $0.name == "i" }.map(\.value))
        let currentReadIDs = lock.withLock { readIDs }
        let items = snapshot.items
            .filter { requested.contains($0.id) }
            .map { makeItem($0, isRead: currentReadIDs.contains($0.id)) }
        return try JSONEncoder().encode(GReaderStreamResponse(items: items, continuation: nil))
    }

    private static func formPairs(_ body: Data?) -> [(name: String, value: String)] {
        guard let body, let form = String(data: body, encoding: .utf8) else { return [] }
        return form.split(separator: "&").compactMap { pair in
            let parts = pair.split(separator: "=", maxSplits: 1).map { String($0).removingPercentEncoding ?? String($0) }
            return parts.count == 2 ? (parts[0], parts[1]) : nil
        }
    }

    private func matches(_ entry: DemoFeedSnapshot.Entry, stream: String) -> Bool {
        // A URL in a path loses its doubled slash, so both sides are compared without them.
        func normalized(_ id: String) -> String { id.replacingOccurrences(of: "//", with: "/") }
        guard let feed = snapshot.feeds.first(where: { $0.id == entry.feedID }) else { return false }
        if stream.hasPrefix(FeedSubscription.categoryPrefix) {
            return stream == "\(FeedSubscription.categoryPrefix)\(Self.folder(for: feed.title))"
        }
        return normalized(feed.id) == normalized(stream)
    }

    private func publishedDate(of entry: DemoFeedSnapshot.Entry) -> Int {
        publishedDates[entry.id] ?? entry.published
    }

    private func makeItem(_ entry: DemoFeedSnapshot.Entry, isRead: Bool) -> GReaderItem {
        let feed = snapshot.feeds.first { $0.id == entry.feedID }
        let content = "<img src=\"\(entry.image)\"><p>\(entry.summary)</p>"
        var categories = ["user/-/state/com.google/reading-list"]
        if isRead { categories.append(Self.readState) }

        return GReaderItem(
            id: entry.id,
            title: entry.title,
            published: publishedDate(of: entry),
            categories: categories,
            canonical: [GReaderLink(href: entry.url, type: "text/html")],
            alternate: nil,
            summary: GReaderContent(content: content),
            content: nil,
            origin: GReaderOrigin(title: feed?.title, htmlUrl: feed?.htmlUrl, streamId: entry.feedID),
            enclosure: nil,
            author: entry.author.isEmpty ? nil : entry.author
        )
    }

    private func applyEditTag(_ body: Data?) {
        var itemIDs: [String] = []
        var isRead: Bool?
        for (name, value) in Self.formPairs(body) {
            switch name {
            case "i": itemIDs.append(value)
            case "a" where value == Self.readState: isRead = true
            case "r" where value == Self.readState: isRead = false
            default: break
            }
        }
        guard let isRead else { return }
        lock.withLock {
            if isRead { readIDs.formUnion(itemIDs) } else { readIDs.subtract(itemIDs) }
        }
    }
}
