import SwiftUI

/// Tracks which rows are on screen using row appear/disappear events, so no work happens per scroll frame.
/// A row counts as skipped when it leaves the screen while rows after it are still (or newly) visible.
@MainActor
final class FeedScrollTracker {
    private var indices: [String: Int] = [:]
    private var itemIDs: [String] = []
    private var context: AnyHashable?
    private var visibleIDs: Set<String> = []
    // Rows that were visible before a context change; their disappearance is not a skip.
    private var staleIDs: Set<String> = []
    private var goneIDs: Set<String> = []

    func sync(itemIDs newIDs: [String], context newContext: AnyHashable) {
        if itemIDs != newIDs {
            itemIDs = newIDs
            indices = Dictionary(newIDs.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        }
        if context != newContext {
            if context != nil {
                staleIDs.formUnion(visibleIDs)
                visibleIDs.removeAll()
                goneIDs.removeAll()
            }
            context = newContext
        }
    }

    func rowAppeared(_ id: String) -> Set<String> {
        staleIDs.remove(id)
        visibleIDs.insert(id)
        return flush()
    }

    func rowDisappeared(_ id: String) -> Set<String> {
        if staleIDs.remove(id) != nil { return [] }
        visibleIDs.remove(id)
        goneIDs.insert(id)
        return flush()
    }

    // Rows can leave before the rows that replace them appear (fast scrolling), so judge them once rows are visible.
    private func flush() -> Set<String> {
        guard let firstVisibleIndex = visibleIDs.compactMap({ indices[$0] }).min() else { return [] }
        let skipped = goneIDs.filter { id in
            guard let index = indices[id] else { return false }
            return index < firstVisibleIndex
        }
        goneIDs.removeAll()
        return skipped
    }
}

private struct FeedVisibilityReporterKey: EnvironmentKey {
    static let defaultValue: ((String, Bool) -> Void)? = nil
}

private extension EnvironmentValues {
    var feedVisibilityReporter: ((String, Bool) -> Void)? {
        get { self[FeedVisibilityReporterKey.self] }
        set { self[FeedVisibilityReporterKey.self] = newValue }
    }
}

/// Reports a row's visibility to the enclosing `FeedSkipTracking`.
struct FeedItemVisibility: ViewModifier {
    let id: String
    @Environment(\.feedVisibilityReporter) private var report

    func body(content: Content) -> some View {
        content
            .onAppear { report?(id, true) }
            .onDisappear { report?(id, false) }
    }
}

extension View {
    func reportsFeedVisibility(id: String) -> some View {
        modifier(FeedItemVisibility(id: id))
    }
}

struct FeedSkipTracking<Context: Hashable>: ViewModifier {
    let itemIDs: [String]
    let context: Context
    let onSkip: (Set<String>) -> Void
    @State private var tracker = FeedScrollTracker()

    func body(content: Content) -> some View {
        // Must be current before row disappear events from this update arrive.
        tracker.sync(itemIDs: itemIDs, context: AnyHashable(context))
        return content.environment(\.feedVisibilityReporter) { [tracker, onSkip] id, isVisible in
            let skipped = isVisible ? tracker.rowAppeared(id) : tracker.rowDisappeared(id)
            if !skipped.isEmpty {
                onSkip(skipped)
            }
        }
    }
}
