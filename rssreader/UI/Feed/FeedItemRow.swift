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

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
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

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isRead ? .secondary : .primary)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 2)
                    FeedReadStatusIndicator(isRead: isRead, isSkipped: isSkipped)
                        .padding(.top, 4)
                }

                HStack(alignment: .center, spacing: 6) {
									MetadataPrimaryView(item: item, context: .feed, thumbnailDisplayMode: thumbnailDisplayMode, loadImages: loadImages)
                }
            }
        }
					#if os(macOS)
					.padding(.vertical, 8)
					#endif
					.opacity(isRead ? 0.7 : 1)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(isRead ? "Read" : isSkipped ? "Skipped" : "Unread")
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
            .fill(isRead || isSkipped ? Color.clear : Color.accentColor)
            .overlay {
                Circle()
                    .strokeBorder(!isRead && isSkipped ? Color.secondary : Color.clear, lineWidth: 1)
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
