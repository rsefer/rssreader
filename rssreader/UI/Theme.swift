import SeferBrand
import SwiftUI

extension BrandFont {
    /// The list's title, which is also the menu that changes what the list shows. The brand type has no size between the heading and the title.
    static let listTitle = Font.system(size: 17 * scale, weight: .semibold)
}

/// The pointer lighting a control up: a faint fill behind it while the pointer is over it (a press fills it a little more).
/// `inset` grows the fill past the control, for a bare icon, without moving anything. Touch screens have no pointer, so nothing shows.
private struct HoverFill: ViewModifier {
    var radius: CGFloat = 6
    var inset: CGFloat = 0
    var pressed = false
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius).fill(pressed ? Brand.selected : hovering && enabled ? Brand.hover : .clear).padding(-inset)
            }
            .softAnimation(.touchFade, value: hovering)
            .softAnimation(.touchFade, value: pressed)
            .onHover { hovering = $0 }
    }
}

/// A button with no look of its own that lights up under the pointer: the plain style leaves icon buttons looking dead on the Mac.
struct HoverButtonStyle: ButtonStyle {
    var inset: CGFloat = 0

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(HoverFill(inset: inset, pressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == HoverButtonStyle {
    /// For a bare icon, whose fill reaches 4 pt past it.
    static var hoverIcon: HoverButtonStyle { HoverButtonStyle(inset: 4) }
}
