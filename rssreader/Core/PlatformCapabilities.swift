import SwiftUI

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

enum PlatformCapabilities {
    static var isPhone: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }

    /// A phone whose screen is nearly as wide as it is tall (the closed iPhone Duo), where the bottom bar has room.
    /// Ordinary phones are at least 1.9 times taller than wide.
    static var isPhoneWithSquareScreen: Bool {
        #if os(iOS)
        let size = UIScreen.main.bounds.size
        return isPhone && max(size.width, size.height) / max(min(size.width, size.height), 1) < 1.7
        #else
        false
        #endif
    }

    static var isRunningPreview: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }

    static func copyToPasteboard(_ value: String) {
        #if os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
        #else
        UIPasteboard.general.string = value
        #endif
    }

    static func isTextInputFocused() -> Bool {
        #if os(macOS)
        guard let responder = NSApp.keyWindow?.firstResponder else { return false }
        return responder is NSTextView || responder is NSTextField
        #else
        return false
        #endif
    }
}
