import SwiftUI

struct EmptyDetailPlaceholderView: View {
    let isConfigured: Bool
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            LucideIcon.newspaper.view(size: 34)
                .font(.system(size: 48))
                .foregroundStyle(Theme.tertiary)

            Text("Select an article to read")
                .font(Theme.heading)
                .foregroundStyle(Theme.secondary)

            if !isConfigured {
                Button("Open Settings", action: openSettings)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
