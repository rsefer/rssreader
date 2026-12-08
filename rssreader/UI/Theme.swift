import SwiftUI

/// The shared Sefer Design palette (same values as the Sefer Biz app), with light and dark variants.
enum Theme {
    static let success = Color(light: .hex(0x357052), dark: .hex(0x91c6a4))
    static let warning = Color(light: .hex(0x88621f), dark: .hex(0xd9b573))
    static let info = Color(light: .hex(0x496d99), dark: .hex(0x9bb9dc))
    static let danger = Color(light: .hex(0xa34e5a), dark: .hex(0xe0a0ab))
    /// Behind grouped forms and settings cards.
    static var groupedBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
}

extension Color {
    static func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 0xff) / 255, green: Double((value >> 8) & 0xff) / 255, blue: Double(value & 0xff) / 255)
    }

    init(light: Color, dark: Color) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(dark) : NSColor(light)
        })
        #endif
    }
}
