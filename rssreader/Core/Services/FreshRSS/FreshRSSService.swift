import Foundation
import SwiftUI
import Combine
import os
import SDCPower
#if os(iOS)
import UIKit
#endif

// MARK: - Service

struct ReadUndo: Identifiable {
    let id = UUID()
    let itemIDs: [String]
    /// What the bulk change did; undoing does the opposite.
    var markedRead = true
}

/// Observable state and orchestration for a FreshRSS account. Networking lives in
/// `FreshRSSAPIClient`, persistence in `FreshRSSStore`, and feed parsing in `FeedItemMapper`.
@MainActor
final class FreshRSSService: ObservableObject {
    let karakeep: KarakeepService

    private typealias StorageKeys = FreshRSSStore.Key

    // MARK: Published state

    @Published var items: [FeedItem] = []
    @Published var subscriptions: [FeedSubscription] = []
    /// Unread articles per feed and per category (keyed by stream ID), as the server last counted them.
    @Published private(set) var unreadCounts: [String: Int] = [:]
    /// False until the counts have come from the server (or the cache), so a feed is never hidden for want of a count.
    @Published private(set) var hasUnreadCounts = false
    @Published var isLoading = false
    /// Whether a sync has finished since launch, so an empty list means "nothing new" rather than "not loaded yet".
    @Published private(set) var hasCompletedSync = false
    @Published private(set) var isUpdatingReadStatus = false
    @Published var isAuthenticated = false
    @Published var errorMessage: String?
    @Published private(set) var syncErrorMessage: String?
    @Published private(set) var locallyReadItemIDs: Set<String> = []
    @Published private(set) var pendingReadChanges: [String: Bool] = [:] {
        didSet { store.savePendingReadChanges(pendingReadChanges, account: accountStorageIdentifier) }
    }
    @Published private var skippedItems = SkippedItems() {
        didSet { store.skippedAccounts = skippedItems.accounts }
    }
    private var pendingSkippedItemChanges: [String: [String: Bool]] = [:] {
        didSet { store.pendingSkippedChanges = pendingSkippedItemChanges }
    }
    private var cloudSyncedSkippedAccounts: Set<String> = [] {
        didSet { store.cloudSyncedSkippedAccounts = cloudSyncedSkippedAccounts }
    }
    private var skippedItemsSyncTask: Task<Void, Never>?
    @Published var sidebarMode: SidebarMode = .new
    @Published var selectedSubscriptionID: String? = nil
    @Published var searchText = ""
    /// The articles just marked read in bulk, kept so the person can undo it.
    @Published private(set) var readUndo: ReadUndo?
    @Published private(set) var lastSyncDate: Date? {
        didSet { store.saveLastSyncDate(lastSyncDate, account: accountStorageIdentifier) }
    }

    // MARK: Persisted settings

    @Published var serverURL: String {
        didSet {
            if oldValue != serverURL {
                cachedSkippedAccount = nil
                resetAccountState()
            }
            persistSetting(serverURL, forKey: StorageKeys.serverURL)
        }
    }
    @Published var username: String {
        didSet {
            if oldValue != username {
                cachedSkippedAccount = nil
                resetAccountState()
            }
            persistSetting(username, forKey: StorageKeys.username)
        }
    }
    @Published var password: String {
        didSet {
            // Never an empty or unchanged value: the field is empty when the Keychain could not be read.
            if !isLoadingStoredPassword, password != oldValue, !password.isEmpty {
                savePasswordToStore()
                passwordStore.saveToken(nil)
            }
            hasStoredPassword = !password.isEmpty
        }
    }
    @Published var preferExternalBrowser: Bool {
        didSet { persistSetting(preferExternalBrowser, forKey: StorageKeys.preferExternalBrowser) }
    }
    @Published var loadArticleImages: Bool {
        didSet { persistSetting(loadArticleImages, forKey: StorageKeys.loadArticleImages) }
    }
    @Published var articleThumbnailSize: Int {
        didSet {
            let clampedSize = Self.clampArticleThumbnailSize(articleThumbnailSize)
            if clampedSize != articleThumbnailSize {
                articleThumbnailSize = clampedSize
                return
            }
            persistSetting(articleThumbnailSize, forKey: StorageKeys.articleThumbnailSize)
        }
    }
    @Published var articleThumbnailAspectRatio: ThumbnailAspectRatio {
        didSet {
            persistSetting(articleThumbnailAspectRatio.rawValue, forKey: StorageKeys.articleThumbnailAspectRatio)
        }
    }
    @Published var thumbnailDisplayMode: ThumbnailDisplayMode {
        didSet {
            persistSetting(thumbnailDisplayMode.rawValue, forKey: StorageKeys.thumbnailDisplayMode)
        }
    }
    @Published var autoRefreshEnabled: Bool {
        didSet { persistSetting(autoRefreshEnabled, forKey: StorageKeys.autoRefreshEnabled) }
    }
    @Published var autoRefreshIntervalMinutes: Int {
        didSet {
            let clampedMinutes = Self.clampAutoRefreshInterval(autoRefreshIntervalMinutes)
            if clampedMinutes != autoRefreshIntervalMinutes {
                autoRefreshIntervalMinutes = clampedMinutes
                return
            }
            persistSetting(autoRefreshIntervalMinutes, forKey: StorageKeys.autoRefreshIntervalMinutes)
        }
    }
    // MARK: Private state

    let store: FreshRSSStore
    private let transport: any HTTPTransport
    private let makeFreshTransport: @Sendable () -> any HTTPTransport
    let passwordStore: any PasswordStoring
    private let cloudKitSync: any SkippedItemsSyncing
    private let mapper = FeedItemMapper()

    /// The selected articles stay listed through a sync, even once the server no longer lists them.
    var retainedItemIDs: Set<String> = []
    // Read changes a fetch in flight may not know about; they are applied over its result.
    private var readChangesDuringFetch: [String: Bool] = [:]
    private var cachedSkippedAccount: String?

    private var authToken: String?
    // Signing in while a sign-in with the same credentials is under way joins it.
    private var loginTask: Task<String, Error>?
    private var loginCredentials: [String] = []
    private var actionToken: String?
    private var hasStoredPassword = false
    private var isLoadingStoredPassword = false
    // Only written during init and read in deinit, so unsynchronized access is safe.
    nonisolated(unsafe) private var ubiquitousStoreObserver: NSObjectProtocol?
    private var isApplyingCloudSync = false
    private var techmemeMetadataCache: [String: TechmemeMetadata] = [:]
    private var techmemeEnrichmentTask: Task<Void, Never>?
    // Only articles on screen have their Techmeme page fetched, once per sync.
    private var visibleItemIDs: Set<String> = []
    private var attemptedTechmemeIDs: Set<String> = []
    /// Set from the scene phase; nothing extra is fetched in the background.
    var isInForeground = true
    static let techmemeCacheLimit = 500
    // What each list's cache file holds, so an unchanged list isn't written again.
    private var savedItems: [SidebarMode: [FeedItem]] = [:]
    private var restoreTask: Task<Void, Never>?
    /// Skipped labels change as the list scrolls, so they are sent together after this long.
    var skippedSyncDelay: Duration = .seconds(15)
    private var skippedSyncDelayTask: Task<Void, Never>?
    // A sync for one mode runs at a time: asking again joins it, and asking for another mode replaces it.
    private var fetchTask: Task<Void, Never>?
    private var fetchingMode: SidebarMode?
    private var fetchingScope: String?
    private var fetchingByHand = false
    private var fetchGeneration = 0
    // Which list `items` holds, and how many times a sync has replaced it: a cached list never overwrites a newer one.
    private var itemsMode: SidebarMode = .new
    // The feed or category `items` was fetched for (`nil`: everything). Only the full lists are cached.
    private var itemsScope: String?
    private var itemsRevision = 0
    private var cacheSaveTask: Task<Void, Never>?
    private var unreadCountsTask: Task<Void, Never>?
    // Feeds and folders rarely change, so they are asked for daily and when the person refreshes.
    private var subscriptionsFetchedAt: Date?
    static let subscriptionsMaxAge: TimeInterval = 24 * 60 * 60
    // Read and unread updates run one after another, so a tap made during an update is applied afterwards, not dropped.
    private var readActionTail: Task<Void, Never>?
    private var queuedReadActions = 0
    private var accountStorageIdentifier: String {
        SkippedItems.accountKey(serverURL: serverURL, username: username)
    }

    private var client: FreshRSSAPIClient {
        FreshRSSAPIClient(serverURL: serverURL, transport: transport, makeFreshTransport: makeFreshTransport)
    }

    // MARK: Init

    init(
        store: FreshRSSStore? = nil,
        transport: any HTTPTransport = FreshRSSNetwork.makeSession(),
        makeFreshTransport: @escaping @Sendable () -> any HTTPTransport = { FreshRSSNetwork.makeFreshSession() },
        passwordStore: (any PasswordStoring)? = nil,
        skippedItemsSync: (any SkippedItemsSyncing)? = nil,
        karakeepKeys: (any APIKeyStoring)? = nil
    ) {
        let store = store ?? .standard
        self.store = store
        self.karakeep = KarakeepService(defaults: store.defaults, keys: karakeepKeys ?? KeychainAPIKeyStore())
        self.transport = transport
        self.makeFreshTransport = makeFreshTransport
        self.passwordStore = passwordStore ?? KeychainPasswordStore()
        self.cloudKitSync = skippedItemsSync ?? CloudKitSyncService()

        let defaults = store.defaults
        skippedItems = SkippedItems(accounts: store.skippedAccounts)
        pendingSkippedItemChanges = store.pendingSkippedChanges
        cloudSyncedSkippedAccounts = store.cloudSyncedSkippedAccounts
        serverURL = store.syncedString(forKey: StorageKeys.serverURL)
        username = store.syncedString(forKey: StorageKeys.username)
        password = ""
        preferExternalBrowser = defaults.bool(forKey: StorageKeys.preferExternalBrowser)
        loadArticleImages = defaults.object(forKey: StorageKeys.loadArticleImages) as? Bool ?? true
        let storedThumbnailSize = defaults.integer(forKey: StorageKeys.articleThumbnailSize)
        articleThumbnailSize = Self.clampArticleThumbnailSize(storedThumbnailSize == 0 ? 38 : storedThumbnailSize)
        let storedAspectRatio = defaults.string(forKey: StorageKeys.articleThumbnailAspectRatio) ?? ThumbnailAspectRatio.landscape.rawValue
        articleThumbnailAspectRatio = ThumbnailAspectRatio(rawValue: storedAspectRatio) ?? .landscape
        let storedDisplayMode = defaults.string(forKey: StorageKeys.thumbnailDisplayMode) ?? ThumbnailDisplayMode.articleThumbnail.rawValue
        thumbnailDisplayMode = ThumbnailDisplayMode(rawValue: storedDisplayMode) ?? .articleThumbnail
        autoRefreshEnabled = defaults.object(forKey: StorageKeys.autoRefreshEnabled) as? Bool ?? true
        let storedInterval = defaults.integer(forKey: StorageKeys.autoRefreshIntervalMinutes)
        autoRefreshIntervalMinutes = Self.clampAutoRefreshInterval(storedInterval == 0 ? 15 : storedInterval)

        let accountIdentifier = SkippedItems.accountKey(serverURL: serverURL, username: username)
        lastSyncDate = store.loadLastSyncDate(account: accountIdentifier)
        pendingReadChanges = store.loadPendingReadChanges(account: accountIdentifier)

        // On macOS, non-interactive keychain reads can fail depending on the item's access
        // control; allow normal retrieval so saved passwords load reliably after relaunch.
        loadStoredPassword(allowUserInteraction: true, reportErrors: true)

        Task { await synchronizeSkippedItems(for: skippedAccount) }
        restoreTask = Task { await restoreCachedState() }

        if let cloud = store.cloud {
            ubiquitousStoreObserver = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                object: cloud,
                queue: .main
            ) { [weak self] notification in
                let changedKeys = notification.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []

                Task { @MainActor [weak self, changedKeys] in
                    self?.applyCloudSyncedConnectionInfo(changedKeys: changedKeys)
                }
            }
            cloud.synchronize()
        }
    }

    deinit {
        if let ubiquitousStoreObserver {
            NotificationCenter.default.removeObserver(ubiquitousStoreObserver)
        }
    }

    /// A different account: nothing from the old one (session, articles, queued changes) carries over.
    private func resetAccountState() {
        fetchTask?.cancel()
        fetchTask = nil
        fetchingMode = nil
        fetchGeneration += 1
        techmemeEnrichmentTask?.cancel()
        techmemeEnrichmentTask = nil
        techmemeMetadataCache = [:]
        attemptedTechmemeIDs = []
        savedItems = [:]
        loginTask = nil
        cacheSaveTask?.cancel()
        unreadCountsTask?.cancel()
        authToken = nil
        actionToken = nil
        isAuthenticated = false
        isLoading = false
        items = []
        itemsRevision += 1
        subscriptions = []
        unreadCounts = [:]
        hasUnreadCounts = false
        subscriptionsFetchedAt = nil
        selectedSubscriptionID = nil
        readUndo = nil
        lastSyncDate = nil
        pendingReadChanges = [:]
        locallyReadItemIDs.removeAll()
        errorMessage = nil
        syncErrorMessage = nil
    }

    // MARK: Password storage

    private func savePasswordToStore() {
        do {
            try passwordStore.savePassword(password)
        } catch {
            Log.storage.error("Could not save the password: \(error.localizedDescription, privacy: .public)")
            errorMessage =
                "Your password could not be saved to the Keychain, so you may need to enter it again after relaunching. \(FreshRSSError.keychain(error.localizedDescription).localizedDescription)"
        }
    }

    private func loadStoredPassword(allowUserInteraction: Bool, reportErrors: Bool) {
        do {
            let stored = try passwordStore.loadPassword(allowUserInteraction: allowUserInteraction) ?? ""
            isLoadingStoredPassword = true
            password = stored
            isLoadingStoredPassword = false
        } catch {
            Log.storage.error("Could not read the saved password: \(error.localizedDescription, privacy: .public)")
            if reportErrors {
                errorMessage = "Your saved password could not be read from the Keychain. \(FreshRSSError.keychain(error.localizedDescription).localizedDescription)"
            }
        }
        hasStoredPassword = !password.isEmpty
    }

    var isConfigured: Bool {
        !serverURL.isEmpty && !username.isEmpty && (!password.isEmpty || hasStoredPassword)
    }

    var unreadCount: Int {
        items.filter { !isMarkedRead($0) }.count
    }

    /// What the list shows: the chosen feed, narrowed by the search text.
    var displayedItems: [FeedItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let feedIDs = selectedFeedIDs
        return items.filter { item in
            let inFeed = feedIDs.map { item.subscriptionID.map($0.contains) ?? false } ?? true
            return inFeed && (query.isEmpty || Self.matchesSearch(item, query: query))
        }
    }

    /// The feeds the list is narrowed to: one feed, every feed in a category, or `nil` for all.
    private var selectedFeedIDs: Set<String>? {
        selectedSubscriptionID.map(feedIDs(in:))
    }

    private func feedIDs(in scope: String) -> Set<String> {
        guard scope.hasPrefix(FeedSubscription.categoryPrefix) else { return [scope] }
        return Set(subscriptions.filter { $0.categoryID == scope }.map(\.id))
    }

    /// What the menu calls the selection: the feed's or the category's name.
    var selectionTitle: String? {
        guard let selectedSubscriptionID else { return nil }
        if selectedSubscriptionID.hasPrefix(FeedSubscription.categoryPrefix) {
            return subscriptions.first { $0.categoryID == selectedSubscriptionID }?.categoryLabel
        }
        return subscriptions.first { $0.id == selectedSubscriptionID }?.title
    }

    func unreadCount(forFeed id: String) -> Int {
        unreadCounts[id] ?? 0
    }

    var displayedUnreadCount: Int {
        displayedItems.filter { !isMarkedRead($0) }.count
    }

    private static func matchesSearch(_ item: FeedItem, query: String) -> Bool {
        item.title.lowercased().contains(query)
            || item.publication.lowercased().contains(query)
            || (item.author?.lowercased().contains(query) ?? false)
    }

    var normalizedServerURL: String {
        FreshRSSServerURL.normalize(serverURL)
    }

    func isMarkedRead(_ item: FeedItem) -> Bool {
        if let pendingReadStatus = pendingReadChanges[item.id] {
            return pendingReadStatus
        }
        return item.isRead || locallyReadItemIDs.contains(item.id)
    }

    /// Asked for by every row on every render, so it is worked out once per account.
    private var skippedAccount: String {
        if let cachedSkippedAccount { return cachedSkippedAccount }
        let account = SkippedItems.accountKey(serverURL: normalizedServerURL, username: username)
        cachedSkippedAccount = account
        return account
    }

    func isSkipped(_ item: FeedItem) -> Bool {
        !isMarkedRead(item) && skippedItems.contains(item.id, account: skippedAccount)
    }

    func markSkipped(_ item: FeedItem) {
        guard !isMarkedRead(item), !isSkipped(item) else { return }
        let account = skippedAccount
        skippedItems.insert(item.id, account: account)
        // A full list drops its oldest article at once.
        guard skippedItems.contains(item.id, account: account) else { return }
        queueSkippedItemChanges([item.id], isSkipped: true, account: account)
    }

    private func clearSkipped(_ ids: [String], account: String) {
        let skippedIDs = ids.filter { skippedItems.contains($0, account: account) }
        guard !skippedIDs.isEmpty else { return }
        skippedItems.remove(skippedIDs, account: account)
        queueSkippedItemChanges(skippedIDs, isSkipped: false, account: account)
    }

    private func queueSkippedItemChanges(_ ids: [String], isSkipped: Bool, account: String) {
        var changes = pendingSkippedItemChanges[account] ?? [:]
        for id in ids {
            changes[id] = isSkipped
        }
        pendingSkippedItemChanges[account] = changes
        scheduleDelayedSkippedItemsSync(for: account)
    }

    /// The first change starts the wait; later ones ride along.
    private func scheduleDelayedSkippedItemsSync(for account: String) {
        guard skippedSyncDelayTask == nil else { return }
        let delay = skippedSyncDelay
        skippedSyncDelayTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.skippedSyncDelayTask = nil
            self.scheduleSkippedItemsSync(for: account)
        }
    }

    /// Sends waiting skipped labels now, as the app is about to be left.
    func flushSkippedItems() {
        guard skippedSyncDelayTask != nil else { return }
        skippedSyncDelayTask?.cancel()
        skippedSyncDelayTask = nil
        scheduleSkippedItemsSync(for: skippedAccount)
        #if os(iOS)
        // Keeps the app running long enough for CloudKit to answer.
        let sync = skippedItemsSyncTask
        var background = UIBackgroundTaskIdentifier.invalid
        background = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
        Task {
            await sync?.value
            guard background != .invalid else { return }
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
        #endif
    }

    private func scheduleSkippedItemsSync(for account: String) {
        guard skippedItemsSyncTask == nil else { return }
        skippedItemsSyncTask = Task { @MainActor [weak self] in
            await self?.synchronizeSkippedItems(for: account)
        }
    }

    private func synchronizeSkippedItems(for account: String) async {
        defer { skippedItemsSyncTask = nil }

        while true {
            let changes = pendingSkippedItemChanges[account] ?? [:]
            let isInitialSync = !cloudSyncedSkippedAccounts.contains(account)
            guard
                let syncedIDs = await cloudKitSync.synchronizeSkippedItems(
                    account: account,
                    localIDs: Set(skippedItems.accounts[account] ?? []),
                    changes: changes,
                    isInitialSync: isInitialSync
                )
            else {
                return
            }

            cloudSyncedSkippedAccounts.insert(account)
            skippedItems.replace(syncedIDs, account: account)

            var remainingChanges = pendingSkippedItemChanges[account] ?? [:]
            for (id, value) in changes where remainingChanges[id] == value {
                remainingChanges.removeValue(forKey: id)
            }
            if remainingChanges.isEmpty {
                pendingSkippedItemChanges.removeValue(forKey: account)
                return
            }
            pendingSkippedItemChanges[account] = remainingChanges
        }
    }

    var autoRefreshInterval: TimeInterval {
        TimeInterval(Self.clampAutoRefreshInterval(autoRefreshIntervalMinutes)) * 60
    }

    func shouldAutoSync(now: Date = .now) -> Bool {
        guard autoRefreshEnabled, isConfigured, !isLoading else { return false }
        guard let lastSyncDate else { return true }
        return now.timeIntervalSince(lastSyncDate) >= autoRefreshInterval
    }

    /// Coming back to the app after a few minutes away refreshes at once, even when the interval is longer.
    static let foregroundRefreshAge: TimeInterval = 5 * 60

    func shouldSyncOnForeground(now: Date = .now) -> Bool {
        guard autoRefreshEnabled, isConfigured, !isLoading else { return false }
        guard let lastSyncDate else { return true }
        return now.timeIntervalSince(lastSyncDate) >= min(autoRefreshInterval, Self.foregroundRefreshAge)
    }

    /// What iOS runs when it wakes the app in the background: sync, then ask to be woken again.
    func refreshInBackground() async {
        defer { scheduleBackgroundRefresh() }
        guard autoRefreshEnabled, isConfigured else { return }
        // The whole list, whatever feed is chosen: it is what the cache holds and what opens next.
        await syncCurrentMode(ignoringSelection: true)
    }

    func scheduleBackgroundRefresh() {
        #if os(iOS)
        guard autoRefreshEnabled, isConfigured, !AppBootstrap.isRunningTests, !AppBootstrap.isDemoMode else { return }
        BackgroundRefresh.schedule(after: autoRefreshInterval)
        #endif
    }

    private static func clampAutoRefreshInterval(_ minutes: Int) -> Int {
        min(max(minutes, 1), 240)
    }

    private static func clampArticleThumbnailSize(_ size: Int) -> Int {
        min(max(size, 24), 72)
    }

    private func persistSetting(_ value: String, forKey key: String) {
        store.saveString(value, forKey: key, syncToCloud: !isApplyingCloudSync)
    }

    private func persistSetting(_ value: Bool, forKey key: String) {
        store.defaults.set(value, forKey: key)
    }

    private func persistSetting(_ value: Int, forKey key: String) {
        store.defaults.set(value, forKey: key)
    }

    private func applyCloudSyncedConnectionInfo(changedKeys: [String]) {
        guard changedKeys.contains(StorageKeys.serverURL) || changedKeys.contains(StorageKeys.username) else {
            return
        }

        var shouldRefreshPasswordState = false

        if let cloudServerURL = store.cloudString(forKey: StorageKeys.serverURL), cloudServerURL != serverURL {
            shouldRefreshPasswordState = true
            isApplyingCloudSync = true
            serverURL = cloudServerURL
            isApplyingCloudSync = false
        }

        if let cloudUsername = store.cloudString(forKey: StorageKeys.username), cloudUsername != username {
            shouldRefreshPasswordState = true
            isApplyingCloudSync = true
            username = cloudUsername
            isApplyingCloudSync = false
        }

        if shouldRefreshPasswordState {
            hasStoredPassword = !password.isEmpty
            Task { await authenticateSilently() }
        }
    }

    /// New, Today or Archive, for every feed. The title menu, the rail and ⌘1 to ⌘3 all choose through here.
    func show(_ mode: SidebarMode) {
        selectedSubscriptionID = nil
        sidebarMode = mode
    }

    // MARK: - Authentication

    /// Syncs with the saved session, signing in only when there is none.
    func authenticateSilently() async {
        if restoreSession() {
            await syncCurrentMode()
            return
        }
        await authenticate(syncAfterLogin: true, allowUserInteraction: false, reportErrors: false)
    }

    /// A sign-in the person asked for: always a new session, and the feed list with it.
    func authenticate() async {
        subscriptionsFetchedAt = nil
        await authenticate(syncAfterLogin: true, allowUserInteraction: true, reportErrors: true)
    }

    private func authenticate(syncAfterLogin: Bool, allowUserInteraction: Bool, reportErrors: Bool) async {
        if password.isEmpty {
            loadStoredPassword(allowUserInteraction: allowUserInteraction, reportErrors: reportErrors)
        }

        guard isConfigured else {
            if reportErrors {
                errorMessage = FreshRSSError.notConfigured.errorDescription
            }
            return
        }

        if reportErrors {
            errorMessage = nil
        }

        guard let loginURL = client.gReaderURL(["accounts", "ClientLogin"]) else {
            if reportErrors {
                errorMessage = FreshRSSError.invalidServerURL.errorDescription
            }
            return
        }
        let account = skippedAccount
        do {
            let token = try await signIn()
            // Another account was chosen while the server was answering.
            guard account == skippedAccount else { return }
            authToken = token
            isAuthenticated = true
            passwordStore.saveToken("\(account)\n\(token)")
            if syncAfterLogin {
                await syncCurrentMode()
            }
        } catch {
            guard account == skippedAccount else { return }
            authToken = nil
            isAuthenticated = false
            Log.network.error("Login failed: \(error.localizedDescription, privacy: .public)")
            if reportErrors {
                errorMessage = Self.loginErrorMessage(for: error, host: loginURL.host)
            }
        }
    }

    private func signIn() async throws -> String {
        let credentials = [skippedAccount, password]
        if let loginTask, loginCredentials == credentials {
            return try await loginTask.value
        }
        let client = client
        let username = username
        let password = password
        let task = Task { try await client.login(username: username, password: password) }
        loginTask = task
        loginCredentials = credentials
        defer { if loginTask == task { loginTask = nil } }
        return try await task.value
    }

    /// Takes up the session in memory or the one saved by an earlier launch.
    private func restoreSession() -> Bool {
        if authToken != nil { return true }
        let saved = passwordStore.loadToken()?.split(separator: "\n").map(String.init) ?? []
        guard isConfigured, saved.count == 2, saved[0] == skippedAccount else { return false }
        authToken = saved[1]
        isAuthenticated = true
        return true
    }

    static func loginErrorMessage(for error: Error, host: String?) -> String {
        let host = host ?? "(unknown host)"
        switch (error as? URLError)?.code {
        case .cannotFindHost:
            if host.contains(".vpn.") {
                return "Network error: Could not resolve host '\(host)'. VPN DNS is likely unavailable. Confirm your VPN is connected and DNS is routed through it, then retry."
            }
            return "Network error: Could not resolve host '\(host)'. Verify the server URL host and DNS reachability."
        case .dnsLookupFailed:
            return "Network error: DNS lookup failed for '\(host)'. Check VPN/DNS settings and retry."
        default:
            if let freshRSSError = error as? FreshRSSError {
                return freshRSSError.errorDescription ?? freshRSSError.localizedDescription
            }
            return FreshRSSError.networkError(error.localizedDescription).errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - Fetch items

    /// Syncs the list for the chosen mode, asking the server for the chosen feed or category alone. A refresh asked for
    /// `byHand` downloads every article again, so a publisher's edits appear, and the feed list with them.
    func syncCurrentMode(ignoringSelection: Bool = false, byHand: Bool = false) async {
        if byHand {
            subscriptionsFetchedAt = nil
        }
        scheduleSkippedItemsSync(for: skippedAccount)
        let mode = sidebarMode
        let scope = ignoringSelection ? nil : selectedSubscriptionID
        if let fetchTask, fetchingMode == mode, fetchingScope == scope, fetchingByHand || !byHand {
            await fetchTask.value
            return
        }

        fetchTask?.cancel()
        Task { await showCachedItems(for: mode, scope: scope) }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.fetchItems(for: mode, scope: scope, byHand: byHand)
        }
        fetchTask = task
        fetchingMode = mode
        fetchingScope = scope
        fetchingByHand = byHand
        await task.value
        if fetchTask == task {
            fetchTask = nil
            fetchingMode = nil
            fetchingScope = nil
        }
    }

    /// A refresh the person asked for, held long enough to read as one when the server answers at once.
    func refreshCurrentMode(minimumDuration: Duration = .milliseconds(800)) async {
        let started = ContinuousClock.now
        await syncCurrentMode(byHand: true)
        let remaining = minimumDuration - (ContinuousClock.now - started)
        if remaining > .zero {
            try? await Task.sleep(for: remaining)
        }
    }

    func fetchSubscriptions() async {
        guard let token = authToken else { return }
        do {
            subscriptions = try await client.fetchSubscriptions(authToken: token)
            subscriptionsFetchedAt = Date()
        } catch {
            // The filter menu keeps the previous list; reading is unaffected.
            Log.network.error("Could not load subscriptions: \(error.localizedDescription, privacy: .public)")
        }
        await refreshUnreadCounts()
    }

    func refreshUnreadCounts() async {
        guard let token = authToken else { return }
        do {
            unreadCounts = try await client.fetchUnreadCounts(authToken: token)
            hasUnreadCounts = true
        } catch {
            // The menu keeps the previous counts; reading is unaffected.
            Log.network.error("Could not load unread counts: \(error.localizedDescription, privacy: .public)")
        }
        await saveSubscriptionCache()
    }

    /// What follows a sync: the counts every time, the feed list when it is old or the counts name a feed it lacks.
    private func refreshFeedsAfterSync() async {
        // The saved feed list and its age are read first.
        await restoreTask?.value
        if let subscriptionsFetchedAt, Date().timeIntervalSince(subscriptionsFetchedAt) < Self.subscriptionsMaxAge {
            await refreshUnreadCounts()
            let known = Set(subscriptions.map(\.id))
            guard unreadCounts.keys.contains(where: { $0.hasPrefix("feed/") && !known.contains($0) }) else { return }
        }
        await fetchSubscriptions()
    }

    /// Reading changes the counts; ask for them again once the taps have settled.
    private func scheduleUnreadCountsRefresh() {
        unreadCountsTask?.cancel()
        unreadCountsTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await self?.refreshUnreadCounts()
        }
    }

    // MARK: - Offline cache

    private func restoreCachedState() async {
        guard !serverURL.isEmpty else { return }
        let cache = store.cache
        let account = skippedAccount
        let snapshot = await Task.detached(priority: .userInitiated) { cache.loadSubscriptions(account: account) }.value
        if let snapshot, subscriptions.isEmpty, !hasUnreadCounts {
            subscriptions = snapshot.subscriptions
            unreadCounts = snapshot.unreadCounts
            hasUnreadCounts = true
            subscriptionsFetchedAt = snapshot.subscriptionsFetchedAt
        }
        let metadata = await Task.detached(priority: .utility) { cache.loadTechmemeMetadata(account: account) }.value
        techmemeMetadataCache.merge(metadata ?? [:]) { current, _ in current }
        await showCachedItems(for: sidebarMode)
    }

    /// Puts the last synced copy of `mode` on screen while the real sync runs, unless that sync has already answered.
    private func showCachedItems(for mode: SidebarMode, scope: String? = nil) async {
        guard store.cache.isEnabled, scope == nil, itemsMode != mode || itemsScope != nil || items.isEmpty else { return }
        let revision = itemsRevision
        let cache = store.cache
        let account = skippedAccount
        let cached = await Task.detached(priority: .userInitiated) { cache.loadItems(mode: mode, account: account) }.value
        guard let cached, revision == itemsRevision, sidebarMode == mode, selectedSubscriptionID == nil else { return }
        savedItems[mode] = cached
        items = cached
        itemsMode = mode
        itemsScope = nil
        itemsRevision += 1
    }

    private func saveItemCache(_ itemsToSave: [FeedItem], mode: SidebarMode, account: String) async {
        let cache = store.cache
        guard cache.isEnabled, savedItems[mode] != itemsToSave else { return }
        savedItems[mode] = itemsToSave
        await Task.detached(priority: .utility) { cache.saveItems(itemsToSave, mode: mode, account: account) }.value
    }

    private func saveSubscriptionCache() async {
        let cache = store.cache
        guard cache.isEnabled, hasUnreadCounts || !subscriptions.isEmpty else { return }
        let snapshot = SubscriptionSnapshot(
            subscriptions: subscriptions, unreadCounts: unreadCounts, subscriptionsFetchedAt: subscriptionsFetchedAt)
        let account = skippedAccount
        await Task.detached(priority: .utility) { cache.saveSubscriptions(snapshot, account: account) }.value
    }

    /// Writes the list again with what was read in the meantime, so a relaunch without a connection shows the same read state.
    private func scheduleItemCacheSave() {
        guard store.cache.isEnabled, itemsScope == nil else { return }
        cacheSaveTask?.cancel()
        cacheSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            let snapshot = self.items.map { item -> FeedItem in
                var copy = item
                copy.isRead = self.isMarkedRead(item)
                return copy
            }
            await self.saveItemCache(snapshot, mode: self.itemsMode, account: self.skippedAccount)
        }
    }

    private func fetchItems(for mode: SidebarMode, scope: String?, byHand: Bool, allowReauthentication: Bool = true) async {
        let archiveLimit = 1_000
        let unreadLimit = 10_000
        let account = skippedAccount
        fetchGeneration += 1
        let generation = fetchGeneration

        guard let token = await ensureAuthenticationToken() else {
            guard generation == fetchGeneration else { return }
            isLoading = false
            hasCompletedSync = true
            syncErrorMessage = errorMessage ?? "Could not connect to FreshRSS."
            return
        }
        guard generation == fetchGeneration, !Task.isCancelled else { return }

        isLoading = true
        errorMessage = nil
        syncErrorMessage = nil
        defer {
            if generation == fetchGeneration {
                isLoading = false
                hasCompletedSync = true
            }
        }

        // Send what is queued first, so the server's answer already has it.
        let unsentCount = await sendPendingReadChanges()
        guard generation == fetchGeneration, !Task.isCancelled else { return }
        readChangesDuringFetch = pendingReadChanges

        do {
            let todayCutoff = mapper.todayModeCutoffDate()
            let refs = try await fetchItemIDs(
                token: token, stream: scope, unreadOnly: mode == .new, since: mode == .today ? todayCutoff : nil,
                limit: mode == .archive ? archiveLimit : mode == .new ? unreadLimit : nil)
            // New is unread by definition; the other lists ask which of theirs are.
            var unreadIDs: Set<String>?
            // Refs past a capped unread list's end: whether they are unread isn't known.
            var unknownReadState: Set<String> = []
            if mode != .new {
                let unreadCap = mode == .archive ? archiveLimit : nil
                let unread = try await fetchItemIDs(
                    token: token, stream: scope, unreadOnly: true, since: mode == .today ? todayCutoff : nil, limit: unreadCap)
                unreadIDs = Set(unread.map(GReaderItemIDsResponse.itemID(forRef:)))
                // Both lists are newest first, so the cap only matters if articles arrived between the two requests.
                if let unreadCap, unread.count >= unreadCap, let last = unread.last, let end = refs.firstIndex(of: last) {
                    unknownReadState = Set(refs[(end + 1)...].map(GReaderItemIDsResponse.itemID(forRef:)))
                }
            }
            let ids = refs.map(GReaderItemIDsResponse.itemID(forRef:))
            let known = byHand ? [:] : await knownItems(for: ids, mode: mode, account: account)

            var fetchedItems: [GReaderItem] = []
            let missing = zip(refs, ids).filter { known[$0.1] == nil }.map(\.0)
            for start in stride(from: 0, to: missing.count, by: 100) {
                let batch = Array(missing[start..<min(start + 100, missing.count)])
                fetchedItems += try await client.fetchItems(authToken: token, ids: batch)
            }

            // The server's read state wins over the copy already held.
            let keptItems = ids.compactMap { id -> FeedItem? in
                guard var item = known[id] else { return nil }
                if !unknownReadState.contains(id) {
                    item.isRead = unreadIDs.map { !$0.contains(id) } ?? false
                }
                return item
            }

            // Mapping runs a handful of regular expressions over every article's HTML; keep that off the main actor.
            let mapper = mapper
            let rawItems = fetchedItems
            let deduplicatedItems = await Task.detached(priority: .userInitiated) {
                var mapped = keptItems + rawItems.compactMap(mapper.makeFeedItem(from:))
                if mode == .today {
                    mapped = mapped.filter { $0.publishedDate >= todayCutoff }
                }
                return mapper.deduplicated(items: mapped)
            }.value

            // A newer sync (another mode, say) has taken over; its result is the one to show.
            guard generation == fetchGeneration, !Task.isCancelled else { return }

            var syncedItems = mode == .archive ? Array(deduplicatedItems.prefix(archiveLimit)) : deduplicatedItems
            syncedItems = syncedItems.map(applyingSavedTechmemeMetadata)
            for index in syncedItems.indices {
                if let isRead = readChangesDuringFetch[syncedItems[index].id] {
                    syncedItems[index].isRead = isRead
                }
            }
            clearSkipped(syncedItems.filter(\.isRead).map(\.id), account: account)
            let listed = mode == itemsMode ? keepingSelection(in: syncedItems, mode: mode, scope: scope) : syncedItems
            if items != listed {
                items = listed
            }
            itemsMode = mode
            itemsScope = scope
            itemsRevision += 1

            attemptedTechmemeIDs = []
            scheduleTechmemeEnrichment()
            lastSyncDate = Date()
            if !locallyReadItemIDs.isEmpty {
                locallyReadItemIDs.removeAll()
            }
            if unsentCount > 0 {
                errorMessage = "\(unsentCount) read update(s) are waiting to sync."
            }

            if scope == nil {
                await saveItemCache(syncedItems, mode: mode, account: account)
            }
            // The menu's counts and feeds move with every sync; a failure here leaves the list as synced.
            await refreshFeedsAfterSync()

        } catch {
            guard generation == fetchGeneration, !Task.isCancelled, !error.isCancellation else { return }
            // The server no longer accepts the token (a changed password, say): sign in again once.
            if allowReauthentication, case FreshRSSError.serverError(401) = error {
                authToken = nil
                actionToken = nil
                isAuthenticated = false
                passwordStore.saveToken(nil)
                await fetchItems(for: mode, scope: scope, byHand: byHand, allowReauthentication: false)
                return
            }
            Log.sync.error("Feed sync failed: \(error.localizedDescription, privacy: .public)")
            let message = "Failed to load items: \(error.localizedDescription)"
            errorMessage = message
            syncErrorMessage = message
        }
    }

    /// A selected article the server no longer lists (in New, because opening it marked it read) stays in its place.
    /// A background refresh syncs the whole list while a feed stays chosen, so a change of `scope` alone drops nothing
    /// that belongs to the list being synced.
    private func keepingSelection(in synced: [FeedItem], mode: SidebarMode, scope: String?) -> [FeedItem] {
        var result = synced
        let listed = Set(synced.map(\.id))
        let feedIDs = scope.map(feedIDs(in:))
        func belongs(_ item: FeedItem) -> Bool {
            guard scope != itemsScope, let feedIDs else { return true }
            return item.subscriptionID.map(feedIDs.contains) ?? false
        }
        for var item in items where retainedItemIDs.contains(item.id) && !listed.contains(item.id) && belongs(item) {
            item.isRead = readChangesDuringFetch[item.id] ?? (mode == .new || isMarkedRead(item))
            let index = result.firstIndex { $0.publishedDate < item.publishedDate } ?? result.endIndex
            result.insert(item, at: index)
        }
        return result
    }

    /// Every article ID the server lists, newest first, up to `limit`.
    private func fetchItemIDs(token: String, stream: String?, unreadOnly: Bool, since: Date?, limit: Int? = nil) async throws -> [String] {
        // A server that keeps handing back a continuation would otherwise page forever.
        let maxPages = 100
        var ids: [String] = []
        var continuation: String?
        var pageCount = 0
        repeat {
            let response = try await client.fetchItemIDs(
                authToken: token, stream: stream, unreadOnly: unreadOnly, since: since, continuation: continuation)
            ids += response.itemRefs.map(\.id)
            pageCount += 1
            let previous = continuation
            continuation = response.continuation
            if let limit, ids.count >= limit {
                break
            }
            if pageCount >= maxPages || continuation == previous || response.itemRefs.isEmpty {
                continuation = nil
            }
        } while continuation != nil

        var seen = Set<String>()
        let unique = ids.filter { seen.insert($0).inserted }
        return limit.map { Array(unique.prefix($0)) } ?? unique
    }

    /// Articles already held, so their content isn't downloaded again: what is on screen, then the saved copy of this list.
    private func knownItems(for ids: [String], mode: SidebarMode, account: String) async -> [String: FeedItem] {
        var known = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let cache = store.cache
        guard cache.isEnabled, ids.contains(where: { known[$0] == nil }) else { return known }
        let cached = await Task.detached(priority: .userInitiated) { cache.loadItems(mode: mode, account: account) }.value
        for item in cached ?? [] where known[item.id] == nil {
            known[item.id] = item
        }
        return known
    }

    // MARK: - Mark as read

    func markAsRead(_ item: FeedItem) async {
        await markAsRead([item])
    }

    func markAsRead(_ selectedItems: [FeedItem]) async {
        let itemIDs = selectedItems.filter { !isMarkedRead($0) }.map(\.id)
        guard !itemIDs.isEmpty else { return }
        applyLocalReadState(itemIDs, isRead: true)

        await serializeReadAction {
            guard await self.ensureAuthenticationToken() != nil else {
                self.errorMessage = "Read updates are waiting for a FreshRSS connection."
                return
            }

            let succeededIDs = await self.performReadActions(itemIDs, isRead: true)
            self.settleReadChanges(succeededIDs, isRead: true)
            self.locallyReadItemIDs.subtract(Set(itemIDs).subtracting(succeededIDs))

            let failedCount = itemIDs.count - succeededIDs.count
            if failedCount > 0 {
                self.errorMessage = "\(failedCount) read update(s) are waiting to sync."
            }
        }
    }

    func markAsUnread(_ item: FeedItem) async {
        await markAsUnread([item])
    }

    func markAsUnread(_ selectedItems: [FeedItem]) async {
        let readItems = selectedItems.filter { isMarkedRead($0) }
        guard !readItems.isEmpty else { return }
        let itemIDs = readItems.map(\.id)
        applyLocalReadState(itemIDs, isRead: false)

        let succeededIDs = await sendReadChange(itemIDs, isRead: false)
        guard let succeededIDs else { return }

        // A sync never runs inside a queued update: it waits for the queue itself.
        if !succeededIDs.isEmpty && readItems.contains(where: { $0.isRead }) {
            await syncCurrentMode()
        }
        reportWaiting(itemIDs.count - succeededIDs.count, "unread")
    }

    /// Marks what the list shows (the chosen feed, narrowed by search) as read, and offers to take it back.
    func markAllAsRead() async {
        let itemIDs = displayedItems.filter { !isMarkedRead($0) }.map(\.id)
        guard !itemIDs.isEmpty else {
            await syncCurrentMode()
            return
        }
        readUndo = ReadUndo(itemIDs: itemIDs)
        await markInBulk(itemIDs, isRead: true)
    }

    func markAllAsUnread() async {
        let itemIDs = displayedItems.filter { isMarkedRead($0) }.map(\.id)
        guard !itemIDs.isEmpty else {
            await syncCurrentMode()
            return
        }
        readUndo = ReadUndo(itemIDs: itemIDs, markedRead: false)
        await markInBulk(itemIDs, isRead: false)
    }

    func undoMarkAll() async {
        guard let undo = readUndo else { return }
        readUndo = nil
        await markInBulk(undo.itemIDs, isRead: !undo.markedRead)
    }

    func dismissReadUndo() {
        readUndo = nil
    }

    private func markInBulk(_ itemIDs: [String], isRead: Bool) async {
        applyLocalReadState(itemIDs, isRead: isRead)
        guard let succeededIDs = await sendReadChange(itemIDs, isRead: isRead) else { return }
        await syncCurrentMode()
        reportWaiting(itemIDs.count - succeededIDs.count, isRead ? "read" : "unread")
    }

    /// Queues the change behind earlier ones and sends it; `nil` when there is no connection to send it over.
    private func sendReadChange(_ itemIDs: [String], isRead: Bool) async -> Set<String>? {
        var result: Set<String>?
        await serializeReadAction {
            guard await self.ensureAuthenticationToken() != nil else {
                self.errorMessage = "\(isRead ? "Read" : "Unread") updates are waiting for a FreshRSS connection."
                return
            }
            let succeededIDs = await self.performReadActions(itemIDs, isRead: isRead)
            self.settleReadChanges(succeededIDs, isRead: isRead)
            if isRead {
                self.locallyReadItemIDs.subtract(Set(itemIDs).subtracting(succeededIDs))
            }
            result = succeededIDs
        }
        return result
    }

    private func reportWaiting(_ count: Int, _ kind: String) {
        guard count > 0 else { return }
        errorMessage = "\(count) \(kind) update(s) are waiting to sync."
    }

    /// Sends the changes made offline or refused earlier.
    /// Returns how many the server did not accept.
    private func sendPendingReadChanges() async -> Int {
        guard !pendingReadChanges.isEmpty else { return 0 }
        var failed = 0

        await serializeReadAction {
            for isRead in [true, false] {
                let itemIDs = self.pendingReadChanges.filter { $0.value == isRead }.map(\.key)
                guard !itemIDs.isEmpty else { continue }

                let succeededIDs = await self.performReadActions(itemIDs, isRead: isRead)
                failed += itemIDs.count - succeededIDs.count
                self.settleReadChanges(succeededIDs, isRead: isRead)
                if isRead {
                    self.locallyReadItemIDs.formUnion(succeededIDs)
                } else {
                    self.locallyReadItemIDs.subtract(succeededIDs)
                }
            }
        }
        return failed
    }

    /// Shows the change at once and records it so it survives a failed update or a relaunch.
    /// The queue is written to disk with each change, so it is changed in one step.
    private func applyLocalReadState(_ itemIDs: [String], isRead: Bool) {
        var changes = pendingReadChanges
        for itemID in itemIDs {
            changes[itemID] = isRead
            readChangesDuringFetch[itemID] = isRead
        }
        pendingReadChanges = changes

        if isRead {
            locallyReadItemIDs.formUnion(itemIDs)
        } else {
            locallyReadItemIDs.subtract(itemIDs)
        }
    }

    /// Drops the queued changes the server accepted. One that has been reversed since (read, then unread) stays queued.
    private func settleReadChanges(_ succeededIDs: Set<String>, isRead: Bool) {
        guard !succeededIDs.isEmpty else { return }
        var changes = pendingReadChanges
        for itemID in succeededIDs where changes[itemID] == isRead {
            changes.removeValue(forKey: itemID)
        }
        if changes.count != pendingReadChanges.count {
            pendingReadChanges = changes
        }
        if isRead {
            clearSkipped(Array(succeededIDs), account: skippedAccount)
        }
        scheduleItemCacheSave()
        scheduleUnreadCountsRefresh()
    }

    private func serializeReadAction(_ work: @escaping @MainActor () async -> Void) async {
        queuedReadActions += 1
        isUpdatingReadStatus = true
        let previous = readActionTail
        let task = Task { @MainActor in
            await previous?.value
            await work()
        }
        readActionTail = task
        await task.value
        queuedReadActions -= 1
        isUpdatingReadStatus = queuedReadActions > 0
    }

    private func performReadActions(_ itemIDs: [String], isRead: Bool) async -> Set<String> {
        guard !itemIDs.isEmpty else { return [] }
        if actionToken == nil {
            actionToken = await fetchActionToken()
        }

        let initiallySucceeded = await sendReadActions(itemIDs, isRead: isRead)
        let failedIDs = itemIDs.filter { !initiallySucceeded.contains($0) }
        guard !failedIDs.isEmpty else { return initiallySucceeded }

        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return initiallySucceeded }
        actionToken = await fetchActionToken()
        let retriedSucceeded = await sendReadActions(failedIDs, isRead: isRead)
        return initiallySucceeded.union(retriedSucceeded)
    }

    private func sendReadActions(_ itemIDs: [String], isRead: Bool) async -> Set<String> {
        guard let authToken, let actionToken else { return [] }

        let outcomes = await client.setReadState(
            itemIDs: itemIDs,
            isRead: isRead,
            authToken: authToken,
            actionToken: actionToken
        )
        if outcomes.values.contains(.actionTokenRejected) {
            self.actionToken = nil
        }
        return Set(outcomes.filter { $0.value == .succeeded }.keys)
    }

    private func fetchActionToken() async -> String? {
        guard let authToken else { return nil }
        do {
            return try await client.fetchActionToken(authToken: authToken)
        } catch {
            Log.network.error("Could not fetch an action token: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func ensureAuthenticationToken() async -> String? {
        if restoreSession() {
            return authToken
        }

        await authenticate(syncAfterLogin: false, allowUserInteraction: true, reportErrors: true)
        return authToken
    }

    // MARK: - Techmeme enrichment

    func itemAppeared(_ id: String) {
        visibleItemIDs.insert(id)
        scheduleTechmemeEnrichment()
    }

    func itemDisappeared(_ id: String) {
        visibleItemIDs.remove(id)
    }

    private func nextTechmemeItem() -> FeedItem? {
        items.first {
            visibleItemIDs.contains($0.id) && $0.techmemeURL != nil && !attemptedTechmemeIDs.contains($0.id)
                && mapper.needsTechmemeEnrichment($0)
        }
    }

    private func scheduleTechmemeEnrichment() {
        guard techmemeEnrichmentTask == nil, nextTechmemeItem() != nil else { return }
        techmemeEnrichmentTask = Task { [weak self] in
            await self?.enrichVisibleTechmemeItems()
        }
    }

    private func enrichVisibleTechmemeItems() async {
        var fetched = false
        while !Task.isCancelled, let item = nextTechmemeItem() {
            attemptedTechmemeIDs.insert(item.id)
            let known = techmemeMetadataCache.count
            let metadata = await resolveTechmemeMetadata(for: item.techmemeURL)
            guard !Task.isCancelled else { return }
            fetched = fetched || techmemeMetadataCache.count != known

            guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            let updated = mapper.applyingTechmemeMetadata(metadata, to: items[index])
            if mapper.hasDisplayChanges(original: items[index], updated: updated) {
                items[index] = updated
                scheduleItemCacheSave()
            }
        }
        guard !Task.isCancelled else { return }
        techmemeEnrichmentTask = nil
        if fetched {
            await saveTechmemeMetadata()
        }
    }

    private func applyingSavedTechmemeMetadata(to item: FeedItem) -> FeedItem {
        guard let url = item.techmemeURL, let metadata = techmemeMetadataCache[url.absoluteString] else { return item }
        let updated = mapper.applyingTechmemeMetadata(metadata, to: item)
        return mapper.hasDisplayChanges(original: item, updated: updated) ? updated : item
    }

    private func saveTechmemeMetadata() async {
        if techmemeMetadataCache.count > Self.techmemeCacheLimit {
            let listed = Set(items.compactMap { $0.techmemeURL?.absoluteString })
            techmemeMetadataCache = techmemeMetadataCache.filter { listed.contains($0.key) }
        }
        let cache = store.cache
        guard cache.isEnabled else { return }
        let metadata = techmemeMetadataCache
        let account = skippedAccount
        await Task.detached(priority: .utility) { cache.saveTechmemeMetadata(metadata, account: account) }.value
    }

    private func resolveTechmemeMetadata(for url: URL?) async -> TechmemeMetadata {
        guard let url, mapper.isTechmemeURL(url) else {
            return .empty
        }

        let cacheKey = url.absoluteString
        if let cached = techmemeMetadataCache[cacheKey] {
            return cached
        }
        guard isInForeground, !Power.shared.isLowPower else { return .empty }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        // Extra detail isn't worth cellular data or a Low Data Mode network.
        request.allowsExpensiveNetworkAccess = false
        request.allowsConstrainedNetworkAccess = false

        do {
            let (data, response) = try await transport.send(request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return .empty
            }

            guard let html = String(data: data, encoding: .utf8), !html.isEmpty else {
                return .empty
            }

            let parsed = mapper.parseTechmemeMetadata(from: html, pageURL: url)
            techmemeMetadataCache[cacheKey] = parsed
            return parsed
        } catch {
            Log.network.debug("Techmeme metadata unavailable: \(error.localizedDescription, privacy: .public)")
            return .empty
        }
    }
}

private extension Error {
    nonisolated var isCancellation: Bool {
        self is CancellationError || (self as? URLError)?.code == .cancelled
    }
}
