import SeferBrand
import SeferUI
import SwiftUI

struct DetailView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var service: FreshRSSService

    let item: FeedItem
    let openSettings: () -> Void
    let isSidebarVisible: Bool
    @State private var activeTab: DetailTab = .web
    @State private var lastAutoOpenedItemID: String?
    @State private var currentWebURL: URL?
    @State private var isURLBarVisible = false
    @State private var isHeaderVisible = false
    @State private var editableURLText: String
    @State private var urlFieldError: String?
    @State private var webReloadToken = 0
    /// The last article Reader view extracted, so switching back to it loads nothing.
    @State private var readerCache: (id: String, html: String)?
    @State private var openArticleInApp = false
    @State private var isAISummaryAvailable = ArticleSummaryController.isAvailable
    @StateObject private var summaryController = ArticleSummaryController()
    @FocusState private var isURLFieldFocused: Bool
    #if os(macOS)
    /// Too narrow for every button in the header: the article's actions go in its menu.
    @State private var isNarrow = false
    #endif

    init(item: FeedItem, openSettings: @escaping () -> Void = {}, isSidebarVisible: Bool = false) {
        self.item = item
        self.openSettings = openSettings
        self.isSidebarVisible = isSidebarVisible
        _currentWebURL = State(initialValue: item.url)
        _editableURLText = State(initialValue: item.url?.absoluteString ?? "")
    }

    private var usesExternalBrowser: Bool {
        service.preferExternalBrowser && !openArticleInApp
    }

    private var webPageID: String {
        item.id + "-web-" + (currentWebURL?.absoluteString ?? "") + "-" + String(webReloadToken)
    }

    private var usesCompactDetailToolbar: Bool {
        #if os(iOS)
        return PlatformCapabilities.isPhone || horizontalSizeClass == .compact
        #else
        return false
        #endif
    }

    /// The Duo's side toolbar holds previous and next; an ordinary phone floats them over the article.
    private var floatsItemNavigation: Bool {
        usesCompactDetailToolbar && !PlatformCapabilities.isPhoneWithSquareScreen
    }

    /// On a phone the page runs on to the bottom edge, under any floating buttons; its scroll still ends above them.
    private var pageBottomEdge: Edge.Set {
        usesCompactDetailToolbar && horizontalSizeClass == .compact ? .bottom : []
    }

    private var pageBottomClearance: CGFloat {
        floatsItemNavigation && !pageBottomEdge.isEmpty ? FloatingItemNavigation.clearance : 0
    }

    /// One web view at a time: the page is there for Web, and under Summary only until its text has been read.
    private var showsWebPane: Bool {
        activeTab == .web || (activeTab == .aiSummary && summaryController.needsPage)
    }

    private struct URLBarAnimationState: Equatable {
        let isVisible: Bool
        let errorMessage: String?
    }

    private var urlBarAnimationState: URLBarAnimationState {
        URLBarAnimationState(isVisible: isURLBarVisible, errorMessage: urlFieldError)
    }

    private struct HeaderAnimationState: Equatable {
        let isVisible: Bool
    }

    private var headerAnimationState: HeaderAnimationState {
        HeaderAnimationState(isVisible: isHeaderVisible)
    }

    var body: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            macHeader
            #endif
            // ── Header ──────────────────────────────────────────────────────────
            if isHeaderVisible {
                header
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.move(edge: .top).combined(with: .opacity))

                Hairline()
                    .transition(.opacity)
            }
            // ── Content area ─────────────────────────────────────────────────
            ZStack {
                if showsWebPane {
                    webPane
                        .opacity(activeTab == .web ? 1 : 0)
                        .allowsHitTesting(activeTab == .web)
                        .accessibilityHidden(activeTab != .web)
                }

                switch activeTab {
                case .web:
                    EmptyView()
                case .reader:
                    readerPane
                        .ignoresSafeArea(.container, edges: pageBottomEdge)
                        .transition(.opacity)
                        .id(DetailTab.reader)
                case .aiSummary:
                    ArticleSummaryView(
                        controller: summaryController,
                        usesExternalBrowser: usesExternalBrowser,
                        openInApp: { openArticleInApp = true },
                        // The page has been let go; waiting brings it back to be read again.
                        retry: { summaryController.reset() }
                    )
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .softAnimation(.viewTransition, value: activeTab)
            #if os(iOS)
            // Not `safeAreaBar`, which blurs the page behind it.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if floatsItemNavigation {
                    FloatingItemNavigation()
                }
            }
            #endif
        }
        .softAnimation(.viewTransition, value: headerAnimationState)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.background)
        .onChange(of: webPageID) { _, pageID in summaryController.reset(unlessShowing: pageID) }
        // Reset to the web tab when a different item is selected.
        .onChange(of: item.id, initial: false) { _, _ in
            lastAutoOpenedItemID = nil
            activeTab = .web
            openArticleInApp = false
            currentWebURL = item.url
            webReloadToken = 0
            editableURLText = item.url?.absoluteString ?? ""
            urlFieldError = nil
            isURLBarVisible = false
            // The browser pane stays up between articles, so its `onAppear` does not fire again.
            openInBrowserIfNeeded()
        }
        // Details that arrive late (a Techmeme article's own address) move the page, unless you have gone elsewhere.
        .onChange(of: item.url, initial: false) { oldURL, url in
            guard currentWebURL == oldURL else { return }
            currentWebURL = url
            editableURLText = url?.absoluteString ?? ""
        }
        .onChange(of: activeTab, initial: false) { _, tab in
            // A finished summary stands; its page may be gone by now.
            if tab == .aiSummary && !usesExternalBrowser && !summaryController.isReady {
                summaryController.requestSummary(for: webPageID)
            }
        }
        .onChange(of: summaryController.pageRevision, initial: false) { _, _ in
            if activeTab == .aiSummary && !usesExternalBrowser {
                summaryController.requestSummary(for: webPageID)
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                isAISummaryAvailable = ArticleSummaryController.isAvailable
                if !isAISummaryAvailable && activeTab == .aiSummary {
                    activeTab = .web
                }
            }
        }
        .onChange(of: isURLBarVisible, initial: false) { _, isVisible in
            if isVisible {
                isHeaderVisible = false
            }
        }
        .onChange(of: isHeaderVisible, initial: false) { _, isVisible in
            if isVisible {
                isURLBarVisible = false
                isURLFieldFocused = false
            }
        }
        .onAppear {
            activeTab = DemoScreenshotConfig.screen.detailTab ?? .web
            if DemoScreenshotConfig.showsInfo { isHeaderVisible = true }
            currentWebURL = item.url
            webReloadToken = 0
            editableURLText = item.url?.absoluteString ?? ""
            urlFieldError = nil
        }
        .navigationTitle("")
        #if os(macOS)
        .onGeometryChange(for: Bool.self) { $0.size.width < 700 } action: { isNarrow = $0 }
        #else
        .toolbar {

            if !usesCompactDetailToolbar && horizontalSizeClass != .compact && !isSidebarVisible {
                ToolbarItemGroup(placement: .platformLeading) {
                    GlobalActionsButtons(openSettings: openSettings)
                        .environmentObject(service)
                }
            }

            if !usesCompactDetailToolbar {
                ToolbarItemGroup(placement: .navigation) {
                    ControlGroup {
                        ToggleDetailHeader(isHeaderVisible: $isHeaderVisible)
                    }
                }
            }

            // The article's own buttons: the reading mode and actions sit at the trailing edge, apart from the header toggle.
            if currentWebURL != nil {
                ToolbarItem(placement: .primaryAction) {
                    DetailTabSwitcher(activeTab: $activeTab, isAISummaryAvailable: isAISummaryAvailable)
                }
            }

            if PlatformCapabilities.isPhoneWithSquareScreen {
                ToolbarItem(placement: .bottomBar) {
                    PreviousItemButton()
                }
                ToolbarItem(placement: .bottomBar) {
                    NextItemButton()
                }
            }

            if usesCompactDetailToolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu("More Actions", lucide: .ellipsis) {
                        MenuGroups {
                            MenuGroup {
                                ToggleDetailHeader(isHeaderVisible: $isHeaderVisible)
                            }
                            MenuGroup {
                                ItemActionsButtons(item: item, isHeaderVisible: $isHeaderVisible)
                                    .environmentObject(service)
                            }
                            Section("Web Options") {
                                webOptions
                            }
                            MenuGroup {
                                if horizontalSizeClass != .compact && !isSidebarVisible {
                                    GlobalActionsButtons(openSettings: openSettings)
                                        .environmentObject(service)
                                }
                            }
                        }
                    }
                }
            } else {
                ToolbarItemGroup(placement: .primaryAction) {
                    ControlGroup("Item Actions") {
                        ItemActionsButtons(item: item, isHeaderVisible: $isHeaderVisible)
                            .environmentObject(service)
                    }
                    .controlGroupStyle(.automatic)
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    PreviousNextItemButtons()
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu("Web Options", lucide: .ellipsis) {
                        MenuGroups {
                            webOptions
                        }
                    }
                }
            }
        }
        #endif
    }

    #if os(macOS)
    private var macHeader: some View {
        MacHeader(openSettings: openSettings) {
            ToggleDetailHeader(isHeaderVisible: $isHeaderVisible)
        } centre: {
            if currentWebURL != nil {
                DetailTabSwitcher(activeTab: $activeTab, isAISummaryAvailable: isAISummaryAvailable)
            }
        } trailing: {
            if !isNarrow {
                ItemActionsButtons(item: item, isHeaderVisible: $isHeaderVisible)
                    .environmentObject(service)
            }
            PreviousNextItemButtons()
            HeaderMenu(icon: "ellipsis", label: "More") {
                MenuGroups {
                    if isNarrow {
                        MenuGroup {
                            ItemActionsButtons(item: item, isHeaderVisible: $isHeaderVisible)
                                .environmentObject(service)
                        }
                    }
                    MenuGroup {
                        webOptions
                    }
                }
            }
        }
        .environmentObject(service)
    }
    #endif

    @ViewBuilder
    private var webOptions: some View {
        Button(isURLBarVisible ? "Hide URL Bar" : "Show URL Bar", lucide: isURLBarVisible ? .circleX : .panelTop) {
            toggleURLBar()
        }
        .help(isURLBarVisible ? "Hide URL Bar" : "Show URL Bar")
        Button("Remove Paywalls", lucide: .lockOpen) {
            removePaywalls()
        }
        .disabled(currentWebURL == nil)
        .help("Open the current page through Remove Paywalls")
        Button("Refresh Page", lucide: .rotateCw) {
            reloadCurrentWebPage()
        }
        .help("Refresh Page")
    }

    // MARK: - Header

    private var header: some View {
        DetailHeaderView(
            item: item,
            thumbnailDisplayMode: service.thumbnailDisplayMode,
            loadImages: service.loadArticleImages,
            onURLTap: { url in
                currentWebURL = url
                editableURLText = url.absoluteString
                webReloadToken = 0
                activeTab = .web
            }
        )
    }

    // MARK: - Web pane

    @ViewBuilder
    private var webPane: some View {
        VStack(spacing: 0) {
            if isURLBarVisible {
                urlBar
                    .transition(.move(edge: .top).combined(with: .opacity))
                Hairline()
            }

            // Pages stay under the top bar: a light page behind it washes out dark mode's buttons.
            webContent
                .ignoresSafeArea(.container, edges: pageBottomEdge)
        }
    }

    @ViewBuilder
    private var webContent: some View {
        if let url = currentWebURL {
            if usesExternalBrowser {
                externalBrowserPane(url: url)
            } else {
                WebView(source: .url(url), itemID: webPageID, summaryController: summaryController, bottomClearance: pageBottomClearance)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            VStack(spacing: 12) {
                LucideIcon.link2.view(size: 34)
                    .foregroundStyle(Brand.mutedForeground)
                Text("No URL available for this item.")
                    .foregroundStyle(Brand.mutedForeground)
                Text("Use the URL bar to open a webpage.")
                    .font(BrandFont.tiny)
                    .foregroundStyle(Brand.mutedForeground)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var urlBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("https://example.com", text: $editableURLText)
                    .textFieldStyle(.roundedBorder)
                    .plainTextInput(isURL: true)
                    .focused($isURLFieldFocused)
                    .onSubmit {
                        applyURLChange()
                    }

                Button("Go") {
                    applyURLChange()
                }
            }

            Group {
                if let urlFieldError {
                    Text(urlFieldError)
                        .font(BrandFont.tiny)
                        .foregroundStyle(Brand.danger)
                        .transition(.opacity)
                }
            }
        }
        .softAnimation(.viewTransition, value: urlBarAnimationState)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Brand.raised)
    }

    private func externalBrowserPane(url: URL) -> some View {
        ExternalBrowserPaneView(url: url, openInBrowser: openInBrowser)
            .onAppear {
                openInBrowserIfNeeded()
            }
    }

    private func openInBrowserIfNeeded() {
        guard usesExternalBrowser, activeTab == .web, lastAutoOpenedItemID != item.id else {
            return
        }

        openInBrowser()
    }

    private func openInBrowser() {
        guard let url = currentWebURL else { return }
        lastAutoOpenedItemID = item.id
        openURL(url)
    }

    private func toggleURLBar() {
        withAnimation(.viewTransition) {
            isURLBarVisible.toggle()
        }

        if isURLBarVisible {
            editableURLText = currentWebURL?.absoluteString ?? editableURLText
            urlFieldError = nil
            isURLFieldFocused = true
        }
    }

    private func applyURLChange() {
        guard let parsedURL = normalizedWebURL(from: editableURLText) else {
            urlFieldError = "Enter a valid http:// or https:// URL."
            return
        }

        currentWebURL = parsedURL
        webReloadToken = 0
        editableURLText = parsedURL.absoluteString
        urlFieldError = nil
        lastAutoOpenedItemID = nil
    }

    private func reloadCurrentWebPage() {
        guard currentWebURL != nil else { return }

        if usesExternalBrowser && activeTab != .reader {
            lastAutoOpenedItemID = nil
            openInBrowser()
            return
        }

        webReloadToken += 1
    }

    private func removePaywalls() {
        guard let currentWebURL,
            let removePaywallsURL = makeArchiveButtonsURL(for: currentWebURL)
        else { return }

        self.currentWebURL = removePaywallsURL
        editableURLText = removePaywallsURL.absoluteString
        urlFieldError = nil
        lastAutoOpenedItemID = nil
        webReloadToken = 0
        activeTab = .web

        if usesExternalBrowser {
            openInBrowser()
        }
    }

    private func makeArchiveButtonsURL(for url: URL) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.archivebuttons.com"
        components.path = "/articles"
        components.queryItems = [URLQueryItem(name: "article", value: url.absoluteString)]
        return components.url
    }

    private func normalizedWebURL(from rawValue: String) -> URL? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let direct = URL(string: trimmed), isValidHTTPURL(direct) {
            return direct
        }

        if let httpsPrefixed = URL(string: "https://\(trimmed)"), isValidHTTPURL(httpsPrefixed) {
            return httpsPrefixed
        }

        return nil
    }

    private func isValidHTTPURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return false
        }

        return !(url.host?.isEmpty ?? true)
    }

    // MARK: - Reader pane

    @ViewBuilder
    private var readerPane: some View {
        if let url = currentWebURL {
            let pageID = item.id + "-reader-\(webReloadToken)-" + url.absoluteString
            ReaderWebView(
                url: url,
                itemID: pageID,
                fallbackHTML: item.content.isEmpty ? nil : item.content,
                bottomClearance: pageBottomClearance,
                cachedHTML: readerCache?.id == pageID ? readerCache?.html : nil,
                onExtract: { readerCache = (pageID, $0) }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 12) {
                LucideIcon.alignLeft.view(size: 34)
                    .foregroundStyle(Brand.mutedForeground)
                Text("No URL available for Reader view.")
                    .foregroundStyle(Brand.mutedForeground)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
