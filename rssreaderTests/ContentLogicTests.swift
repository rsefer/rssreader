import Foundation
import Testing
@testable import SDC_RSS

@MainActor
@Suite struct ContentLogicTests {
    private func item(_ id: String) -> FeedItem {
        FeedItem(
            id: id, title: id, publication: "A", author: nil, url: nil, techmemeURL: nil, techmemeSummary: nil,
            articleThumbnailURL: nil, publicationIconURL: nil, content: "", publishedDate: .now,
            enclosureType: nil, isRead: false, subscriptionID: nil
        )
    }

    @Test func steppingForwardWithNothingSelectedStartsAtTheTop() {
        let logic = ContentLogic()
        logic.selectNext(in: [item("a"), item("b")])
        #expect(logic.selectedItemIDs == ["a"])
    }

    @Test func steppingMovesOneRowAndStopsAtTheEnds() {
        let items = [item("a"), item("b")]
        let logic = ContentLogic(initialSelectedItemIDs: ["a"])
        logic.selectPrevious(in: items)
        #expect(logic.selectedItemIDs == ["a"])
        logic.selectNext(in: items)
        #expect(logic.selectedItemIDs == ["b"])
        logic.selectNext(in: items)
        #expect(logic.selectedItemIDs == ["b"])
    }

    @Test func theNextSyncIsDueAnIntervalAfterTheLastAndLaterInLowPowerMode() {
        let now = Date()
        let last = now.addingTimeInterval(-600)
        #expect(ContentLogic.autoSyncDelay(lastSync: last, interval: 900, lowPower: false, now: now) == 300)
        #expect(ContentLogic.autoSyncDelay(lastSync: last, interval: 900, lowPower: true, now: now) == 1200)
        #expect(ContentLogic.autoSyncDelay(lastSync: last, interval: 60, lowPower: false, now: now) == 0)
    }
}
