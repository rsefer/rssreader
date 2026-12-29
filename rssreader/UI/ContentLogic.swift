import SwiftUI
import Combine
import SDCPower

@MainActor
final class ContentLogic: ObservableObject {
    @Published var selectedItemIDs: Set<String> = []
    @Published var showSettings = false

    private var autoSyncTask: Task<Void, Never>?
    private var autoSyncSettings: AnyCancellable?

    init(initialSelectedItemIDs: Set<String> = []) {
        selectedItemIDs = initialSelectedItemIDs
    }

    func openSettings() {
        showSettings = true
    }

    func clearSelection() {
        selectedItemIDs.removeAll()
    }

    func selectedItem(in items: [FeedItem]) -> FeedItem? {
        items.first(where: { selectedItemIDs.contains($0.id) })
    }

    func selectedIndex(in items: [FeedItem]) -> Int? {
        items.firstIndex(where: { selectedItemIDs.contains($0.id) })
    }

    func canGoPrevious(in items: [FeedItem]) -> Bool {
        guard let idx = selectedIndex(in: items) else { return false }
        return idx > 0
    }

    func canGoNext(in items: [FeedItem]) -> Bool {
        guard let idx = selectedIndex(in: items) else { return false }
        return idx < items.count - 1
    }

    func selectPrevious(in items: [FeedItem]) {
        guard let idx = selectedIndex(in: items), idx > 0 else { return }
        selectedItemIDs = [items[idx - 1].id]
    }

    /// With nothing selected yet, stepping forward starts at the top of the list.
    func selectNext(in items: [FeedItem]) {
        guard let idx = selectedIndex(in: items) else {
            if let first = items.first { selectedItemIDs = [first.id] }
            return
        }
        guard idx < items.count - 1 else { return }
        selectedItemIDs = [items[idx + 1].id]
    }

    func markSelectionAsReadIfNeeded(using service: FreshRSSService, items: [FeedItem]) {
        guard let item = selectedItem(in: items) else { return }
        Task {
            await service.markAsRead(item)
        }
    }

    func reconcileSelection(with items: [FeedItem]) {
        let validIDs = Set(items.map(\.id))
        selectedItemIDs = selectedItemIDs.intersection(validIDs)
    }

    func authenticateIfConfigured(using service: FreshRSSService) async {
        if service.isConfigured {
            await service.authenticateSilently()
        }
    }

    func handleScenePhase(_ phase: ScenePhase, service: FreshRSSService) {
        service.isInForeground = phase != .background
        if phase != .active {
            service.flushSkippedItems()
        }
        if phase == .active {
            startAutoSyncLoop(using: service)
            Task { await syncIfStaleOnForeground(using: service) }
            return
        }
        #if os(iOS)
        // iOS suspends the app soon after this; it wakes it for a refresh instead (see `BackgroundRefresh`).
        stopAutoSyncLoop()
        if phase == .background {
            service.scheduleBackgroundRefresh()
        }
        #endif
        // On the Mac the app keeps running behind other windows, so the timer keeps refreshing.
    }

    func stopAutoSyncLoop() {
        autoSyncSettings = nil
        autoSyncTask?.cancel()
        autoSyncTask = nil
    }

    private func startAutoSyncLoop(using service: FreshRSSService) {
        guard autoSyncSettings == nil else { return }

        // A new interval, or a sync made some other way, moves the moment the next one is due.
        autoSyncSettings = service.$autoRefreshIntervalMinutes.map { _ in () }
            .merge(with: service.$autoRefreshEnabled.map { _ in () }, service.$lastSyncDate.map { _ in () })
            .sink { [weak self, weak service] in
                guard let self, let service else { return }
                self.scheduleAutoSync(using: service)
            }
    }

    private func scheduleAutoSync(using service: FreshRSSService) {
        autoSyncTask?.cancel()
        // The task starts after the change that called this has landed.
        autoSyncTask = Task { [weak service] in
            guard let service else { return }
            let remaining = Self.autoSyncDelay(
                lastSync: service.lastSyncDate, interval: service.autoRefreshInterval, lowPower: Power.shared.isLowPower, now: .now)
            guard (try? await Task.sleep(for: .seconds(remaining), tolerance: .seconds(remaining / 10))) != nil else { return }
            // On the Mac the app keeps running behind other windows, so this goes on there at the same rate.
            let interval = Duration.seconds(service.autoRefreshInterval)
            await Power.shared.every(Pace(onScreen: interval, hidden: interval)) {
                guard !Task.isCancelled, service.shouldAutoSync() else { return }
                await service.syncCurrentMode()
            }
        }
    }

    /// How long until the next sync is due; twice the interval in Low Power Mode.
    static func autoSyncDelay(lastSync: Date?, interval: TimeInterval, lowPower: Bool, now: Date) -> TimeInterval {
        // Never synced: the sign-in that is under way does the first one.
        guard let lastSync else { return interval }
        return max(0, lastSync.addingTimeInterval(lowPower ? interval * 2 : interval).timeIntervalSince(now))
    }

    private func syncIfStaleOnForeground(using service: FreshRSSService) async {
        guard service.shouldSyncOnForeground() else { return }
        await service.syncCurrentMode()
    }
}
