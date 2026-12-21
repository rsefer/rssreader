import SwiftUI
import Testing
@testable import SDC_RSS

#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct AppIconChoiceTests {
    @Test func theSystemIconIsTheDefault() {
        #expect(AppIconChoice.stored(nil) == .system)
        #expect(AppIconChoice.stored("nonsense") == .system)
        #expect(AppIconChoice.stored("light") == .light)
        #expect(AppIconChoice.stored("dark") == .dark)
    }

    @Test func onlyAFixedIconNamesAnAlternate() {
        #expect(AppIconChoice.system.alternateName == nil)
        #expect(AppIconChoice.light.alternateName == "IconLight")
        #expect(AppIconChoice.dark.alternateName == "IconDark")
        #expect(AppIconChoice.allCases.map(\.title) == ["System", "Light", "Dark"])
    }

    @Test func aFixedIconHasAPictureInTheCatalog() {
        #expect(AppIconChoice.system.assetName == nil)
        for choice in [AppIconChoice.light, .dark] {
            let name = choice.assetName ?? ""
            #if os(macOS)
            #expect(NSImage(named: name) != nil)
            #else
            #expect(UIImage(named: name) != nil)
            #endif
        }
    }
}
