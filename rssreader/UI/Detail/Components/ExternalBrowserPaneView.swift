import SeferBrand
import SwiftUI

struct ExternalBrowserPaneView: View {
    let url: URL
    let openInBrowser: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            LucideIcon.compass.view(size: 34)
                .font(.system(size: 40))
                .foregroundStyle(Brand.mutedForeground)

            Text("Opening in your default browser")
                .font(BrandFont.sized(16, .title3))

            Text("This article's webpage is configured to open outside the app.")
                .font(BrandFont.tiny)
                .foregroundStyle(Brand.mutedForeground)

            Button(action: openInBrowser) {
                Label("Open Again", lucide: .squareArrowOutUpRight)
            }
            .buttonStyle(.borderedProminent)

            Text(url.absoluteString)
                .font(BrandFont.tiny)
                .foregroundStyle(Brand.mutedForeground)
                .lineLimit(2)
                .textSelection(.enabled)
                .frame(maxWidth: 480)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
