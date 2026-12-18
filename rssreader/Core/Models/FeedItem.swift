import Foundation

struct FeedItem: Identifiable, Hashable {
    let id: String           // Full GReader tag ID: "tag:google.com,2005:reader/item/..."
    let title: String
    let publication: String  // Feed/origin title
    let author: String?
    let url: URL?
    let techmemeURL: URL?
    let techmemeSummary: String?
    let articleThumbnailURL: URL?
    let publicationIconURL: URL?
    let content: String      // HTML content from RSS summary/content
    let publishedDate: Date
    let enclosureType: String?  // e.g., "audio/mpeg" for podcasts
    let isRead: Bool
    let subscriptionID: String?  // GReader stream ID from origin (e.g. "feed/https://...")

    /// Inferred format based on URL pattern or enclosure type
    var format: String {
        if let enc = enclosureType, enc.hasPrefix("audio") {
            return "Podcast"
        }
        if let host = url?.host {
            if host.contains("youtube.com") || host.contains("youtu.be") {
                return "Video"
            }
            if host.contains("vimeo.com") {
                return "Video"
            }
        }
        return "Article"
    }

    /// Best-quality favicon URL for the article's publication, using Google's favicon service
    /// with a direct /favicon.ico URL as the fallback stored on the item.
    var googleFaviconURL: URL? {
        // Prefer the publication icon's host (the feed's origin domain) over the article URL's
        // host so we always show the correct brand icon rather than a CDN or third-party host.
        let domain = publicationIconURL?.host ?? url?.host
        guard let domain, !domain.isEmpty else { return nil }
        return URL(string: "https://www.google.com/s2/favicons?domain=\(domain)&sz=256")
    }

    /// Human-readable relative time (e.g. "3h ago")
    var timeAgo: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: publishedDate, relativeTo: Date())
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: FeedItem, rhs: FeedItem) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Snippet

extension FeedItem {
    private static let snippetCache = NSCache<NSString, NSString>()

    /// The first lines of the article as plain text, for the feed list: markup and entities removed. Empty when the feed carries no
    /// text, or only the title again. Worked out once per item, from the start of the content only.
    var snippet: String {
        let key = id as NSString
        if let cached = Self.snippetCache.object(forKey: key) { return cached as String }
        let text = Self.plainText(from: String(content.prefix(4000)))
        let result = text.localizedCaseInsensitiveContains(title) && text.count < title.count + 20 ? "" : String(text.prefix(280))
        Self.snippetCache.setObject(result as NSString, forKey: key)
        return result
    }

    private static func plainText(from html: String) -> String {
        var text = html
        for block in ["<script[^>]*>.*?</script>", "<style[^>]*>.*?</style>", "<figure[^>]*>.*?</figure>"] {
            text = text.replacingOccurrences(of: block, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let named = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'", "&nbsp;": " ", "&hellip;": "…", "&mdash;": "—", "&ndash;": "–"]
        for (entity, value) in named { text = text.replacingOccurrences(of: entity, with: value) }
        while let range = text.range(of: "&#x?[0-9a-fA-F]+;", options: .regularExpression) {
            let body = text[range].dropFirst(2).dropLast()
            let scalar = body.first == "x" || body.first == "X" ? UInt32(body.dropFirst(), radix: 16) : UInt32(body)
            text.replaceSubrange(range, with: scalar.flatMap(Unicode.Scalar.init).map(String.init) ?? " ")
        }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
