import SeferBrand
import SeferUI
import SwiftUI

extension Animation {
    /// Panes and bars that come and go.
    static let viewTransition = BrandMotion.fold
    /// Color and opacity shifts that should be felt more than seen: an article turning read, a count changing.
    static let softFade = BrandMotion.reveal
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

/// The brand's arrival (`reveal`), once per row.
private struct SoftReveal: ViewModifier {
    let id: String
    let order: Int
    let tracker: RowRevealTracker

    func body(content: Content) -> some View {
        content
            .reveal(order: order, enabled: !tracker.hasRevealed(id))
            .onAppear { tracker.markRevealed(id) }
    }
}

extension View {
    func softReveal(id: String, order: Int, tracker: RowRevealTracker) -> some View {
        modifier(SoftReveal(id: id, order: order, tracker: tracker))
    }
}
