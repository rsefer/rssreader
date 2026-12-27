import SwiftUI

struct ItemNavigation {
    var selectPrevious: () -> Void
    var selectNext: () -> Void
    var canGoPrevious: Bool
    var canGoNext: Bool
}

extension Notification.Name {
    static let navigateToPreviousItem = Notification.Name("rssreader.navigateToPreviousItem")
    static let navigateToNextItem = Notification.Name("rssreader.navigateToNextItem")
    static let focusFeedSearch = Notification.Name("rssreader.focusFeedSearch")
}

struct ItemNavigationKey: EnvironmentKey {
    static let defaultValue: ItemNavigation? = nil
}

extension EnvironmentValues {
    var itemNavigation: ItemNavigation? {
        get { self[ItemNavigationKey.self] }
        set { self[ItemNavigationKey.self] = newValue }
    }
}
