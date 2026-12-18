import SwiftUI

struct FeedEmptyStateView: View {
    let isLoading: Bool
    let errorMessage: String?
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            if isLoading {
                ProgressView("Loading…")
            } else if let errorMessage {
                LucideIcon.wifiOff.view(size: 34)
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)

                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                Button("Retry", action: retry)
                    .buttonStyle(.bordered)
            } else {
								LucideIcon.circleCheck.view(size: 34)
									.font(.largeTitle)
									.foregroundStyle(Theme.success)
								Text("No new items.")
									.font(.headline)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
