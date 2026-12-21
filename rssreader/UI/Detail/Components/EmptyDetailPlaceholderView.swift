import SeferBrand
import SwiftUI

struct EmptyDetailPlaceholderView: View {
    let isConfigured: Bool
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            LucideIcon.newspaper.view(size: 34)
                .font(.system(size: 48))
                .foregroundStyle(Brand.subtleForeground)

            Text("Select an article to read")
                .font(BrandFont.heading)
                .foregroundStyle(Brand.mutedForeground)

            if !isConfigured {
                Button("Open Settings", action: openSettings)
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.primary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
