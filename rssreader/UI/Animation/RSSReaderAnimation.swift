import SwiftUI

extension Animation {
    /// Panes and bars that come and go.
    static let viewTransition = Animation.easeInOut(duration: 0.2)
    /// Color and opacity shifts that should be felt more than seen: an article turning read, a count changing.
    static let softFade = Animation.easeOut(duration: 0.3)
    /// Small movements that settle without bouncing.
    static let softSettle = Animation.smooth(duration: 0.35)
    /// The pointer or a finger touching a control.
    static let touchFade = Animation.easeOut(duration: 0.12)
}

private struct SoftAnimation<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: Value

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    /// `animation(_:value:)` that stays still when Reduce Motion is on.
    func softAnimation<Value: Equatable>(_ animation: Animation = .softFade, value: Value) -> some View {
        modifier(SoftAnimation(animation: animation, value: value))
    }
}

/// Remembers which rows have already eased in, so scrolling back over them does not replay it.
final class RowRevealTracker {
    private var revealedIDs = Set<String>()

    func hasRevealed(_ id: String) -> Bool { revealedIDs.contains(id) }
    func markRevealed(_ id: String) { revealedIDs.insert(id) }
    func reset() { revealedIDs.removeAll() }
}

/// Fades a row in with a small rise the first time it appears, the first few a beat apart.
private struct SoftReveal: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown: Bool
    let id: String
    let order: Int
    let tracker: RowRevealTracker

    init(id: String, order: Int, tracker: RowRevealTracker) {
        self.id = id
        self.order = order
        self.tracker = tracker
        _isShown = State(initialValue: tracker.hasRevealed(id))
    }

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : 6)
            .onAppear {
                guard !isShown else { return }
                tracker.markRevealed(id)
                if reduceMotion {
                    isShown = true
                } else {
                    withAnimation(.softSettle.delay(Double(min(order, 10)) * 0.03)) { isShown = true }
                }
            }
    }
}

extension View {
    func softReveal(id: String, order: Int, tracker: RowRevealTracker) -> some View {
        modifier(SoftReveal(id: id, order: order, tracker: tracker))
    }
}
