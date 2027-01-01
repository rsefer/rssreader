import SeferBrand
import SwiftUI

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Which app icon to show: the one that follows the system's light or dark setting (the default), or the light or dark one always.
/// Kept on this device in `UserDefaults`. `Icon.icon` is the system one; `IconLight.icon` and `IconDark.icon` are the iPhone and iPad
/// alternates; `AppIconLight` and `AppIconDark` are the Mac Dock's and Settings' pictures.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "appIcon"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// Anything unknown, or nothing, follows the system.
    static func stored(_ raw: String?) -> AppIconChoice {
        raw.flatMap(AppIconChoice.init(rawValue:)) ?? .system
    }

    /// The alternate icon to ask iOS for; nil is the main icon, which follows the system.
    var alternateName: String? {
        switch self {
        case .system: nil
        case .light: "IconLight"
        case .dark: "IconDark"
        }
    }

    /// The picture of a fixed icon in the asset catalog; the system icon is not one picture.
    var assetName: String? {
        switch self {
        case .system: nil
        case .light: "AppIconLight"
        case .dark: "AppIconDark"
        }
    }

    @MainActor static var canChange: Bool {
        #if os(macOS)
        true
        #else
        UIApplication.shared.supportsAlternateIcons
        #endif
    }

    #if os(macOS)
    /// The Dock shows a fixed icon while the app runs. The Mac has no alternate icons, so Finder, and the Dock while the app is closed,
    /// keep the system one. Choosing System removes the image, which puts that one back.
    @MainActor func apply() {
        // A test build keeps its own icon, whatever was chosen (it shares that setting with the real app).
        guard Bundle.main.object(forInfoDictionaryKey: "CFBundleIconName") as? String != "IconTest" else { return }
        guard let name = assetName, let picture = NSImage(named: name) else {
            NSApp?.applicationIconImage = nil
            return
        }
        // A Dock icon sits inside a transparent margin (824 pt of 1024), rounded like the system's, with a soft shadow beneath.
        let side: CGFloat = 1024
        let icon: CGFloat = 824
        let shade = NSColor(Brand.shadow)
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let iconRect = rect.insetBy(dx: (side - icon) / 2, dy: (side - icon) / 2)
            let shadow = NSShadow()
            shadow.shadowColor = shade.withAlphaComponent(0.3)
            shadow.shadowBlurRadius = 24
            shadow.shadowOffset = NSSize(width: 0, height: -10)
            NSGraphicsContext.saveGraphicsState()
            shadow.set()
            shade.setFill()
            NSBezierPath(roundedRect: iconRect, xRadius: icon * 0.2237, yRadius: icon * 0.2237).fill()
            NSGraphicsContext.restoreGraphicsState()
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: iconRect, xRadius: icon * 0.2237, yRadius: icon * 0.2237).addClip()
            picture.draw(in: iconRect)
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        NSApp?.applicationIconImage = image
    }

    @MainActor static func applyStored() {
        stored(UserDefaults.standard.string(forKey: key)).apply()
    }
    #else
    /// iOS asks the person to confirm ("You have changed the icon") and keeps the choice itself.
    @MainActor func apply() async {
        guard UIApplication.shared.supportsAlternateIcons,
            UIApplication.shared.alternateIconName != alternateName
        else { return }
        try? await UIApplication.shared.setAlternateIconName(alternateName)
    }
    #endif
}
