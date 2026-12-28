import SwiftUI

/// A button that opens a URL in the user's default browser.
/// Uses `@Environment(\.openURL)` so callers don't need to thread the action through.
struct OpenInBrowserButton: View {
    @Environment(\.openURL) private var openURL

    let item: FeedItem

    var body: some View {
        if let url = item.url {
            Button("Open in Browser", lucide: .compass) {
                openURL(url)
            }
            .help("Open in Browser")
        } else {
            EmptyView()
        }
    }
}
