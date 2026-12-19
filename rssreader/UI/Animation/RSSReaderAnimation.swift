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
