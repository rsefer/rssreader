import SwiftUI
import Testing

@testable import SDC_RSS

#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct LucideIconTests {
    /// A case missing from `icons.txt` has no image in the catalog and would draw nothing.
    @Test(arguments: LucideIcon.allCases)
    func everyIconIsInTheCatalog(icon: LucideIcon) {
        #if os(macOS)
        #expect(NSImage(named: icon.assetName) != nil, "\(icon.rawValue)")
        #else
        #expect(UIImage(named: icon.assetName) != nil, "\(icon.rawValue)")
        #endif
    }
}
