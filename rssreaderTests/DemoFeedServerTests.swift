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

    @Test func servesSubscriptionsAndItemsNewestFirstWithThumbnails() async throws {
        let client = makeClient(DemoFeedServer(snapshot: snapshot, latency: .zero))
        let token = try await client.login(username: "demo", password: "demo")

        let subscriptions = try await client.fetchSubscriptions(authToken: token)
        #expect(subscriptions.map(\.title) == ["A"])

        let page = try await client.fetchStreamPage(authToken: token, mode: .new, continuation: nil, todayCutoff: .now)
        let items = page.items.compactMap(FeedItemMapper().makeFeedItem(from:))
        #expect(items.map(\.title) == ["Newest", "Older"])
        #expect(items.first?.articleThumbnailURL?.absoluteString == "https://a.example/1.jpg")
        #expect(items.first?.publication == "A")
    }

    @Test func spacesArticlesOutFromNowInSnapshotOrder() async throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let client = makeClient(DemoFeedServer(snapshot: snapshot, now: now, latency: .zero))
        let token = try await client.login(username: "demo", password: "demo")

        let page = try await client.fetchStreamPage(authToken: token, mode: .new, continuation: nil, todayCutoff: .now)
        #expect(page.items.map(\.id) == ["item1", "item2"])
        #expect(page.items.first?.published == 1_700_000_000 - 240)
        #expect(page.items.last?.published == 1_700_000_000 - 240 - 6 * 60)
    }

    @Test func streamsCanBeAskedForOneFeedOrFolder() async throws {
        let client = makeClient(DemoFeedServer(snapshot: snapshot, latency: .zero))
        let token = try await client.login(username: "demo", password: "demo")

        let feed = try await client.fetchStreamPage(
            authToken: token, mode: .archive, stream: "feed/https://a.example/rss", continuation: nil, todayCutoff: .now)
        let other = try await client.fetchStreamPage(
            authToken: token, mode: .archive, stream: "feed/https://b.example/rss", continuation: nil, todayCutoff: .now)
        let folder = try await client.fetchStreamPage(
            authToken: token, mode: .archive, stream: "user/-/label/News", continuation: nil, todayCutoff: .now)

        #expect(feed.items.count == 2)
        #expect(other.items.isEmpty)
        #expect(folder.items.count == 2)
    }

    @Test func readStateRoundTripsThroughEditTag() async throws {
        let client = makeClient(DemoFeedServer(snapshot: snapshot, latency: .zero))
        let token = try await client.login(username: "demo", password: "demo")
        let actionToken = try await client.fetchActionToken(authToken: token)

        let outcome = await client.setReadState(itemID: "item1", isRead: true, authToken: token, actionToken: actionToken)
        #expect(outcome == .succeeded)

        let unread = try await client.fetchStreamPage(authToken: token, mode: .new, continuation: nil, todayCutoff: .now)
        #expect(unread.items.map(\.id) == ["item2"])
    }
}
