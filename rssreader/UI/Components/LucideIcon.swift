import SwiftUI

/// The app's icons, drawn from Lucide (https://lucide.dev, ISC licence) instead of SF Symbols.
///
/// Each case's raw value is the Lucide icon name. `scripts/lucide_icons.py` reads the cases below and vendors the matching
/// SVGs into `Lucide.xcassets` as template images, so they take the tint of the surrounding view. Add a case here, run the
/// script, and the icon is available everywhere.
enum LucideIcon: String, CaseIterable {
    case alignLeft = "align-left"
    case archive
    case bookOpen = "book-open"
    case bookmark
    case check
    case checkCheck = "check-check"
    case chevronDown = "chevron-down"
    case chevronLeft = "chevron-left"
    case chevronRight = "chevron-right"
    case chevronUp = "chevron-up"
    case circleCheck = "circle-check"
    case circleDashed = "circle-dashed"
    case circleX = "circle-x"
    case clock
    case codeXml = "code-xml"
    case compass
    case download
    case ellipsis
    case fileSearch = "file-search"
    case funnel
    case globe
    case hourglass
    case inbox
    case info
    case link
    case link2 = "link-2"
    case lockOpen = "lock-open"
    case messagesSquare = "messages-square"
    case network
    case newspaper
    case package
    case panelTop = "panel-top"
    case refreshCw = "refresh-cw"
    case rotateCw = "rotate-cw"
    case search
    case settings
    case share
    case sparkles
    case squareCheckBig = "square-check-big"
    case squareArrowOutUpRight = "square-arrow-out-up-right"
    case sun
    case triangleAlert = "triangle-alert"
    case user
    case wifiOff = "wifi-off"

    /// The image's name in `Lucide.xcassets`.
    var assetName: String { "lucide-\(rawValue)" }

    /// The icon as a plain image. In a `Label`, `Button`, `Menu` or toolbar the system sizes it like a symbol.
    var image: Image {
        Image(assetName)
    }

    /// The icon as a view with a fixed size that follows Dynamic Type, for icons placed on their own.
    func view(size: CGFloat = 17) -> some View {
        LucideIconView(icon: self, size: size)
    }
}

private struct LucideIconView: View {
    let icon: LucideIcon
    @ScaledMetric private var size: CGFloat

    init(icon: LucideIcon, size: CGFloat) {
        self.icon = icon
        _size = ScaledMetric(wrappedValue: size)
    }

    var body: some View {
        icon.image
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension Label where Title == Text, Icon == Image {
    init(_ title: String, lucide icon: LucideIcon) {
        self.init {
            Text(title)
        } icon: {
            icon.image
        }
    }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    init(_ title: String, lucide icon: LucideIcon, action: @escaping () -> Void) {
        self.init(action: action) {
            SwiftUI.Label(title, lucide: icon)
        }
    }
}

extension Menu where Label == SwiftUI.Label<Text, Image> {
    init(_ title: String, lucide icon: LucideIcon, @ViewBuilder content: () -> Content) {
        self.init(content: content) {
            SwiftUI.Label(title, lucide: icon)
        }
    }
}
