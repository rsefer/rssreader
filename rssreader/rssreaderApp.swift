//
//  rssreaderApp.swift
//  rssreader
//
//  Created by Robert Sefer on 5/8/26.
//

#if os(macOS)
import SDCUpdate
#endif
import SeferBrand
import SwiftUI

/// Starts Reader, or on the Mac only an empty application when it is there to host unit tests: no window or Dock icon on your
/// screen, and nothing that takes the keyboard.
@main
enum ReaderMain {
    static func main() {
        #if os(macOS)
        if AppBootstrap.isRunningTests {
            Brand.use(.reader)
            NSApplication.shared.setActivationPolicy(.accessory)
            NSApplication.shared.run()
            return
        }
        #endif
        rssreaderApp.main()
    }
}

struct rssreaderApp: App {

    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    @StateObject private var service = AppBootstrap.makeService()

    init() {
        Brand.use(.reader)
        AppBootstrap.configure()
    }

    var body: some Scene {
        #if os(macOS)
        WindowGroup {
            ContentView()
                .environmentObject(service)
                .appUpdates(.reader)
                .brandTheme(.reader)
        }
        .defaultSize(width: 1280, height: 800)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            AppCommands(service: service)
        }

        Settings {
            SettingsView()
                .environmentObject(service)
                .brandTheme(.reader)
        }
        .windowResizability(.contentSize)
        #else
        WindowGroup {
            ContentView()
                .environmentObject(service)
                .brandTheme(.reader)
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) { [service] in
            await service.refreshInBackground()
        }
        #endif

    }
}

#if os(macOS)
/// Puts the chosen Dock icon back at launch (the Mac keeps it only while the app runs).
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !AppBootstrap.isRunningTests else { return }
        AppIconChoice.applyStored()
    }
}
#endif

private struct ContentViewPreviewContainer: View {

    @StateObject private var service: FreshRSSService
    private let initialSelectedItemIDs: Set<String>

    init(preselectDetail: Bool = false, noItems: Bool = false, isRefreshingList: Bool = false) {
        let previewService = AppBootstrap.makePreviewService(itemCount: 10)
        if noItems {
            previewService.items = []
        }
        if isRefreshingList {
            previewService.isLoading = true
        }
        _service = StateObject(wrappedValue: previewService)

        if preselectDetail,
            let id = PreviewSampleData.firstItemID(itemCount: 10)
        {
            initialSelectedItemIDs = [id]
        } else {
            initialSelectedItemIDs = []
        }
    }

    var body: some View {
        ContentView(initialSelectedItemIDs: initialSelectedItemIDs)
            .environmentObject(service)
    }
}

#Preview("ContentView") {
    #if os(macOS)
    ContentViewPreviewContainer()
        .frame(width: PreviewSampleData.previewFrame.width, height: PreviewSampleData.previewFrame.height)
    #else
    ContentViewPreviewContainer()
    #endif
}

#Preview("ContentView - Detail Selected") {
    #if os(macOS)
    ContentViewPreviewContainer(preselectDetail: true)
        .frame(width: PreviewSampleData.previewFrame.width, height: PreviewSampleData.previewFrame.height)
    #else
    ContentViewPreviewContainer(preselectDetail: true)
    #endif
}

#Preview("ContentView - No Items") {
    #if os(macOS)
    ContentViewPreviewContainer(noItems: true)
        .frame(width: PreviewSampleData.previewFrame.width, height: PreviewSampleData.previewFrame.height)
    #else
    ContentViewPreviewContainer(noItems: true)
    #endif
}

#Preview("ContentView - No Items with List Refreshing") {
    #if os(macOS)
    ContentViewPreviewContainer(noItems: true, isRefreshingList: true)
        .frame(width: PreviewSampleData.previewFrame.width, height: PreviewSampleData.previewFrame.height)
    #else
    ContentViewPreviewContainer(noItems: true, isRefreshingList: true)
    #endif
}

private struct SettingsPreviewHost: View {
    @StateObject private var service = AppBootstrap.makePreviewService()

    var body: some View {
        SettingsView()
            .environmentObject(service)
    }
}

#Preview("SettingsView") {
    SettingsPreviewHost()
}
