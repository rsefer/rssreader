import Kingfisher
import SeferBrand
import SwiftUI
import Testing
import WebKit

@testable import SDC_RSS

/// Draws the main window with a made-up feed to PNG files, so the look can be checked without a screen:
/// `TEST_RUNNER_READER_SNAPSHOTS=/some/dir make test-unit` (or `test-ios`). Nothing comes from the network or your account.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["READER_SNAPSHOTS"] != nil), .serialized)
@MainActor
struct SnapshotTests {
    private static let sources = ["The Harbor Ledger", "Quill & Circuit", "Northfield Sports", "Orbit Weekly"]
    private static let titles = [
        "City council approves the riverside park after two years of debate",
        "A smaller chip that sips power",
        "Falcons edge the Comets in double overtime",
        "What the new telescope saw on its first night",
        "Ferry service returns to the north pier this spring",
        "The quiet comeback of the mechanical keyboard",
        "Rookie goalkeeper signs a three-year deal",
        "Why your sourdough starter keeps collapsing, and the two-minute fix that bakers swear by",
        "Library extends weekend hours",
        "Researchers map a reef nobody knew was there",
        "Night buses get a new route",
        "An old radio, restored"
    ]

    /// The made-up article the web view is given, so nothing is fetched.
    private static var page: String {
        let paragraphs = String(
            repeating: "<p>The vote ended a long argument over what the empty lot by the river should become. Work starts after the thaw, "
                + "with the path and the first trees in place by autumn.</p>", count: 5)
        return "<meta name=viewport content='width=device-width'><body style='font:17px/1.7 -apple-system;max-width:640px;margin:32px auto;padding:0 20px;color:#222;background:#fff'>"
            + "<h1 style='line-height:1.25'>\(titles[0])</h1><p style='color:#777'>The Harbor Ledger · Rowan Ellis</p>\(paragraphs)</body>"
    }

    private static func snapshot() throws -> DemoFeedSnapshot {
        let feeds = sources.enumerated().map { index, name in
            ["id": "feed/https://feed\(index).example.com/rss", "title": name, "htmlUrl": "https://feed\(index).example.com"]
        }
        let items: [[String: Any]] = titles.enumerated().map { index, title in
            [
                "id": "tag:google.com,2005:reader/item/\(1000 + index)", "feedID": feeds[index % 4]["id"]!, "title": title,
                "url": "https://feed\(index % 4).example.com/\(index)", "author": "Rowan Ellis",
                "published": 1_798_000_000 - index * 3600, "summary": "A made-up summary.",
                "image": "https://img.example.com/\(index).png"
            ]
        }
        let data = try JSONSerialization.data(withJSONObject: ["feeds": feeds, "items": items])
        return try JSONDecoder().decode(DemoFeedSnapshot.self, from: data)
    }

    /// Flat made-up pictures, put in the image cache under the addresses the rows ask for.
    private static func cacheImages() async {
        let colors: [(CGFloat, CGFloat, CGFloat)] = [(0.20, 0.45, 0.62), (0.55, 0.35, 0.60), (0.80, 0.45, 0.25), (0.25, 0.55, 0.40)]
        for index in titles.indices {
            let color = colors[index % 4]
            try? await ImageCache.default.store(picture(color, width: 320, height: 200), forKey: "https://img.example.com/\(index).png")
        }
        for index in 0..<4 {
            let key = "https://www.google.com/s2/favicons?domain=feed\(index).example.com&sz=256"
            try? await ImageCache.default.store(picture(colors[index], width: 64, height: 64), forKey: key)
            // The thumbnail's fallback too: an address that fails fast would leave the row without its picture.
            try? await ImageCache.default.store(picture(colors[index], width: 64, height: 64), forKey: "https://feed\(index).example.com/favicon.ico")
        }
    }

    private static func picture(_ color: (CGFloat, CGFloat, CGFloat), width: Int, height: Int) -> KFCrossPlatformImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 0.55)
        context.fillEllipse(in: CGRect(x: width / 3, y: height / 3, width: width / 3, height: height / 3))
        #if os(macOS)
        return NSImage(cgImage: context.makeImage()!, size: NSSize(width: width, height: height))
        #else
        return UIImage(cgImage: context.makeImage()!)
        #endif
    }

    private static func service() throws -> FreshRSSService {
        let server = DemoFeedServer(snapshot: try snapshot(), latency: .zero)
        let service = FreshRSSService(
            store: .ephemeral(), transport: server, makeFreshTransport: { server },
            passwordStore: InMemoryPasswordStore(password: "demo"), skippedItemsSync: NoOpSkippedItemsSync(),
            karakeepKeys: InMemoryAPIKeyStore())
        service.serverURL = "https://reader.example.com"
        service.username = "demo"
        return service
    }

    private func view(_ service: FreshRSSService, selected: Bool) -> some View {
        let first = "tag:google.com,2005:reader/item/1000"
        return ContentView(initialSelectedItemIDs: selected ? [first] : [])
            .environmentObject(service)
            .brandTheme(.reader)
    }

    @Test(arguments: [false, true])
    func drawsTheWindow(dark: Bool) async throws {
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["READER_SNAPSHOTS"]!)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        await Self.cacheImages()
        // The cache writes to disk on its own time.
        try await Task.sleep(for: .seconds(1))
        let scheme = dark ? "dark" : "light"
        #if os(macOS)
        let states: [(name: String, sidebarHidden: Bool)] = [("mac", false), ("mac-collapsed", true)]
        // The test build shares the app's preferences, so what you had is put back.
        let chosen = UserDefaults.standard.object(forKey: MacSidebar.hiddenKey)
        defer { UserDefaults.standard.set(chosen, forKey: MacSidebar.hiddenKey) }
        for state in states {
            UserDefaults.standard.set(state.sidebarHidden, forKey: MacSidebar.hiddenKey)
            let png = try await drawMac(view(try Self.service(), selected: true), dark: dark, size: CGSize(width: 1280, height: 800))
            try png.write(to: directory.appending(path: "\(state.name)-\(scheme).png"))
        }
        #else
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"]?.contains("Duo") == true ? "duo" : "iphone"
        for (name, selected) in [("list", false), ("article", true)] {
            let png = try await drawPhone(view(try Self.service(), selected: selected), dark: dark)
            try png.write(to: directory.appending(path: "\(device)-\(name)-\(scheme).png"))
        }
        #endif
    }

    private func fill(_ webViews: [WKWebView]) async throws {
        for web in webViews {
            web.stopLoading()
            web.loadHTMLString(Self.page, baseURL: nil)
        }
        if !webViews.isEmpty { try await Task.sleep(for: .seconds(1.5)) }
    }

    private func webViews(in view: PlatformView) -> [WKWebView] {
        ((view as? WKWebView).map { [$0] } ?? []) + view.subviews.flatMap { webViews(in: $0) }
    }

    /// The article's info pane, which the window opens only on request.
    @Test(arguments: [false, true])
    func drawsTheInfoPane(dark: Bool) async throws {
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["READER_SNAPSHOTS"]!)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let item = FeedItem(
            id: "info", title: Self.titles[0], publication: Self.sources[0], author: "Rowan Ellis",
            url: URL(string: "https://feed0.example.com/2027/01/riverside-park-approved"),
            techmemeURL: URL(string: "https://talk.example.com/riverside"), techmemeSummary: nil, articleThumbnailURL: nil,
            publicationIconURL: nil, content: "", publishedDate: .now.addingTimeInterval(-240), enclosureType: nil, isRead: false,
            subscriptionID: nil)
        let pane = DetailHeaderView(item: item, thumbnailDisplayMode: .articleThumbnail, loadImages: false, onURLTap: { _ in })
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Brand.background)
            .brandTheme(.reader)
        let name = "info-\(dark ? "dark" : "light")"
        #if os(macOS)
        let png = try await drawMac(pane, dark: dark, size: CGSize(width: 640, height: 320))
        #else
        let png = try await drawPhone(pane, dark: dark)
        #endif
        try png.write(to: directory.appending(path: "\(name).png"))
    }

    #if os(macOS)
    /// A real window, far from every display and never activated: the way to get the title bar, scroll views and system buttons drawn.
    private func drawMac(_ view: some View, dark: Bool, size: CGSize) async throws -> Data {
        let controller = NSHostingController(rootView: view)
        let window = OffScreenWindow(contentViewController: controller)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.setContentSize(size)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(100))
            window.contentView?.layoutSubtreeIfNeeded()
        }
        let frame = try #require(window.contentView?.superview)
        try await fill(webViews(in: frame))
        let bitmap = try #require(frame.bitmapImageRepForCachingDisplay(in: frame.bounds))
        frame.cacheDisplay(in: frame.bounds, to: bitmap)

        // A web view draws in its own process, which `cacheDisplay` leaves blank: its own snapshot is drawn over its place.
        let image = NSImage(size: frame.bounds.size)
        var pages: [(NSImage, CGRect, NSBezierPath)] = []
        for web in webViews(in: frame) {
            if let page = try? await web.takeSnapshot(configuration: nil) {
                pages.append((page, web.convert(web.bounds, to: frame), clip(of: web, in: frame)))
            }
        }
        image.lockFocus()
        bitmap.draw(in: frame.bounds)
        for (page, rect, clip) in pages {
            NSGraphicsContext.saveGraphicsState()
            clip.addClip()
            page.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
        }
        image.unlockFocus()
        let tiff = try #require(image.tiffRepresentation)
        return try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
    }

    /// The rounded shape the view is cut to by the views around it (the sheet's), inside its hairline.
    private func clip(of view: NSView, in frame: NSView) -> NSBezierPath {
        var current = view.superview
        while let ancestor = current, ancestor !== frame {
            if let layer = ancestor.layer, layer.masksToBounds, layer.cornerRadius > 0 {
                let rect = ancestor.convert(ancestor.bounds, to: frame).insetBy(dx: 1, dy: 1)
                return NSBezierPath(roundedRect: rect, xRadius: layer.cornerRadius - 1, yRadius: layer.cornerRadius - 1)
            }
            current = ancestor.superview
        }
        return NSBezierPath(rect: frame.bounds)
    }
    #else
    /// A window of the simulator's own, the size of its screen.
    private func drawPhone(_ view: some View, dark: Bool) async throws -> Data {
        // On a simulator that has just booted, the tests can start before the app has a scene.
        var found: UIWindowScene?
        for _ in 0..<50 where found == nil {
            found = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            if found == nil { try await Task.sleep(for: .milliseconds(100)) }
        }
        let scene = try #require(found)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(3))
        try await fill(webViews(in: window))
        return UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }
    #endif
}

#if os(macOS)
private typealias PlatformView = NSView

/// macOS would pull a titled window back onto a display, so that is turned off; it says it is key so controls draw as in use.
private final class OffScreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}
#else
private typealias PlatformView = UIView
#endif
