#if os(macOS)
import SDCUpdate
#endif
import SeferBrand
import SeferUI
import SwiftUI

struct FeedView: View {
    @EnvironmentObject var service: FreshRSSService
    @Binding var selectedItemIDs: Set<String>
    let openSettings: () -> Void
    let isSidebarVisible: Bool
    /// The iPhone's list is the whole screen, so its title is large and there is no chrome around it.
    let hasLargeTitle: Bool
    @Environment(\.brandTheme) private var theme
    @FocusState private var isSearchFocused: Bool
    @State private var visibleCount = 50
    @State private var revealTracker = RowRevealTracker()
    private static let pageSize = 50

    init(
        selectedItemIDs: Binding<Set<String>>,
        openSettings: @escaping () -> Void,
        isSidebarVisible: Bool = true,
        hasLargeTitle: Bool = false
    ) {
        self._selectedItemIDs = selectedItemIDs
        self.openSettings = openSettings
        self.isSidebarVisible = isSidebarVisible
        self.hasLargeTitle = hasLargeTitle
    }

    private var pageColor: Color { hasLargeTitle ? theme.background : theme.chrome }

    private struct SkipTrackingContext: Hashable {
        let mode: SidebarMode
        let subscriptionID: String?
        let searchText: String
    }

    private var skipTrackingContext: SkipTrackingContext {
        SkipTrackingContext(
            mode: service.sidebarMode,
            subscriptionID: service.selectedSubscriptionID,
            searchText: service.searchText
        )
    }

    private struct AnimatedDisplayState: Equatable {
        let selectedSubscriptionID: String?
        let isItemsEmpty: Bool
        let isShowingInitialLoad: Bool
    }

    /// Loading for the first time: nothing to show yet. A later refresh keeps whatever is on screen, so an empty list does not flash.
    private var isShowingInitialLoad: Bool {
        service.isLoading && !service.hasCompletedSync
    }

    private var animatedDisplayState: AnimatedDisplayState {
        AnimatedDisplayState(
            selectedSubscriptionID: service.selectedSubscriptionID,
            isItemsEmpty: service.items.isEmpty,
            isShowingInitialLoad: isShowingInitialLoad
        )
    }

    var body: some View {
        platformContent
            .onChange(of: service.sidebarMode, initial: false) { _, _ in
                visibleCount = Self.pageSize
                revealTracker.reset()
                Task { @MainActor in
                    selectedItemIDs.removeAll()
                    await service.syncCurrentMode()
                }
            }
            .onChange(of: service.searchText) { _, _ in visibleCount = Self.pageSize }
            .onReceive(NotificationCenter.default.publisher(for: .focusFeedSearch)) { _ in
                isSearchFocused = true
            }
            #if os(iOS)
        .background {
            // The Mac has this in the Feeds menu.
            Button("Search Articles") { isSearchFocused = true }
            .keyboardShortcut("k", modifiers: .command)
            .hidden()
        }
            #endif
            .onChange(of: service.selectedSubscriptionID) { _, _ in
                visibleCount = Self.pageSize
                revealTracker.reset()
                // The server answers for the chosen feed itself, so its older articles are reachable too.
                Task { @MainActor in await service.syncCurrentMode() }
            }
    }

    /// What the list shows (a menu to change it) and how much is unread, and search: above it on the Mac, below on iPhone and iPad.
    private var pageTitle: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            searchField
            #endif
            HStack(alignment: .center, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    FeedScopeMenu(font: hasLargeTitle ? BrandFont.pageTitle : BrandFont.toolbarTitle)
                        .environmentObject(service)
                    FeedCountsView()
                        .environmentObject(service)
                }
                Spacer(minLength: 8)
                #if os(macOS)
                HStack(spacing: 10) {
                    GlobalActionsButtons(openSettings: openSettings)
                        .environmentObject(service)
                }
                .headerControls()
                #endif
            }
            .padding(.leading, 18)
            .padding(.trailing, 14)
            .padding(.top, 8)
            .padding(.bottom, 8)
            #if os(iOS)
            searchField
            #endif
        }
    }

    private var searchField: some View {
        SearchField("Search articles", text: $service.searchText, focus: $isSearchFocused)
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
    }

    #if os(macOS)
    @State private var selectionAnchorID: String?

    private var syncFooter: some View {
        VStack(spacing: 0) {
            FeedSyncStatusView()
                .environmentObject(service)
            if !AppBootstrap.isDemoMode {
                UpdateStatusLine(.reader)
                    .padding(.horizontal, 6).padding(.bottom, 4)
            }
        }
    }

    /// The Mac's list draws its own rows (a `List` paints the selection in the system accent, which is hard to read behind text):
    /// a click selects, Command-click adds or removes, Shift-click selects a range, and the arrow keys and J/K step through.
    private func macFeedList(_ items: [FeedItem], hasMoreItems: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        let isSelected = selectedItemIDs.contains(item.id)
                        feedRow(item, index: index)
                            .lineRow(isSelected: isSelected, inset: 10, margin: 8)
                            .softAnimation(BrandMotion.quickFade, value: isSelected)
                            .onTapGesture { select(item, in: items) }
                            .id(item.id)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction(named: "Open") { select(item, in: items) }
                            .onAppear {
                                if hasMoreItems && item.id == items.last?.id { visibleCount += Self.pageSize }
                            }
                    }
                }
            }
            .onChange(of: selectedItemIDs) { _, ids in
                if ids.count == 1, let id = ids.first { proxy.scrollTo(id) }
            }
        }
    }

    private func select(_ item: FeedItem, in items: [FeedItem]) {
        let modifiers = NSEvent.modifierFlags
        if modifiers.contains(.command) {
            if selectedItemIDs.contains(item.id) { selectedItemIDs.remove(item.id) } else { selectedItemIDs.insert(item.id) }
            selectionAnchorID = item.id
        } else if modifiers.contains(.shift),
            let anchor = selectionAnchorID.flatMap({ id in items.firstIndex { $0.id == id } }),
            let target = items.firstIndex(where: { $0.id == item.id })
        {
            selectedItemIDs = Set(items[min(anchor, target)...max(anchor, target)].map(\.id))
        } else {
            selectedItemIDs = [item.id]
            selectionAnchorID = item.id
        }
    }
    #endif

    private func feedRow(_ item: FeedItem, index: Int) -> some View {
        FeedItemRow(
            item: item,
            isRead: service.isMarkedRead(item),
            isSkipped: service.isSkipped(item),
            loadImages: service.loadArticleImages,
            thumbnailSize: CGFloat(service.articleThumbnailSize),
            thumbnailAspectRatio: service.articleThumbnailAspectRatio,
            thumbnailDisplayMode: service.thumbnailDisplayMode
        )
        .softReveal(id: item.id, order: index, tracker: revealTracker)
        .reportsFeedVisibility(id: item.id)
        .onAppear { service.itemAppeared(item.id) }
        .onDisappear { service.itemDisappeared(item.id) }
        .contextMenu {
            FeedItemContextMenu(
                item: item,
                contextItems: contextSelection(for: item),
                onOpen: { selectedItemIDs = [item.id] }
            )
        }
    }

    @ViewBuilder
    private var platformContent: some View {
        VStack(spacing: 0) {
            pageTitle
            Group {
                if service.displayedItems.isEmpty && !isShowingInitialLoad {
                    let isNoMatch = !service.searchText.trimmingCharacters(in: .whitespaces).isEmpty && !service.items.isEmpty
                    platformFeedEmptyState(
                        isLoading: isShowingInitialLoad,
                        isRefreshing: service.isLoading,
                        errorMessage: service.items.isEmpty ? service.errorMessage : nil,
                        message: isNoMatch ? "No matches" : service.sidebarMode.emptyLabel,
                        isNoMatch: isNoMatch,
                        retry: { Task { await service.authenticate() } },
                        sync: { await service.refreshCurrentMode() }
                    )
                    .transition(.opacity)
                } else {
                    let allDisplayedItems = service.displayedItems
                    let visibleItems = Array(allDisplayedItems.prefix(visibleCount))
                    let lastVisibleID = visibleItems.last?.id
                    let hasMoreItems = visibleCount < allDisplayedItems.count
                    #if os(macOS)
                    macFeedList(visibleItems, hasMoreItems: hasMoreItems)
                        .modifier(
                            FeedSkipTracking(
                                itemIDs: visibleItems.map(\.id),
                                context: skipTrackingContext
                            ) { skippedIDs in
                                for item in visibleItems where skippedIDs.contains(item.id) {
                                    service.markSkipped(item)
                                }
                            }
                        )
                        .transition(.opacity)
                    #else
                    List(selection: $selectedItemIDs) {
                        Section {
                            ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                                let isRead = service.isMarkedRead(item)
                                feedRow(item, index: index)
                                    .tag(item.id)
                                    .listRowInsets(EdgeInsets(top: 10, leading: 18, bottom: 10, trailing: 18))
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(rowBackground(isSelected: selectedItemIDs.contains(item.id)))
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        ToggleItemReadStatusButton(item: item)
                                            .environmentObject(service)
                                            .tint(isRead ? Brand.warning : Brand.info)
                                    }
                                    .onAppear {
                                        if hasMoreItems && item.id == lastVisibleID {
                                            visibleCount += Self.pageSize
                                        }
                                    }
                            }
                        }
                        .listSectionSeparator(.hidden)
                    }
                    .modifier(
                        FeedSkipTracking(
                            itemIDs: visibleItems.map(\.id),
                            context: skipTrackingContext
                        ) { skippedIDs in
                            for item in visibleItems where skippedIDs.contains(item.id) {
                                service.markSkipped(item)
                            }
                        }
                    )
                    .platformFeedListStyle(background: pageColor)
                    .refreshable {
                        await service.refreshCurrentMode()
                    }
                    .transition(.opacity)
                    #endif
                }
            }
            .softAnimation(.viewTransition, value: animatedDisplayState)
            #if os(macOS)
            syncFooter
            #endif
        }
        .background(pageColor)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle("")
        #if os(iOS)
        .toolbar {
            // The icons stay neutral; the accent colour is for selection and emphasis, not for every control.
            ToolbarItemGroup(placement: .navigation) {
                OpenSettingsButton(openSettings: openSettings)
                .tint(Brand.foreground)
            }
            // On the Duo the top bar stacks them under Settings; its bottom bar keeps them apart, at the corner.
            ToolbarItemGroup(placement: PlatformCapabilities.isPhoneWithSquareScreen ? .bottomBar : .primaryAction) {
                SyncButton()
                .environmentObject(service)
                .tint(Brand.foreground)
                MarkAllAsReadButton()
                .environmentObject(service)
                .tint(Brand.foreground)
            }
        }
        .toolbarTitleDisplayMode(.inline)
        #endif
    }

    #if os(iOS)
    /// The quiet row's inset, rounded fill.
    private func rowBackground(isSelected: Bool) -> some View {
        RoundedRectangle(cornerRadius: BrandLayout.radiusMedium)
            .fill(isSelected ? theme.selected : .clear)
            .padding(.horizontal, 8)
            .padding(.vertical, 1)
            .background(pageColor)
    }
    #endif

    private func contextSelection(for item: FeedItem) -> [FeedItem] {
        if selectedItemIDs.contains(item.id) {
            let selected = service.displayedItems.filter { selectedItemIDs.contains($0.id) }
            if !selected.isEmpty {
                return selected
            }
        }
        return [item]
    }
}

private struct FeedViewPreviewContainer: View {
    @State private var selectedItemIDs: Set<String>
    @StateObject private var service: FreshRSSService

    init(preselectItem: Bool = false, preselectFeed: Bool = false) {
        let previewService = AppBootstrap.makePreviewService(itemCount: 10)

        if preselectItem,
            let firstID = PreviewSampleData.firstItemID(itemCount: 10)
        {
            _selectedItemIDs = State(initialValue: [firstID])
        } else {
            _selectedItemIDs = State(initialValue: [])
        }

        if preselectFeed {
            previewService.selectedSubscriptionID = previewService.items.first?.subscriptionID
        }

        _service = StateObject(wrappedValue: previewService)
    }

    var body: some View {
        NavigationStack {
            FeedView(
                selectedItemIDs: $selectedItemIDs,
                openSettings: {},
                isSidebarVisible: true
            )
            .environmentObject(service)
        }
    }
}

#Preview("FeedView") {
    #if os(macOS)
    FeedViewPreviewContainer()
        .frame(width: PreviewSampleData.previewFrame.width, height: PreviewSampleData.previewFrame.height)
    #else
    FeedViewPreviewContainer()
    #endif
}

#Preview("FeedView - Item Selected") {
    #if os(macOS)
    FeedViewPreviewContainer(preselectItem: true)
        .frame(width: PreviewSampleData.previewFrame.width, height: PreviewSampleData.previewFrame.height)
    #else
    FeedViewPreviewContainer(preselectItem: true)
    #endif
}

#Preview("FeedView - First Feed Selected") {
    #if os(macOS)
    FeedViewPreviewContainer(preselectFeed: true)
        .frame(width: PreviewSampleData.previewFrame.width, height: PreviewSampleData.previewFrame.height)
    #else
    FeedViewPreviewContainer(preselectFeed: true)
    #endif
}
