//
//  ContentView.swift
//  rssreader
//
//  Created by Robert Sefer on 5/8/26.
//

import SeferBrand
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
    @State private var macSplitColumnVisibility: NavigationSplitViewVisibility = .all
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
                isSidebarVisible: false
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
            DetailColumnSidebarAwareContent(
                isSidebarVisibleBySplitState: splitColumnVisibility != .detailOnly,
                content: detailContent
            )
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var macNavigation: some View {
        NavigationSplitView(columnVisibility: $macSplitColumnVisibility) {
            FeedView(
                selectedItemIDs: $logic.selectedItemIDs,
                openSettings: { presentSettings() },
                isSidebarVisible: true
            )
            .navigationSplitViewColumnWidth(min: 320, ideal: 400, max: 560)
        } detail: {
            detailContent(isSidebarVisible: true)
        }
        // Sync, Mark All as Read and Settings sit in the window's toolbar, not in the list's header.
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                GlobalActionsButtons(openSettings: { presentSettings() })
                    .environmentObject(service)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Brand.background)
        #if os(macOS)
        .background(ClearsInitialFocus())
        #endif
        .navigationTitle("")
        .platformMainKeyboardHandlers(
            selectPrevious: selectPrevious,
            selectNext: selectNext
        )
    }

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
                EmptyDetailPlaceholderView(
                    isConfigured: service.isConfigured,
                    openSettings: { presentSettings() }
                )
                .environmentObject(service)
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
