import Foundation
import SwiftUI

// MARK: - GReader API Codable types

nonisolated struct GReaderStreamResponse: Codable, Sendable {
    let items: [GReaderItem]
    let continuation: String?
}

nonisolated struct GReaderItemIDsResponse: Codable, Sendable {
    struct Ref: Codable, Sendable {
        let id: String
    }

    let itemRefs: [Ref]
    let continuation: String?

    /// The ID an article carries, from the one a list of IDs gives: the server lists them in decimal and names articles in hex.
    static func itemID(forRef ref: String) -> String {
        guard let number = UInt64(ref) else { return ref }
        let hex = String(number, radix: 16)
        return "tag:google.com,2005:reader/item/" + String(repeating: "0", count: max(0, 16 - hex.count)) + hex
    }
}

nonisolated struct GReaderItem: Codable, Sendable {
    let id: String
    let title: String?
    let published: Int?
    let categories: [String]?
    let canonical: [GReaderLink]?
    let alternate: [GReaderLink]?
    let summary: GReaderContent?
    let content: GReaderContent?
    let origin: GReaderOrigin?
    let enclosure: [GReaderEnclosure]?
    let author: String?
}

nonisolated struct GReaderLink: Codable, Sendable {
    let href: String
    let type: String?
}

nonisolated struct GReaderContent: Codable, Sendable {
    let content: String?
}

nonisolated struct GReaderOrigin: Codable, Sendable {
    let title: String?
    let htmlUrl: String?
    let streamId: String?
}

nonisolated struct GReaderEnclosure: Codable, Sendable {
    let href: String?
    let type: String?
    let length: String?
}

nonisolated struct GReaderSubscriptionListResponse: Codable, Sendable {
    let subscriptions: [GReaderSubscriptionItem]
}

nonisolated struct GReaderSubscriptionItem: Codable, Sendable {
    let id: String
    let title: String?
    var categories: [GReaderCategory]? = nil
}

nonisolated struct GReaderCategory: Codable, Sendable {
    let id: String
    let label: String
}

nonisolated struct GReaderUnreadCountResponse: Codable, Sendable {
    let unreadcounts: [Entry]

    struct Entry: Codable, Sendable {
        let id: String
        let count: Int
    }
}

// MARK: - Public subscription model

nonisolated struct FeedSubscription: Identifiable, Hashable, Codable, Sendable {
    /// A FreshRSS category (folder) is selected by its label ID, which is never a feed's ID.
    static let categoryPrefix = "user/-/label/"

    let id: String  // GReader stream ID, e.g. "feed/https://..."
    let title: String
    var categoryID: String? = nil
    var categoryLabel: String? = nil
}

nonisolated struct FeedCategory: Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let feeds: [FeedSubscription]
}

extension FeedSubscription {
    /// Feeds under their category, categories A to Z, with the feeds that have none apart.
    static func grouped(_ subscriptions: [FeedSubscription]) -> (categories: [FeedCategory], uncategorized: [FeedSubscription]) {
        var byCategory: [String: (label: String, feeds: [FeedSubscription])] = [:]
        var uncategorized: [FeedSubscription] = []
        for subscription in subscriptions {
            guard let id = subscription.categoryID, let label = subscription.categoryLabel else {
                uncategorized.append(subscription)
                continue
            }
            byCategory[id, default: (label, [])].feeds.append(subscription)
        }
        let categories =
            byCategory
            .map { FeedCategory(id: $0.key, label: $0.value.label, feeds: $0.value.feeds) }
            .sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
        return (categories, uncategorized)
    }
}

// MARK: - Errors

nonisolated enum FreshRSSError: LocalizedError {
    case notConfigured
    case authenticationFailed
    case notAuthenticated
    case networkError(String)
    case serverError(Int)
    case invalidServerURL
    case insecureServerURL(host: String)
    case keychain(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "FreshRSS is not configured. Open Settings (⌘,) to add your server details."
        case .authenticationFailed:
            return "Authentication failed. Check your username and password in Settings."
        case .notAuthenticated:
            return "Not authenticated. Please check Settings."
        case .networkError(let msg):
            return "Network error: \(msg)"
        case .serverError(let code):
            return "Server returned error \(code)."
        case .invalidServerURL:
            return "Invalid server URL. Use a host like example.com or a full URL like https://example.com."
        case .insecureServerURL(let host):
            return
                "\(host) is using http://, which iOS and macOS block for internet hosts. Switch the server URL to https://, or use an IP address or a .local hostname for a server on your local network."
        case .keychain(let detail):
            return "Keychain error: \(detail)"
        }
    }
}

nonisolated enum SidebarMode: String, CaseIterable, Identifiable, Sendable {
    case new = "New"
    case today = "Today"
    case archive = "Archive"

    var id: String { rawValue }

    var emptyLabel: String {
        switch self {
        case .new:
            return "No new items"
        case .today:
            return "No items today"
        case .archive:
            return "No archived items"
        }
    }

    var syncLabel: String {
        switch self {
        case .new:
            return "Sync unread items"
        case .today:
            return "Sync today's items"
        case .archive:
            return "Sync archive"
        }
    }
}

enum ThumbnailDisplayMode: String, CaseIterable, Identifiable {
    case articleThumbnail
    case favicon

    var id: String { rawValue }

    var label: String {
        switch self {
        case .articleThumbnail: return "Article Thumbnails"
        case .favicon: return "Site Favicons"
        }
    }
}

enum ThumbnailAspectRatio: String, CaseIterable, Identifiable {
    case landscape
    case square
    case portrait

    var id: String { rawValue }

    var label: String {
        switch self {
        case .landscape:
            return "Landscape"
        case .square:
            return "Square"
        case .portrait:
            return "Portrait"
        }
    }

    var widthMultiplier: CGFloat {
        switch self {
        case .landscape:
            return 16.0 / 9.0
        case .square:
            return 1.0
        case .portrait:
            return 3.0 / 4.0
        }
    }
}
