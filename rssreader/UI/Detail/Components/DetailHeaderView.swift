import SeferBrand
import SeferUI
import SwiftUI

/// The info pane: where the article is from, its title, who wrote it and when, and the links it came with. Facts wrap and links
/// shorten, so it reads the same on a phone as on a Mac.
struct DetailHeaderView: View {
    let item: FeedItem
    let thumbnailDisplayMode: ThumbnailDisplayMode
    let loadImages: Bool
    let onURLTap: (URL) -> Void

    private var publishedText: String {
        "\(item.publishedDate.formatted(date: .abbreviated, time: .shortened)), \(item.timeAgo)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            source
            Text(item.title)
                .font(BrandFont.sized(19, .title3, weight: .semibold))
                .foregroundStyle(Brand.foreground)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)

            Properties {
                // Many feeds name themselves as the author; the source line above already says so.
                if let author = item.author, !author.isEmpty, author.caseInsensitiveCompare(item.publication) != .orderedSame {
                    Property("Author", author)
                }
                Property("Published", publishedText)
                if let url = item.url {
                    Property("Article") { link(url, tint: Brand.primary, label: "Article") }
                }
                if let techmemeURL = item.techmemeURL {
                    Property("Discussion") { link(techmemeURL, tint: Brand.info, label: "Discussion") }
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
            if loadImages {
                RemoteThumbnailView(
                    primaryURL: item.googleFaviconURL,
                    fallbackURL: item.publicationIconURL,
                    loadImages: true,
                    width: 18,
                    height: 18,
                    cornerRadius: 4,
                    placeholderIcon: .newspaper
                )
            }
            Text(item.publication)
                .font(BrandFont.small.weight(.medium))
                .foregroundStyle(Brand.mutedForeground)
                .lineLimit(1)
            if item.format != "Article" {
                MetaText(item.format)
            }
        }
    }

    /// The address, shortened in the middle.
    private func link(_ url: URL, tint: Color, label: String) -> some View {
        Button {
            onURLTap(url)
        } label: {
            Text(Self.displayAddress(url))
                .foregroundStyle(tint)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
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
