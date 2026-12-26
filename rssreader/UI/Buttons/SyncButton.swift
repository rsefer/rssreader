import SeferBrand
import SwiftUI

struct SyncButton: View {
    @EnvironmentObject private var service: FreshRSSService
    @State private var feedback: Feedback?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rotation = 0.0
    @State private var requestFinished = false

    private enum Feedback: Equatable {
        case syncing
        case succeeded
        case failed
    }

    private var isShowingProgress: Bool {
        service.isLoading || feedback == .syncing
    }

    private var buttonTitle: String {
        switch feedback {
        case .syncing:
            return service.sidebarMode.syncLabel
        case .succeeded:
            return "Synced"
        case .failed:
            return "Sync failed"
        case nil:
            return service.sidebarMode.syncLabel
        }
    }

    /// What the icon shows once the spinning stops; nil while it spins or idles.
    private var outcome: Feedback? {
        isShowingProgress ? nil : feedback
    }

    @ViewBuilder
    private var icon: some View {
        switch outcome {
        case .succeeded:
            LucideIcon.circleCheck.view()
                .foregroundStyle(Brand.success)
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
        case .failed:
            LucideIcon.triangleAlert.view()
                .foregroundStyle(Brand.danger)
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
        default:
            LucideIcon.refreshCw.view()
                .rotationEffect(.degrees(rotation))
                .transition(.opacity)
        }
    }

    var body: some View {
        Button {
            guard !service.isLoading, !service.isUpdatingReadStatus else { return }
            feedback = .syncing
            Task { @MainActor in
                requestFinished = false
                let request = Task { @MainActor in
                    await service.syncCurrentMode(refreshingSubscriptions: true)
                    requestFinished = true
                }
                repeat {
                    if reduceMotion {
                        try? await Task.sleep(for: .milliseconds(600))
                    } else {
                        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                            withAnimation(.linear(duration: 0.6), completionCriteria: .removed) {
                                rotation += 360
                            } completion: {
                                continuation.resume()
                            }
                        }
                    }
                } while !requestFinished
                await request.value

                let result: Feedback = service.syncErrorMessage == nil ? .succeeded : .failed
                feedback = result
                try? await Task.sleep(for: .seconds(1.2))
                if feedback == result {
                    feedback = nil
                }
            }
        } label: {
            Label {
                Text(buttonTitle)
                    .contentTransition(.opacity)
            } icon: {
                icon
            }
            .softAnimation(.softFade, value: outcome)
        }
        .help(buttonTitle)
        .keyboardShortcut("r", modifiers: .command)
        .disabled(service.isLoading || service.isUpdatingReadStatus || feedback == .syncing)
    }
}
