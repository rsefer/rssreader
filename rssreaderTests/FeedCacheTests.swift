import Foundation
import Testing
@testable import SDC_RSS

struct FeedCacheTests {
    private func makeCache() -> (cache: FeedCache, directory: URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("feed-cache-\(UUID().uuidString)")
        return (FeedCache(directory: directory), directory)
    }

    @Test func itemsRoundTripPerMode() throws {
        let (cache, directory) = makeCache()
        defer { try? FileManager.default.removeItem(at: directory) }

        cache.saveItems([.test(id: "a"), .test(id: "b", isRead: true)], mode: .new, account: "acct")

        let loaded = try #require(cache.loadItems(mode: .new, account: "acct"))
        #expect(loaded.map(\.id) == ["a", "b"])
        #expect(loaded.map(\.isRead) == [false, true])
        #expect(loaded[0].url == URL(string: "https://news.example/a"))
        #expect(cache.loadItems(mode: .today, account: "acct") == nil)
    }

    @Test func eachAccountHasItsOwnCache() {
        let (cache, directory) = makeCache()
        defer { try? FileManager.default.removeItem(at: directory) }

        cache.saveItems([.test(id: "a")], mode: .new, account: "one")

        #expect(cache.loadItems(mode: .new, account: "two") == nil)
    }

    @Test func archiveKeepsOnlyTheNewestArticles() throws {
        let (cache, directory) = makeCache()
        defer { try? FileManager.default.removeItem(at: directory) }
        let items = (0..<(FeedCache.archiveItemLimit + 50)).map { FeedItem.test(id: "item-\($0)") }

        cache.saveItems(items, mode: .archive, account: "acct")

        let loaded = try #require(cache.loadItems(mode: .archive, account: "acct"))
        #expect(loaded.count == FeedCache.archiveItemLimit)
        #expect(loaded.first?.id == "item-0")
    }

    @Test func aDisabledCacheStoresNothing() {
        FeedCache.disabled.saveItems([.test(id: "a")], mode: .new, account: "acct")

        #expect(FeedCache.disabled.loadItems(mode: .new, account: "acct") == nil)
    }

    @Test func anUnreadableFileIsACacheMiss() throws {
        let (cache, directory) = makeCache()
        defer { try? FileManager.default.removeItem(at: directory) }
        cache.saveItems([.test(id: "a")], mode: .new, account: "acct")
        let file = try #require(try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        try Data("not json".utf8).write(to: file)

        #expect(cache.loadItems(mode: .new, account: "acct") == nil)
    }
}
