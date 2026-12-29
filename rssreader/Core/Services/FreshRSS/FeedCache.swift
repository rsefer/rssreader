import CryptoKit
import Foundation
import os

/// The feed list and unread counts as of the last sync.
nonisolated struct SubscriptionSnapshot: Codable, Sendable {
    var subscriptions: [FeedSubscription]
    var unreadCounts: [String: Int]
    /// When the feed list was last asked for.
    var subscriptionsFetchedAt: Date?
}

/// The last sync of each list, kept on disk so the app opens on something to read when the server is slow or out of reach.
/// Everything is keyed by account, so another account never sees it.
nonisolated struct FeedCache: Sendable {
    /// Archive carries up to a thousand articles; the newest few hundred are plenty to read offline.
    static let archiveItemLimit = 300

    /// `nil` turns the cache off (tests and demo mode).
    let directory: URL?

    var isEnabled: Bool { directory != nil }

    static let disabled = FeedCache(directory: nil)

    static var standard: FeedCache {
        guard
            let base = try? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        else {
            return .disabled
        }
        return FeedCache(directory: base.appendingPathComponent("FeedCache", isDirectory: true))
    }

    func loadItems(mode: SidebarMode, account: String) -> [FeedItem]? {
        load([FeedItem].self, from: fileURL(account: account, name: "items-\(mode.rawValue.lowercased())"))
    }

    func saveItems(_ items: [FeedItem], mode: SidebarMode, account: String) {
        let kept = mode == .archive ? Array(items.prefix(Self.archiveItemLimit)) : items
        save(kept, to: fileURL(account: account, name: "items-\(mode.rawValue.lowercased())"))
    }

    func loadSubscriptions(account: String) -> SubscriptionSnapshot? {
        load(SubscriptionSnapshot.self, from: fileURL(account: account, name: "subscriptions"))
    }

    func saveSubscriptions(_ snapshot: SubscriptionSnapshot, account: String) {
        save(snapshot, to: fileURL(account: account, name: "subscriptions"))
    }

    func loadTechmemeMetadata(account: String) -> [String: TechmemeMetadata]? {
        load([String: TechmemeMetadata].self, from: fileURL(account: account, name: "techmeme"))
    }

    func saveTechmemeMetadata(_ metadata: [String: TechmemeMetadata], account: String) {
        save(metadata, to: fileURL(account: account, name: "techmeme"))
    }

    // MARK: Files

    private func fileURL(account: String, name: String) -> URL? {
        guard let directory else { return nil }
        let digest = SHA256.hash(data: Data(account.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(digest)-\(name).json")
    }

    private func load<Value: Decodable>(_ type: Value.Type, from url: URL?) -> Value? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        // A file from an older build that no longer decodes is simply a cache miss.
        return try? JSONDecoder().decode(type, from: data)
    }

    private func save<Value: Encodable>(_ value: Value, to url: URL?) {
        guard let directory, let url else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var excluded = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? excluded.setResourceValues(values)
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
        } catch {
            Log.storage.error("Could not write the feed cache: \(error.localizedDescription, privacy: .public)")
        }
    }
}
