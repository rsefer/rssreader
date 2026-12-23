import SeferBrand
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var service: FreshRSSService
    @Environment(\.dismiss) private var dismiss

    @State private var url = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isTesting = false
    @State private var isRunningDNSCheck = false
    @State private var testResult: TestResult?
    @State private var dnsResult: TestResult?
    @AppStorage("settings.selectedTab") private var storedSelectedTabRawValue = SettingsTab.defaultTab.rawValue
    @State private var selectedTab: SettingsTab = SettingsTab.defaultTab
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    private var allTabs: [SettingsTab] {
        SettingsTab.allCases
    }

    private var currentTabIndex: Int? {
        allTabs.firstIndex(of: selectedTab)
    }

    private var isFirstTab: Bool {
        currentTabIndex == 0
    }

    private var isLastTab: Bool {
        currentTabIndex == allTabs.count - 1
    }

    enum SettingsTab: String, Hashable, CaseIterable {
        case read
        case appearance
        case connection
        case autoRefresh
        case karakeep

        static var defaultTab: SettingsTab {
            allCases.first ?? .read
        }

        var title: String {
            switch self {
            case .read:
                return "Reading"
            case .appearance:
                return "Appearance"
            case .connection:
                return "Connection"
            case .autoRefresh:
                return "Auto Refresh"
            case .karakeep:
                return "Karakeep"
            }
        }

        var subtitle: String {
            switch self {
            case .read:
                return "Article thumbnails and browsing"
            case .appearance:
                return "App icon"
            case .connection:
                return "FreshRSS account and diagnostics"
            case .autoRefresh:
                return "Background sync behavior"
            case .karakeep:
                return "Save articles to Karakeep"
            }
        }

        var icon: LucideIcon {
            switch self {
            case .read:
                return .bookOpen
            case .appearance:
                return .sun
            case .connection:
                return .network
            case .autoRefresh:
                return .refreshCw
            case .karakeep:
                return .bookmark
            }
        }
    }

    enum TestResult {
        case success(String)
        case failure(String)
    }

    var body: some View {
        #if os(macOS)
        macSettingsLayout
            //            .frame(minWidth: 880, minHeight: 600)
            .onAppear {
                restoreSelectedTab()
                url = service.serverURL
                username = service.username
                password = service.password
            }
            .onChange(of: selectedTab) { _, newValue in
                storedSelectedTabRawValue = newValue.rawValue
            }
            .onDisappear {
                applyToService()
                Task { await service.authenticate() }
            }
        #else
        NavigationStack {
            settingsTabs
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text("Settings")
                            .font(BrandFont.heading)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { dismiss() }
                    }
                }
                .toolbarTitleDisplayMode(.inline)
        }
        .onAppear {
            restoreSelectedTab()
            url = service.serverURL
            username = service.username
            password = service.password
        }
        .onChange(of: selectedTab) { _, newValue in
            storedSelectedTabRawValue = newValue.rawValue
        }
        #endif
    }

    #if os(macOS)
    private var macSettingsLayout: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(SettingsTab.allCases, id: \.self, selection: $selectedTab) { tab in
                Label(tab.title, lucide: tab.icon)
                    .padding(.vertical, 3)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 220)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    selectedTabContent
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: 760, alignment: .leading)
            }
            .background(Brand.background)
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    ControlGroup {
                        Button(action: navigateBack) {
                            Label("Back", lucide: .chevronLeft)
                        }
                        .disabled(isFirstTab)

                        Button(action: navigateForward) {
                            Label("Forward", lucide: .chevronRight)
                        }
                        .disabled(isLastTab)
                    }
                    .controlGroupStyle(.navigation)
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar(removing: .sidebarToggle)
    }

    @ViewBuilder
    private var selectedTabContent: some View {
        switch selectedTab {
        case .read:
            ReadingSettingsTabView()
        case .appearance:
            AppearanceSettingsTabView()
        case .connection:
            ConnectionSettingsTabView(
                url: $url,
                username: $username,
                password: $password,
                isTesting: $isTesting,
                isRunningDNSCheck: $isRunningDNSCheck,
                testResult: $testResult,
                dnsResult: $dnsResult,
                runDNSCheck: runDNSCheck,
                testConnection: testConnection,
                saveAndDismiss: saveAndDismiss,
                resultLabel: { AnyView(resultLabel($0)) }
            )
        case .autoRefresh:
            AutoRefreshSettingsTabView()
        case .karakeep:
            KarakeepSettingsTabView(service: service.karakeep)
        }
    }
    #endif

    #if !os(macOS)
    private var settingsTabs: some View {
        TabView(selection: $selectedTab) {
            Tab(value: SettingsTab.read) {
                ReadingSettingsTabView()
            } label: {
                tabLabel(.read)
            }

            Tab(value: SettingsTab.appearance) {
                AppearanceSettingsTabView()
            } label: {
                tabLabel(.appearance)
            }

            Tab(value: SettingsTab.connection) {
                ConnectionSettingsTabView(
                    url: $url,
                    username: $username,
                    password: $password,
                    isTesting: $isTesting,
                    isRunningDNSCheck: $isRunningDNSCheck,
                    testResult: $testResult,
                    dnsResult: $dnsResult,
                    runDNSCheck: runDNSCheck,
                    testConnection: testConnection,
                    saveAndDismiss: saveAndDismiss,
                    resultLabel: { AnyView(resultLabel($0)) }
                )
            } label: {
                tabLabel(.connection)
            }

            Tab(value: SettingsTab.autoRefresh) {
                AutoRefreshSettingsTabView()
            } label: {
                tabLabel(.autoRefresh)
            }
            Tab(value: SettingsTab.karakeep) {
                KarakeepSettingsTabView(service: service.karakeep)
            } label: {
                tabLabel(.karakeep)
            }
        }
    }

    private func tabLabel(_ tab: SettingsTab) -> some View {
        Label {
            Text(tab.title)
        } icon: {
            Image(uiImage: Lucide.tabImage(tab.icon.rawValue))
        }
    }
    #endif

    // MARK: - Actions

    private func saveAndDismiss() {
        applyToService()
        dismiss()
        Task { await service.authenticate() }
    }

    private func testConnection() async {
        isTesting = true
        testResult = nil
        applyToService()

        await service.authenticate()

        if service.isAuthenticated {
            testResult = .success("Connected — \(service.items.count) unread item(s) found.")
        } else {
            testResult = .failure(service.errorMessage ?? "Connection failed.")
        }
        isTesting = false
    }

    private func runDNSCheck() async {
        isRunningDNSCheck = true
        dnsResult = nil
        applyToService()

        let result = await service.runDNSPreflight()
        dnsResult = result.success ? .success(result.message) : .failure(result.message)
        isRunningDNSCheck = false
    }

    private func applyToService() {
        service.serverURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        service.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        service.password = password
    }

    private func navigateBack() {
        guard let index = currentTabIndex, index > 0 else { return }
        selectedTab = allTabs[index - 1]
    }

    private func navigateForward() {
        guard let index = currentTabIndex, index < allTabs.count - 1 else { return }
        selectedTab = allTabs[index + 1]
    }

    private func restoreSelectedTab() {
        if let restoredTab = SettingsTab(rawValue: storedSelectedTabRawValue) {
            selectedTab = restoredTab
        } else {
            selectedTab = SettingsTab.defaultTab
        }
    }

    @ViewBuilder
    private func resultLabel(_ result: TestResult) -> some View {
        switch result {
        case .success(let msg):
            Label(msg, lucide: .circleCheck)
                .foregroundStyle(Brand.success)
                .font(BrandFont.tiny)
        case .failure(let msg):
            Label(msg, lucide: .circleX)
                .foregroundStyle(Brand.danger)
                .font(BrandFont.tiny)
        }
    }
}
