//
//  ContentView.swift
//  rssreader
//
//  Created by Robert Sefer on 5/8/26.
//

import SeferBrand
import SeferUI
import SwiftUI

struct ContentView: View {

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif
    @EnvironmentObject var service: FreshRSSService
    @StateObject private var logic: ContentLogic
    @State private var splitColumnVisibility: NavigationSplitViewVisibility = .all
    #if os(macOS)
    @AppStorage(MacSidebar.hiddenKey) private var sidebarHidden = false
    @AppStorage(MacSidebar.widthKey) private var listWidth = MacSidebar.defaultWidth
    #endif
    @State private var didApplyDemoScreen = false

    init(initialSelectedItemIDs: Set<String> = []) {
        _logic = StateObject(wrappedValue: ContentLogic(initialSelectedItemIDs: initialSelectedItemIDs))
    }

    private var isDetailPresented: Binding<Bool> {
        Binding(
            get: { selectedItem != nil },
            set: { isPresented in
                if !isPresented { logic.clearSelection() }
            }
        )
    }

    private var selectedItem: FeedItem? {
        logic.selectedItem(in: service.items)
    }

    private var canGoPrevious: Bool {
        logic.canGoPrevious(in: service.displayedItems)
    }

    private var canGoNext: Bool {
        logic.canGoNext(in: service.displayedItems)
    }

    private func selectPrevious() {
        logic.selectPrevious(in: service.displayedItems)
    }

    private func selectNext() {
        logic.selectNext(in: service.displayedItems)
    }

    private var useSplitLayout: Bool {
        #if os(iOS)
        horizontalSizeClass == .regular
        #else
        false
        #endif
    }

    private var phoneNavigation: some View {
        NavigationStack {
            FeedView(
                selectedItemIDs: $logic.selectedItemIDs,
                openSettings: { presentSettings() },
                isSidebarVisible: false,
                hasLargeTitle: true
            )
            .navigationDestination(isPresented: isDetailPresented) {
                detailContent(isSidebarVisible: false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.background)
    }

    private var splitNavigation: some View {
        NavigationSplitView(columnVisibility: $splitColumnVisibility) {
            FeedView(
                selectedItemIDs: $logic.selectedItemIDs,
                openSettings: { presentSettings() },
                isSidebarVisible: splitColumnVisibility != .detailOnly
            )
            .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 420)
        } detail: {
            ContentSheet {
                DetailColumnSidebarAwareContent(
                    isSidebarVisibleBySplitState: splitColumnVisibility != .detailOnly,
                    content: detailContent
                )
                #if os(iOS)
                .startsInsideSheet()
                #endif
            }
        }
        .navigationSplitViewStyle(.balanced)
        .background {
            // The Mac has this in the View menu.
            Button("Toggle Sidebar") {
                splitColumnVisibility = splitColumnVisibility == .detailOnly ? .all : .detailOnly
            }
            .keyboardShortcut("b", modifiers: .command)
            .hidden()
        }
    }

    #if os(macOS)
    /// The list on the window's chrome and the article in the sheet inset in it, with no line between them and no system toolbar
    /// (see `WindowButtons`). The list stays alive while collapsed, so it keeps its place and keeps following the chosen feed.
    private var macNavigation: some View {
        HStack(spacing: 0) {
            FeedView(
                selectedItemIDs: $logic.selectedItemIDs,
                openSettings: { presentSettings() },
                isSidebarVisible: true
            )
            // Under the window's buttons.
            .padding(.top, 49)
            .frame(width: listWidth)
            .background(Brand.chrome)
            .overlay(alignment: .trailing) { SidebarResizeHandle(width: $listWidth) }
            .frame(width: sidebarHidden ? 0 : listWidth, alignment: .trailing)
            .clipped()
            .opacity(sidebarHidden ? 0 : 1)
            .disabled(sidebarHidden)
            .accessibilityHidden(sidebarHidden)

            ContentSheet {
                detailContent(isSidebarVisible: !sidebarHidden)
            }
            .environment(\.brandSheetLeading, sidebarHidden ? BrandLayout.sheetInset : 0)
        }
        .ignoresSafeArea(edges: .top)
        .frame(
            minWidth: (sidebarHidden ? 0 : listWidth) + 480, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity,
            alignment: .topLeading
        )
        .background(Brand.chrome.ignoresSafeArea())
        .background(WindowButtons(drop: sidebarHidden ? BrandLayout.sheetInset : 0))
        .background(ClearsInitialFocus())
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .navigationTitle("")
        .platformMainKeyboardHandlers(
            selectPrevious: selectPrevious,
            selectNext: selectNext
        )
    }
    #endif

    @ViewBuilder
    private var platformNavigation: some View {
        #if os(iOS)
        Group {
            if useSplitLayout {
                splitNavigation
            } else {
                phoneNavigation
            }
        }
        #elseif os(macOS)
        macNavigation
        #endif
    }

    @ViewBuilder
    private func detailContent(isSidebarVisible: Bool) -> some View {
        Group {
            if let item = selectedItem {
                DetailView(item: item, openSettings: { presentSettings() }, isSidebarVisible: isSidebarVisible)
                    .environmentObject(service)
                    .transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    #if os(macOS)
                    MacHeader(openSettings: { presentSettings() }) {
                    } centre: {
                    } trailing: {
                    }
                    .environmentObject(service)
                    #endif
                    EmptyDetailPlaceholderView(
                        isConfigured: service.isConfigured,
                        openSettings: { presentSettings() }
                    )
                    .environmentObject(service)
                }
                .transition(.opacity)
            }
        }
        .softAnimation(.softFade, value: selectedItem != nil)
    }

    private func presentSettings() {
        #if os(macOS)
        openSettings()
        #else
        logic.openSettings()
        #endif
    }

    var body: some View {
        platformNavigation
            .calmLook()
            .modifier(AppToasts(service: service, karakeep: service.karakeep))
            .environment(
                \.itemNavigation,
                ItemNavigation(
                    selectPrevious: selectPrevious,
                    selectNext: selectNext,
                    canGoPrevious: canGoPrevious,
                    canGoNext: canGoNext
                )
            )
            .task {
                DemoScreenshotConfig.bringToFrontIfNeeded()
                if DemoScreenshotConfig.opensSettings { presentSettings() }
                if service.isConfigured {
                    await logic.authenticateIfConfigured(using: service)
                } else if !PlatformCapabilities.isRunningPreview {
                    presentSettings()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .navigateToPreviousItem)) { _ in
                selectPrevious()
            }
            .onReceive(NotificationCenter.default.publisher(for: .navigateToNextItem)) { _ in
                selectNext()
            }
            #if os(iOS)
        .platformSettingsPresentation(horizontalSizeClass: horizontalSizeClass, isPresented: $logic.showSettings) {
            SettingsView()
            .environmentObject(service)
        }
            #endif
            .onChange(of: logic.selectedItemIDs, initial: false) { _, ids in
                service.retainedItemIDs = ids
                logic.markSelectionAsReadIfNeeded(using: service, items: service.items)
            }
            .onChange(of: service.items, initial: false) { _, newItems in
                logic.reconcileSelection(with: newItems)
                if logic.selectedItemIDs.isEmpty, !didApplyDemoScreen, let id = DemoScreenshotConfig.itemID(in: newItems) {
                    didApplyDemoScreen = true
                    logic.selectedItemIDs = [id]
                }
            }
            .preferredColorScheme(DemoScreenshotConfig.colorScheme)
            .onChange(of: scenePhase, initial: true) { _, newPhase in
                logic.handleScenePhase(newPhase, service: service)
            }
            .onDisappear {
                logic.stopAutoSyncLoop()
            }
            .platformOpenSelectedItemShortcut(url: selectedItem?.url) { url in
                openURL(url)
            }
    }
}

/// SwiftUI narrows this column's `horizontalSizeClass` to `.compact` when the
/// split view collapses the sidebar to make room (e.g. multitasking, Stage Manager,
/// or an unfolded/folded foldable device), so we read it locally instead of
/// comparing raw pixel widths.
private struct DetailColumnSidebarAwareContent<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let isSidebarVisibleBySplitState: Bool
    let content: (Bool) -> Content

    var body: some View {
        let isSidebarVisible = isSidebarVisibleBySplitState || horizontalSizeClass == .regular
        content(isSidebarVisible)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if os(iOS)
/// On the iPad `ContentSheet` cuts only its bottom corners, so an article's own background (or web page) would paint the margin
/// above the sheet. This starts the page inside the sheet and cuts all four corners (a web view keeps only the innermost cut).
private struct StartsInsideSheet: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        let inset = sizeClass == .compact ? 0 : BrandLayout.sheetInset
        let radius = sizeClass == .compact ? 0 : BrandLayout.radiusSheet
        content
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .padding(.top, inset)
    }
}

extension View {
    fileprivate func startsInsideSheet() -> some View { modifier(StartsInsideSheet()) }
}
#endif
