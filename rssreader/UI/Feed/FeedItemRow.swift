import SwiftUI

struct FeedItemRow: View {
    let item: FeedItem
    let isRead: Bool
    let isSkipped: Bool
    let loadImages: Bool
    let thumbnailSize: CGFloat
    let thumbnailAspectRatio: ThumbnailAspectRatio
    let thumbnailDisplayMode: ThumbnailDisplayMode

    private var primaryThumbnailURL: URL? {
        switch thumbnailDisplayMode {
        case .articleThumbnail: return item.articleThumbnailURL
        case .favicon:          return item.googleFaviconURL
        }
    }

    private var fallbackThumbnailURL: URL? {
        // Always use publicationIconURL (direct /favicon.ico) as the fallback so
        // something is shown even when Google's service is unavailable.
        item.publicationIconURL
    }

    /// With favicons as the row's picture there is no need to repeat the icon in the source line.
    private var showsSourceIcon: Bool {
        !(thumbnailDisplayMode == .favicon && loadImages)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            FeedReadStatusIndicator(isRead: isRead, isSkipped: isSkipped)
                .padding(.top, 5)

            VStack(alignment: .leading, spacing: 4) {
                sourceLine
                Text(item.title)
                    .font(Theme.rowTitle)
                    .foregroundStyle(isRead ? .secondary : .primary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if !item.snippet.isEmpty {
                    Text(item.snippet)
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if loadImages {
                FeedRowThumbnail(
                    primaryURL: primaryThumbnailURL,
                    fallbackURL: fallbackThumbnailURL,
                    loadImages: loadImages,
                    size: thumbnailSize,
                    aspectRatio: thumbnailAspectRatio,
                    displayMode: thumbnailDisplayMode
                )
            }
        }
        #if os(macOS)
        .padding(.vertical, 8)
        #endif
        .opacity(isRead ? 0.7 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isRead ? "Read" : isSkipped ? "Skipped" : "Unread")
    }

    /// Where it is from and how long ago: "The Verge · 48m ago".
    private var sourceLine: some View {
        HStack(spacing: 5) {
            if showsSourceIcon {
                RemoteThumbnailView(
                    primaryURL: item.googleFaviconURL,
                    fallbackURL: nil as URL?,
                    loadImages: true,
                    width: 14,
                    height: 14,
                    cornerRadius: 3,
                    placeholderSystemName: "newspaper"
                )
            }
            Text(item.publication)
                .lineLimit(1)
            Text("·")
                .accessibilityHidden(true)
            Text(item.timeAgo)
                .lineLimit(1)
                .fixedSize()
        }
        .font(Theme.tiny)
        .foregroundStyle(.secondary)
    }
}

private struct FeedRowThumbnail: View {
    let primaryURL: URL?
    let fallbackURL: URL?
    let loadImages: Bool
    let size: CGFloat
    let aspectRatio: ThumbnailAspectRatio
    let displayMode: ThumbnailDisplayMode

    // Favicons look better letterboxed inside a square frame rather than
    // cropped to a landscape/portrait aspect ratio.
    private var effectiveAspectRatio: ThumbnailAspectRatio {
        displayMode == .favicon ? .square : aspectRatio
    }

    var body: some View {
        RemoteThumbnailView(
            primaryURL: primaryURL,
            fallbackURL: fallbackURL,
            loadImages: loadImages,
            width: size * effectiveAspectRatio.widthMultiplier,
            height: size,
            cornerRadius: displayMode == .favicon ? 4 : 7,
            placeholderSystemName: "newspaper"
        )
    }
}

private struct FeedReadStatusIndicator: View {
    let isRead: Bool
    let isSkipped: Bool

    var body: some View {
        Circle()
            .fill(isRead || isSkipped ? Color.clear : Theme.accent)
            .overlay {
                Circle()
                    .strokeBorder(!isRead && isSkipped ? Theme.tertiary : Color.clear, lineWidth: 1)
            }
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }
}

// MARK: - Format badge

private struct FormatBadge: View {
    let format: String

    var body: some View {
        Text(format)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private var color: Color {
        switch format {
        case "Video":   return Theme.danger
        case "Podcast": return Theme.warning
        default:        return Theme.info
        }
    }
}
