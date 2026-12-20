import SwiftUI

/// The look shared with the PM app: a quiet interface on cool neutral grey and white, one deep teal accent, 14 pt text, hairline
/// dividers and a tinted strip for each group. Every color has a light and a dark variant.
enum Theme {
    /// Deep teal (#0F766E), and a lighter one (#3CCFBA) on the dark canvas. The asset catalog's AccentColor holds the same two.
    static let accent = Color(light: .hex(0x0f766e), dark: .hex(0x3ccfba))
    /// A wash of the accent: the open article's row, the block you are in.
    static let accentSoft = Color(light: .hex(0xe1f0ee), dark: .hex(0x14312e))
    /// Text and marks drawn on the accent: white on the deep teal, near-black on the light teal.
    static let onAccent = Color(light: .white, dark: .hex(0x06201c))

    static let canvas = Color(light: .white, dark: .hex(0x141517))
    static let sidebar = Color(light: .hex(0xf3f3f5), dark: .hex(0x0c0d0e))
    static let raised = Color(light: .hex(0xf6f6f8), dark: .hex(0x1c1d20))
    static let hover = Color(light: .black.opacity(0.045), dark: .white.opacity(0.05))
    static let selected = Color(light: .black.opacity(0.075), dark: .white.opacity(0.09))
    static let divider = Color(light: .black.opacity(0.08), dark: .white.opacity(0.07))
    static let primary = Color(light: .hex(0x1b1c1f), dark: .hex(0xedeef0))
    static let secondary = Color(light: .hex(0x62646c), dark: .hex(0xa3a5ad))
    static let tertiary = Color(light: .hex(0x9a9ca4), dark: .hex(0x6b6d75))

    static let success = Color(light: .hex(0x357052), dark: .hex(0x91c6a4))
    /// Amber, for what is waiting or pending.
    static let warning = Color(light: .hex(0xd98e1f), dark: .hex(0xf0ae42))
    static let info = Color(light: .hex(0x496d99), dark: .hex(0x9bb9dc))
    static let danger = Color(light: .hex(0xd4533b), dark: .hex(0xf07760))

    /// Behind grouped forms and settings cards.
    static var groupedBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    #if os(macOS)
    static let scale: CGFloat = 1
    #else
    /// iPhone and iPad read from further away and are touched, so the type is a little larger than the Mac's.
    static let scale: CGFloat = 1.1
    #endif
    static let body = Font.system(size: 14 * scale)
    /// An article's title in a list: a touch heavier than the text around it.
    static let rowTitle = Font.system(size: 14 * scale, weight: .medium)
    static let small = Font.system(size: 12.5 * scale)
    static let tiny = Font.system(size: 11.5 * scale)
    static let title = Font.system(size: 28 * scale, weight: .semibold)
    /// The list's title, which is also the menu that changes what the list shows.
    static let title3 = Font.system(size: 17 * scale, weight: .semibold)
    static let heading = Font.system(size: 14 * scale, weight: .medium)
}

extension Color {
    static func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 0xff) / 255, green: Double((value >> 8) & 0xff) / 255, blue: Double(value & 0xff) / 255)
    }

    /// `nonisolated` because SwiftUI resolves a dynamic color on its render thread, mostly while animating one: the project
    /// isolates code to the main actor by default, which makes the system's trait callback trap when it runs there.
    nonisolated init(light: Color, dark: Color) {
        #if canImport(UIKit)
        let lightColor = UIColor(light)
        let darkColor = UIColor(dark)
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? darkColor : lightColor })
        #else
        let lightColor = NSColor(light)
        let darkColor = NSColor(dark)
        self.init(
            nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? darkColor : lightColor
            })
        #endif
    }
}

/// A hairline between two parts of a page. It takes the axis of its stack like `Divider`, but draws only `Theme.divider`: a `Divider`
/// paints the system's separator color as well, which on the Mac makes it about twice as dark as the borders around cards.
struct Hairline: View {
    var body: some View { Divider().opacity(0).overlay(Theme.divider) }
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
                RoundedRectangle(cornerRadius: radius).fill(pressed ? Theme.selected : hovering && enabled ? Theme.hover : .clear).padding(-inset)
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
