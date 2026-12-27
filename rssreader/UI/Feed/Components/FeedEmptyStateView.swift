import SeferBrand
import SwiftUI

struct FeedEmptyStateView: View {
    let isLoading: Bool
    /// A refresh is running while the list stays empty: the confirmation dims and settles back rather than vanishing.
    var isRefreshing = false
    let errorMessage: String?
    let message: String
    var isNoMatch = false
    let retry: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            if isLoading {
                ProgressView("Loading…")
            } else if let errorMessage {
                LucideIcon.wifiOff.view(size: 34)
                    .font(.largeTitle)
                    .foregroundStyle(Brand.mutedForeground)

                Text(errorMessage)
                    .font(BrandFont.tiny)
                    .foregroundStyle(Brand.mutedForeground)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                Button("Retry", action: retry)
                    .buttonStyle(.bordered)
            } else {
                VStack(spacing: 10) {
                    (isNoMatch ? LucideIcon.search : .circleCheck).view(size: 34)
                        .font(.largeTitle)
                        .foregroundStyle(isNoMatch ? Brand.mutedForeground : Brand.success)
                    Text(message)
                        .font(BrandFont.heading)
                }
                .opacity(isRefreshing ? 0.4 : 1)
                .scaleEffect(isRefreshing && !reduceMotion ? 0.94 : 1)
                .softAnimation(.softSettle, value: isRefreshing)
                .accessibilityElement(children: .combine)
                .accessibilityValue(isRefreshing ? "Refreshing" : "")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
