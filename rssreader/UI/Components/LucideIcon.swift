import SeferBrand
import SwiftUI

/// The app's icons, drawn from Lucide (https://lucide.dev, ISC licence) instead of SF Symbols.
///
/// Each case's raw value is the Lucide icon name. To add one, add a case here and its name to `icons.txt`, then run
/// `make assets`: the brand package builds `Lucide.xcassets` from that list.
enum LucideIcon: String, CaseIterable {
    case alignLeft = "align-left"
    case archive
    case bookOpen = "book-open"
    case bookmark
    case checkCheck = "check-check"
    case chevronDown = "chevron-down"
    case chevronLeft = "chevron-left"
    case chevronRight = "chevron-right"
    case chevronUp = "chevron-up"
    case circleCheck = "circle-check"
    case circleDashed = "circle-dashed"
    case circleX = "circle-x"
    case clock
    case compass
    case ellipsis
    case fileSearch = "file-search"
    case globe
    case inbox
    case info
    case link
    case link2 = "link-2"
    case lockOpen = "lock-open"
    case messagesSquare = "messages-square"
    case network
    case newspaper
    case panelLeft = "panel-left"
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
    var assetName: String { Lucide.asset(rawValue) }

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
