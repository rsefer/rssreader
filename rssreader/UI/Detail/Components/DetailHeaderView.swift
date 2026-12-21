import SeferBrand
import SwiftUI

/// The info pane: where the article is from, its title, who wrote it and when, and the links it came with. Facts wrap and links
/// shorten, so it reads the same on a phone as on a Mac.
struct DetailHeaderView: View {
    let item: FeedItem
    let thumbnailDisplayMode: ThumbnailDisplayMode
    let onURLTap: (URL) -> Void

    private var publishedText: String {
        "\(item.publishedDate.formatted(date: .abbreviated, time: .shortened)) · \(item.timeAgo)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            source
            Text(item.title)
                .font(.system(size: 19 * BrandFont.scale, weight: .semibold))
                .foregroundStyle(Brand.foreground)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)

            FlowLayout(spacing: 14, lineSpacing: 6) {
                // Many feeds name themselves as the author; the source line above already says so.
                if let author = item.author, !author.isEmpty, author.caseInsensitiveCompare(item.publication) != .orderedSame {
                    fact(author, lucide: .user)
                }
                fact(publishedText, lucide: .clock)
            }

            if item.url != nil || item.techmemeURL != nil {
                VStack(alignment: .leading, spacing: 2) {
                    if let url = item.url {
                        linkRow("Article", url: url, lucide: .link, tint: Brand.primary)
                    }
                    if let techmemeURL = item.techmemeURL {
                        linkRow("Discussion", url: techmemeURL, lucide: .messagesSquare, tint: Brand.info)
                    }
                }
            }

            if let summary = item.techmemeSummary, !summary.isEmpty {
                Text(summary)
                    .font(BrandFont.small)
                    .foregroundStyle(Brand.mutedForeground)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: 720, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .accessibilityElement(children: .contain)
    }

    /// The publication, with its icon and what kind of thing this is when it is not an article.
    private var source: some View {
        HStack(spacing: 6) {
            RemoteThumbnailView(
                primaryURL: item.googleFaviconURL,
                fallbackURL: item.publicationIconURL,
                loadImages: true,
                width: 18,
                height: 18,
                cornerRadius: 4,
                placeholderIcon: .newspaper
            )
            Text(item.publication)
                .font(BrandFont.small.weight(.medium))
                .foregroundStyle(Brand.mutedForeground)
                .lineLimit(1)
            if item.format != "Article" {
                Text(item.format)
                    .font(BrandFont.tiny.weight(.medium))
                    .foregroundStyle(Brand.mutedForeground)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Brand.selected, in: Capsule())
            }
        }
    }

    private func fact(_ text: String, lucide icon: LucideIcon) -> some View {
        Label {
            Text(text).lineLimit(1)
        } icon: {
            icon.view(size: 13 * BrandFont.scale).foregroundStyle(Brand.subtleForeground)
        }
        .labelStyle(.titleAndIcon)
        .font(BrandFont.small)
        .foregroundStyle(Brand.mutedForeground)
    }

    /// "Article  example.com/story": the label says what it is, the address (shortened in the middle) says where.
    private func linkRow(_ label: String, url: URL, lucide icon: LucideIcon, tint: Color) -> some View {
        Button {
            onURLTap(url)
        } label: {
            HStack(spacing: 8) {
                icon.view(size: 12 * BrandFont.scale)
                    .foregroundStyle(tint)
                    .frame(width: 16)
                Text(label)
                    .font(BrandFont.small.weight(.medium))
                    .foregroundStyle(Brand.foreground)
                Text(Self.displayAddress(url))
                    .font(BrandFont.small)
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(url.absoluteString)
        .accessibilityLabel("\(label), \(url.absoluteString)")
        .accessibilityHint("Opens it in the Web tab")
    }

    private static func displayAddress(_ url: URL) -> String {
        var host = url.host ?? url.absoluteString
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let path = url.path == "/" ? "" : url.path
        return host + path
    }
}
