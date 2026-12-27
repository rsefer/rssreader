import SeferBrand
import SwiftUI

/// Previous and next over the article. Solid rather than system glass, whose icons disappear over a light page in dark mode.
struct FloatingItemNavigation: View {
    /// What the capsule covers above the home indicator.
    static let clearance: CGFloat = 52

    var body: some View {
        HStack(spacing: 0) {
            PreviousItemButton()
            NextItemButton()
        }
        .labelStyle(FloatingIconLabelStyle())
        .buttonStyle(.borderless)
        .padding(.horizontal, 4)
        .background(Brand.raised, in: Capsule())
        .overlay(Capsule().strokeBorder(Brand.border))
    }
}

private struct FloatingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.icon
            .frame(width: 56, height: 44)
            .contentShape(Rectangle())
    }
}
