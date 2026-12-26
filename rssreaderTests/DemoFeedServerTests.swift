import Foundation
import Testing
@testable import SDC_RSS

@Suite struct DemoFeedServerTests {
    private let snapshot = DemoFeedSnapshot(
        feeds: [.init(id: "feed/https://a.example/rss", title: "A", htmlUrl: "https://a.example")],
        items: [
            .init(id: "item1", feedID: "feed/https://a.example/rss", title: "Newest", url: "https://a.example/1", author: "Ann", published: 2_000, summary: "One", image: "https://a.example/1.jpg"),
            .init(id: "item2", feedID: "feed/https://a.example/rss", title: "Older", url: "https://a.example/2", author: "", published: 1_000, summary: "Two", image: "https://a.example/2.jpg"),
        ]
    )

    private func makeClient(_ server: DemoFeedServer) -> FreshRSSAPIClient {
        FreshRSSAPIClient(serverURL: "https://reader.example.com", transport: server, makeFreshTransport: { server }, sleep: { _ in })
    }

    /// What a sync does: the IDs, then the articles behind them.
    private func items(_ client: FreshRSSAPIClient, _ token: String, stream: String? = nil, unreadOnly: Bool = false) async throws -> [GReaderItem] {
        let refs = try await client.fetchItemIDs(authToken: token, stream: stream, unreadOnly: unreadOnly).itemRefs
        return refs.isEmpty ? [] : try await client.fetchItems(authToken: token, ids: refs.map(\.id))
    }

    @Test func servesSubscriptionsAndItemsNewestFirstWithThumbnails() async throws {
        let client = makeClient(DemoFeedServer(snapshot: snapshot, latency: .zero))
        let token = try await client.login(username: "demo", password: "demo")

        let subscriptions = try await client.fetchSubscriptions(authToken: token)
        #expect(subscriptions.map(\.title) == ["A"])

        let items = try await items(client, token, unreadOnly: true).compactMap(FeedItemMapper().makeFeedItem(from:))
        #expect(items.map(\.title) == ["Newest", "Older"])
        #expect(items.first?.articleThumbnailURL?.absoluteString == "https://a.example/1.jpg")
        #expect(items.first?.publication == "A")
    }

    @Test func spacesArticlesOutFromNowInSnapshotOrder() async throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let client = makeClient(DemoFeedServer(snapshot: snapshot, now: now, latency: .zero))
        let token = try await client.login(username: "demo", password: "demo")

        let page = try await items(client, token, unreadOnly: true)
        #expect(page.map(\.id) == ["item1", "item2"])
        #expect(page.first?.published == 1_700_000_000 - 240)
        #expect(page.last?.published == 1_700_000_000 - 240 - 6 * 60)
    }

    @Test func streamsCanBeAskedForOneFeedOrFolder() async throws {
        let client = makeClient(DemoFeedServer(snapshot: snapshot, latency: .zero))
        let token = try await client.login(username: "demo", password: "demo")

        let feed = try await items(client, token, stream: "feed/https://a.example/rss")
        let other = try await items(client, token, stream: "feed/https://b.example/rss")
        let folder = try await items(client, token, stream: "user/-/label/News")

        #expect(feed.count == 2)
        #expect(other.isEmpty)
        #expect(folder.count == 2)
    }

    @Test func readStateRoundTripsThroughEditTag() async throws {
        let client = makeClient(DemoFeedServer(snapshot: snapshot, latency: .zero))
        let token = try await client.login(username: "demo", password: "demo")
        let actionToken = try await client.fetchActionToken(authToken: token)

        let outcome = await client.setReadState(itemID: "item1", isRead: true, authToken: token, actionToken: actionToken)
        #expect(outcome == .succeeded)

        let unread = try await items(client, token, unreadOnly: true)
        #expect(unread.map(\.id) == ["item2"])
    }
}
