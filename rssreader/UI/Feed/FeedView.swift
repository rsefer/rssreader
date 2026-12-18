import SwiftUI

struct FeedView: View {
    @EnvironmentObject var service: FreshRSSService
    @Binding var selectedItemIDs: Set<String>
    let openSettings: () -> Void
	let isSidebarVisible: Bool
    @State private var searchText = ""
    @State private var visibleCount = 50
    private static let pageSize = 50

	init(
		selectedItemIDs: Binding<Set<String>>,
		openSettings: @escaping () -> Void,
		isSidebarVisible: Bool = true
	) {
		self._selectedItemIDs = selectedItemIDs
		self.openSettings = openSettings
		self.isSidebarVisible = isSidebarVisible
	}

	private var searchFieldPlacement: SearchFieldPlacement {
		.toolbar
	}

    private var selectedSubscription: FeedSubscription? {
        guard let id = service.selectedSubscriptionID else { return nil }
        return service.subscriptions.first { $0.id == id }
    }

    private var displayedItems: [FeedItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return service.items.filter { item in
            let matchesQuery = query.isEmpty || matchesSearch(item, query: query)
            let matchesSub = service.selectedSubscriptionID == nil || item.subscriptionID == service.selectedSubscriptionID
            return matchesQuery && matchesSub
        }
    }

    private var visibleItems: [FeedItem] {
        Array(displayedItems.prefix(visibleCount))
    }

    private struct SkipTrackingContext: Hashable {
        let mode: SidebarMode
        let subscriptionID: String?
        let searchText: String
    }

    private var skipTrackingContext: SkipTrackingContext {
        SkipTrackingContext(
            mode: service.sidebarMode,
            subscriptionID: service.selectedSubscriptionID,
            searchText: searchText
        )
    }

	private struct AnimatedDisplayState: Equatable {
		let selectedSubscriptionID: String?
		let isItemsEmpty: Bool
		let isLoading: Bool
	}

	private var animatedDisplayState: AnimatedDisplayState {
		AnimatedDisplayState(
			selectedSubscriptionID: service.selectedSubscriptionID,
			isItemsEmpty: service.items.isEmpty,
			isLoading: service.isLoading
		)
	}

    var body: some View {
        platformContent
            .onChange(of: service.sidebarMode, initial: false) { _, _ in
                visibleCount = Self.pageSize
                Task { @MainActor in
                    selectedItemIDs.removeAll()
                    await service.syncCurrentMode()
                }
            }
            .onChange(of: searchText) { _, _ in visibleCount = Self.pageSize }
            .onChange(of: service.selectedSubscriptionID) { _, _ in visibleCount = Self.pageSize }
    }

    #if os(macOS)
    @State private var selectionAnchorID: String?

    /// What the list shows (a menu to change it), how much is unread, and what can be done to the whole list; then search.
    private var pageTitle: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                FeedScopeMenu()
                    .environmentObject(service)
                FeedCountsView(short: true)
                    .environmentObject(service)
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    SyncButton()
                        .environmentObject(service)
                    MarkAllAsReadButton()
                        .environmentObject(service)
                    OpenSettingsButton(openSettings: openSettings)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.hoverIcon)
                .focusable(false)
                .focusEffectDisabled()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)
            searchField
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            Hairline()
        }
    }

    private var syncFooter: some View {
        VStack(spacing: 0) {
            Hairline()
            FeedSyncStatusView()
                .environmentObject(service)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Theme.secondary).accessibilityHidden(true)
            TextField("Search articles", text: $searchText)
                .textFieldStyle(.plain)
                .font(Theme.small)
            if !searchText.isEmpty {
                Button("Clear Search", systemImage: "xmark.circle.fill") { searchText = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.tertiary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.divider, lineWidth: 1))
    }

    /// The Mac's list draws its own rows (a `List` paints the selection in the system accent, which is hard to read behind text):
    /// a click selects, Command-click adds or removes, Shift-click selects a range, and the arrow keys and J/K step through.
    private func macFeedList(_ items: [FeedItem], hasMoreItems: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        let isSelected = selectedItemIDs.contains(item.id)
                        feedRow(item)
                            .padding(.horizontal, 10)
                            .background(isSelected ? Theme.selected : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                            .padding(.horizontal, 6)
                            .overlay(alignment: .bottom) { Hairline().padding(.horizontal, 16) }
                            .contentShape(Rectangle())
                            .onTapGesture { select(item, in: items) }
                            .id(item.id)
                            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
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
                  let target = items.firstIndex(where: { $0.id == item.id }) {
            selectedItemIDs = Set(items[min(anchor, target)...max(anchor, target)].map(\.id))
        } else {
            selectedItemIDs = [item.id]
            selectionAnchorID = item.id
        }
    }
    #endif

    private func feedRow(_ item: FeedItem) -> some View {
        FeedItemRow(
            item: item,
            isRead: service.isMarkedRead(item),
            isSkipped: service.isSkipped(item),
            loadImages: service.loadArticleImages,
            thumbnailSize: CGFloat(service.articleThumbnailSize),
            thumbnailAspectRatio: service.articleThumbnailAspectRatio,
            thumbnailDisplayMode: service.thumbnailDisplayMode
        )
        .reportsFeedVisibility(id: item.id)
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
				#if os(macOS)
				pageTitle
				#else
				HStack(spacing: 12) {
					FeedModePicker(sidebarMode: $service.sidebarMode)
						.frame(maxWidth: .infinity)
					if !service.subscriptions.isEmpty {
						RSSFeedFilterButton(
							subscriptions: service.subscriptions,
							selectedSubscriptionID: $service.selectedSubscriptionID,
							selectedTitle: selectedSubscription?.title ?? "All Feeds"
						)
						.labelStyle(.iconOnly)
						.buttonStyle(.borderless)
					}
				}
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.bottom, service.selectedSubscriptionID != nil ? 8 : 16)
					.padding(.horizontal, 16)
				if ((service.selectedSubscriptionID) != nil) {
					Text(selectedSubscription?.title ?? " ")
						.font(.caption)
						.multilineTextAlignment(.center)
						.padding(.bottom, 8)
						.transition(.move(edge: .top).combined(with: .opacity))
				}
				Hairline()
				#endif
				Group {
					if service.items.isEmpty && !service.isLoading {
							platformFeedEmptyState(
									isLoading: service.isLoading,
									errorMessage: service.errorMessage,
									retry: { Task { await service.authenticate() } },
									sync: { await service.syncCurrentMode() }
							)
							.transition(.opacity)
					} else {
							let allDisplayedItems = displayedItems
							let visibleItems = Array(allDisplayedItems.prefix(visibleCount))
							let lastVisibleID = visibleItems.last?.id
							let hasMoreItems = visibleCount < allDisplayedItems.count
							#if os(macOS)
							macFeedList(visibleItems, hasMoreItems: hasMoreItems)
									.modifier(FeedSkipTracking(
											itemIDs: visibleItems.map(\.id),
											context: skipTrackingContext
									) { skippedIDs in
											for item in visibleItems where skippedIDs.contains(item.id) {
													service.markSkipped(item)
											}
									})
									.transition(.opacity)
							#else
							List(selection: $selectedItemIDs) {
									Section {
											ForEach(visibleItems) { item in
													let isRead = service.isMarkedRead(item)
													feedRow(item)
													.tag(item.id)
													.listRowBackground(selectedItemIDs.contains(item.id) ? Theme.selected : Theme.canvas)
													.swipeActions(edge: .trailing, allowsFullSwipe: true) {
														ToggleItemReadStatusButton(item: item)
															.environmentObject(service)
															.tint(isRead ? Theme.warning : Theme.info)
													}
													.onAppear {
														if hasMoreItems && item.id == lastVisibleID {
															visibleCount += Self.pageSize
														}
													}
											}
									}
									.listSectionSeparator(.hidden, edges: .top)
							}
							.modifier(FeedSkipTracking(
									itemIDs: visibleItems.map(\.id),
									context: skipTrackingContext
							) { skippedIDs in
									for item in visibleItems where skippedIDs.contains(item.id) {
											service.markSkipped(item)
									}
							})
							.platformFeedListStyle()
							.refreshable {
									await service.syncCurrentMode()
							}
							.transition(.opacity)
							#endif
					}
				}
					.animation(.viewTransition, value: animatedDisplayState)
					#if os(iOS)
					.searchable(text: $searchText, placement: searchFieldPlacement, prompt: "Search articles")
					#endif
				#if os(macOS)
				syncFooter
				#endif
			}
			#if os(macOS)
			.background(Theme.sidebar)
			#else
			.background(Theme.canvas)
			#endif
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
			.navigationTitle("")
			#if os(iOS)
			.toolbar {
				ToolbarItemGroup(placement: .navigation) {
					OpenSettingsButton(openSettings: openSettings)
				}
				ToolbarItem(placement: .principal) {
					FeedCountsView()
						.environmentObject(service)
				}
				ToolbarItemGroup(placement: .bottomBar) {
					SyncButton()
						.environmentObject(service)
					Spacer()
					MarkAllAsReadButton()
						.environmentObject(service)
				}
			}
			.toolbarTitleDisplayMode(.inline)
			#endif
    }

    private func matchesSearch(_ item: FeedItem, query: String) -> Bool {
        item.title.lowercased().contains(query) ||
        item.publication.lowercased().contains(query) ||
        (item.author?.lowercased().contains(query) ?? false)
    }

    private func contextSelection(for item: FeedItem) -> [FeedItem] {
        if selectedItemIDs.contains(item.id) {
            let selected = displayedItems.filter { selectedItemIDs.contains($0.id) }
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
			 let firstID = PreviewSampleData.firstItemID(itemCount: 10) {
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
