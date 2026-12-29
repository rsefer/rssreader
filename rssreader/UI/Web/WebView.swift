import Foundation
import SwiftUI
import WebKit

#if os(macOS)
import AppKit
private typealias PlatformViewRepresentable = NSViewRepresentable
#elseif os(iOS)
import UIKit
private typealias PlatformViewRepresentable = UIViewRepresentable
#endif

enum ReaderContentExtractor {
    static let minimumExtractedTextLength = 450

    static func plainTextLength(fromHTML html: String) -> Int {
        guard !html.isEmpty else { return 0 }

        let withoutTags = html.replacingOccurrences(
            of: "<[^>]+>",
            with: " ",
            options: .regularExpression
        )
        let normalized = withoutTags.replacingOccurrences(
            of: "\\s+",
            with: " ",
            options: .regularExpression
        )
        return normalized.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    /// The Mozilla Readability.js source, bundled as an app resource.
    static let readabilitySource: String = {
        guard let url = Bundle.main.url(forResource: "Readability", withExtension: "js"),
            let source = try? String(contentsOf: url, encoding: .utf8)
        else {
            NSLog("Readability.js resource is missing from the app bundle.")
            return ""
        }
        return source
    }()

    /// Runs Readability against a clone of the live page DOM and posts the parsed
    /// article back to native code through the `readerContent` message handler.
    static func readabilityRunnerScript() -> String {
        #"""
        (() => {
        const post = (payload) => {
        window.webkit?.messageHandlers?.readerContent?.postMessage(payload);
        };
        try {
        \#(readabilitySource)
        const article = new Readability(document.cloneNode(true)).parse();
        if (article && article.content) {
        post({
        content: article.content,
        title: article.title || "",
        byline: article.byline || ""
        });
        } else {
        post({ error: "Readability returned no content." });
        }
        } catch (error) {
        post({ error: String(error) });
        }
        })();
        """#
    }

    static func readerHTML(body: String, sourceURL: URL, title: String = "", byline: String = "") -> String {
        let escapedTitle = escapeHTML(title)
        let escapedByline = escapeHTML(byline)
        let heading = escapedTitle.isEmpty ? "" : "<h1 class=\"reader-title\">\(escapedTitle)</h1>"
        let bylineBlock = escapedByline.isEmpty ? "" : "<p class=\"reader-byline\">\(escapedByline)</p>"
        return """
            <!DOCTYPE html>
            <html>
            <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <meta http-equiv="Content-Security-Policy" content="script-src 'none'">
            <style>
            :root { color-scheme: light dark; }
            *, *::before, *::after { box-sizing: border-box; }
            body {
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Georgia, serif;
            font-size: 18px;
            line-height: 1.8;
            width: 100%;
            max-width: 760px;
            margin: 0 auto;
            padding: 28px 24px 64px;
            color: #1b1b1b;
            background: #ffffff;
            }
            @media (max-width: 820px) {
            body {
            max-width: none;
            margin: 0;
            padding: 22px 16px 48px;
            }
            }
            .source {
            display: inline-block;
            margin-bottom: 18px;
            font-size: 12px;
            color: #6b7280;
            text-decoration: none;
            border: 1px solid #e5e7eb;
            border-radius: 999px;
            padding: 5px 10px;
            }
            h1, h2, h3, h4 { line-height: 1.28; margin-top: 1.45em; }
            .reader-title { margin-top: 0.2em; margin-bottom: 0.3em; }
            .reader-byline { margin-top: 0; color: #6b7280; font-size: 14px; }
            @media (prefers-color-scheme: dark) {
            .reader-byline { color: #b3b3b8; }
            }
            img, video, iframe { max-width: 100%; height: auto; border-radius: 8px; }
            pre {
            background: #f5f5f6;
            border-radius: 8px;
            padding: 14px 16px;
            overflow-x: auto;
            }
            blockquote {
            border-left: 3px solid #d5d5d5;
            margin: 1.1em 0;
            padding: 2px 0 2px 14px;
            color: #666;
            }
            @media (prefers-color-scheme: dark) {
            body { color: #e6e6e6; background: #1c1c1e; }
            a { color: #7cb7ff; }
            pre { background: #2d2d31; }
            blockquote { border-color: #4a4a4f; color: #b3b3b8; }
            .source { color: #c0c4ca; border-color: #414247; }
            }
            </style>
            </head>
            <body>
            <a class="source" href="\(escapeHTML(sourceURL.absoluteString))">Source</a>
            \(heading)
            \(bylineBlock)
            \(body)
            </body>
            </html>
            """
    }

    static func escapeHTML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

class ExternalLinkNavigationCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    private(set) var lastItemID = ""

    func updateLastItemID(_ itemID: String) {
        lastItemID = itemID
    }

    /// Whether the app has dealt with a tapped link, so the web view should not follow it.
    func handlesLink(_ navigationAction: WKNavigationAction, in webView: WKWebView) -> Bool {
        guard navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url else {
            return false
        }

        switch EmbeddedWebNavigationPolicy.action(for: url, on: webView.url) {
        case .embed: return false
        case .openExternally: openExternalURL(url)
        case .block: break
        }
        return true
    }
}

extension WKWebView {
    private static let fadeDuration: TimeInterval = 0.3

    private var isReduceMotionEnabled: Bool {
        #if os(macOS)
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        UIAccessibility.isReduceMotionEnabled
        #endif
    }

    /// Hides the page so it can ease in once it has loaded rather than popping in half drawn.
    func hideForLoad() {
        #if os(macOS)
        alphaValue = 0
        #else
        alpha = 0
        #endif
    }

    func fadeIn() {
        #if os(macOS)
        guard alphaValue < 1 else { return }
        if isReduceMotionEnabled {
            alphaValue = 1
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeDuration
            animator().alphaValue = 1
        }
        #else
        guard alpha < 1 else { return }
        if isReduceMotionEnabled {
            alpha = 1
            return
        }
        UIView.animate(withDuration: Self.fadeDuration, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.alpha = 1
        }
        #endif
    }
}

/// Wraps WKWebView for use in SwiftUI.
/// Supports loading either a remote URL or a local HTML string.
struct WebView: PlatformViewRepresentable {
    enum Source: Equatable {
        case url(URL)
        case html(String)
    }

    let source: Source
    /// A unique identifier so updates only reload when the source actually changes.
    let itemID: String
    var summaryController: ArticleSummaryController?
    /// Room to scroll the end of the page clear of controls floating over it.
    var bottomClearance: CGFloat = 0

    /// The article's text, found by the same Readability that draws Reader view, with its paragraph breaks kept.
    static var articleTextScript: String {
        """
        (() => {
            \(ReaderContentExtractor.readabilitySource)
            const article = new Readability(document.cloneNode(true)).parse();
            if (!article || !article.content) return "";
            const parsedDocument = new DOMParser().parseFromString(article.content, "text/html");
            parsedDocument.body.querySelectorAll("br").forEach(element => element.replaceWith("\\n"));
            parsedDocument.body.querySelectorAll("h1, h2, h3, h4, p, li, div, section, blockquote, pre")
                .forEach(element => element.append("\\n\\n"));
            const text = (parsedDocument.body.textContent || "")
                .replace(/[ \\t\\f\\r]+/g, " ")
                .replace(/\\n(?:\\s*\\n)+/g, "\\n\\n")
                .trim();
            // Readability returns whatever it finds; a line or two is not an article.
            return text.length >= 100 ? text : "";
        })()
        """
    }

    func makeCoordinator() -> WebCoordinator {
        WebCoordinator(summaryController: summaryController)
    }

    #if os(macOS)
    func makeNSView(context: Context) -> WKWebView {
        makeWebView(delegate: context.coordinator)
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        loadSourceIfNeeded(on: webView, coordinator: context.coordinator)
    }
    #else
    func makeUIView(context: Context) -> WKWebView {
        makeWebView(delegate: context.coordinator)
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.scrollView.contentInset.bottom = bottomClearance
        loadSourceIfNeeded(on: webView, coordinator: context.coordinator)
    }
    #endif

    private func makeWebView(delegate: ExternalLinkNavigationCoordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        #if os(macOS)
        webView.allowsMagnification = true
        #endif
        return webView
    }

    private func loadSourceIfNeeded(on webView: WKWebView, coordinator: WebCoordinator) {
        coordinator.summaryController = summaryController
        guard coordinator.lastItemID != itemID else { return }
        coordinator.updateLastItemID(itemID)
        coordinator.hideUntilLoaded(webView)

        switch source {
        case .url(let url):
            coordinator.currentNavigation = webView.load(URLRequest(url: url))
        case .html(let html):
            coordinator.currentNavigation = webView.loadHTMLString(html, baseURL: nil)
        }
    }

    final class WebCoordinator: ExternalLinkNavigationCoordinator {
        weak var summaryController: ArticleSummaryController?
        var currentNavigation: WKNavigation?

        private var revealTask: Task<Void, Never>?

        init(summaryController: ArticleSummaryController?) {
            self.summaryController = summaryController
        }

        /// Hides a newly requested page until it has loaded, with a timeout so a page that never finishes still appears.
        @MainActor
        func hideUntilLoaded(_ webView: WKWebView) {
            webView.hideForLoad()
            revealTask?.cancel()
            revealTask = Task { @MainActor [weak webView] in
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                webView?.fadeIn()
            }
        }

        private func reveal(_ webView: WKWebView) {
            revealTask?.cancel()
            webView.fadeIn()
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            currentNavigation = navigation
            summaryController?.pageWillLoad(webView, pageID: lastItemID)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            reveal(webView)
            guard navigation === currentNavigation else { return }
            summaryController?.pageDidLoad(webView, pageID: lastItemID)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            reveal(webView)
            guard navigation === currentNavigation else { return }
            summaryController?.pageDidFail(webView, pageID: lastItemID, error: error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            reveal(webView)
            guard navigation === currentNavigation else { return }
            summaryController?.pageDidFail(webView, pageID: lastItemID, error: error)
        }
    }
}

extension ExternalLinkNavigationCoordinator {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if handlesLink(navigationAction, in: webView) {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    /// `target=_blank` and `window.open` have no window to go to, so they load in this one.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let scheme = navigationAction.request.url?.scheme?.lowercased(),
            ["http", "https"].contains(scheme)
        {
            webView.load(navigationAction.request)
        }
        return nil
    }
}

/// Forwards script messages to a weakly-held delegate so the
/// WKUserContentController doesn't retain the coordinator.
final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

/// What the page isn't allowed to download while its text is being read: none of it reaches Reader view from this load.
enum ReaderContentBlocker {
    static let rules = #"""
        [
            {"trigger": {"url-filter": ".*", "resource-type": ["image", "media", "font", "style-sheet"]},
             "action": {"type": "block"}},
            {"trigger": {"url-filter": ".*", "load-type": ["third-party"], "resource-type": ["script", "raw", "svg-document", "popup"]},
             "action": {"type": "block"}},
            {"trigger": {"url-filter": ".*", "load-type": ["third-party"], "load-context": ["child-frame"]},
             "action": {"type": "block"}}
        ]
        """#

    @MainActor
    static func ruleList() async -> WKContentRuleList? {
        do {
            return try await WKContentRuleListStore.default()?.compileContentRuleList(
                forIdentifier: "reader-extraction", encodedContentRuleList: rules)
        } catch {
            NSLog("Reader content rules failed to compile: %@", String(describing: error))
            return nil
        }
    }
}

/// Loads a webpage in an authenticated web session, runs Mozilla Readability.js
/// against the live DOM, and renders the parsed article as a clean reader view.
struct ReaderWebView: PlatformViewRepresentable {
    static let messageHandlerName = "readerContent"

    let url: URL
    let itemID: String
    let fallbackHTML: String?
    var bottomClearance: CGFloat = 0
    /// Reader HTML extracted earlier for this page, shown without loading it again.
    var cachedHTML: String?
    var onExtract: (String) -> Void = { _ in }

    func makeCoordinator() -> ReaderCoordinator {
        let coordinator = ReaderCoordinator()
        coordinator.updateContext(url: url, fallbackHTML: fallbackHTML)
        return coordinator
    }

    #if os(macOS)
    func makeNSView(context: Context) -> WKWebView {
        makeWebView(coordinator: context.coordinator)
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        update(webView: webView, coordinator: context.coordinator)
    }
    #else
    func makeUIView(context: Context) -> WKWebView {
        makeWebView(coordinator: context.coordinator)
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.scrollView.contentInset.bottom = bottomClearance
        update(webView: webView, coordinator: context.coordinator)
    }
    #endif

    private func makeWebView(coordinator: ReaderCoordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        // Shares the default website data store so authenticated sessions carry over.
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.userContentController.add(
            WeakScriptMessageHandler(delegate: coordinator),
            name: Self.messageHandlerName
        )
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        #if os(macOS)
        webView.allowsMagnification = true
        #endif
        return webView
    }

    private func update(webView: WKWebView, coordinator: ReaderCoordinator) {
        coordinator.updateContext(url: url, fallbackHTML: fallbackHTML)
        coordinator.onExtract = onExtract
        guard coordinator.lastItemID != itemID else { return }

        coordinator.updateLastItemID(itemID)
        coordinator.load(url, in: webView, cachedHTML: cachedHTML)
    }

    final class ReaderCoordinator: ExternalLinkNavigationCoordinator, WKScriptMessageHandler {
        private(set) var currentURL = URL(fileURLWithPath: "/")
        private(set) var fallbackHTML: String?
        var didLoadReaderHTML = false
        var onExtract: (String) -> Void = { _ in }
        private var isBlocking = false
        private var loadTask: Task<Void, Never>?

        func load(_ url: URL, in webView: WKWebView, cachedHTML: String?) {
            loadTask?.cancel()
            isBlocking = false
            webView.stopLoading()
            webView.configuration.userContentController.removeAllContentRuleLists()
            if let cachedHTML {
                didLoadReaderHTML = true
                webView.loadHTMLString(cachedHTML, baseURL: url)
                return
            }
            // Nothing still arriving from the last page is read as this one.
            didLoadReaderHTML = true
            loadTask = Task { [weak self, weak webView] in
                let rules = await ReaderContentBlocker.ruleList()
                guard !Task.isCancelled, let self, let webView else { return }
                if let rules {
                    webView.configuration.userContentController.add(rules)
                    self.isBlocking = true
                }
                self.didLoadReaderHTML = false
                webView.load(URLRequest(url: url))
            }
        }

        func updateContext(url: URL, fallbackHTML: String?) {
            guard currentURL != url || self.fallbackHTML != fallbackHTML else { return }
            currentURL = url
            self.fallbackHTML = fallbackHTML
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !didLoadReaderHTML else { return }

            guard !ReaderContentExtractor.readabilitySource.isEmpty else {
                loadFallbackHTML(in: webView)
                return
            }

            webView.evaluateJavaScript(ReaderContentExtractor.readabilityRunnerScript()) { _, error in
                if let error {
                    NSLog("Readability runner failed to evaluate: %@", String(describing: error))
                }
                // The parsed article (or an error) arrives via the message handler.
            }
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == ReaderWebView.messageHandlerName,
                !didLoadReaderHTML,
                let webView = message.webView
            else { return }

            let body = message.body as? [String: Any]
            if let errorDescription = body?["error"] as? String {
                NSLog("Readability parse failed: %@", errorDescription)
            }

            let content = (body?["content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let extractedTextLength = ReaderContentExtractor.plainTextLength(fromHTML: content)

            guard extractedTextLength >= ReaderContentExtractor.minimumExtractedTextLength else {
                // The page may need something that was blocked to write its text, so it gets one full load.
                if isBlocking {
                    isBlocking = false
                    userContentController.removeAllContentRuleLists()
                    webView.load(URLRequest(url: currentURL))
                } else {
                    loadFallbackHTML(in: webView)
                }
                return
            }

            didLoadReaderHTML = true
            // Reader view loads its pictures.
            userContentController.removeAllContentRuleLists()
            let readerHTML = ReaderContentExtractor.readerHTML(
                body: content,
                sourceURL: currentURL,
                title: body?["title"] as? String ?? "",
                byline: body?["byline"] as? String ?? ""
            )
            onExtract(readerHTML)
            webView.loadHTMLString(readerHTML, baseURL: currentURL)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            showFallbackAfterFailure(in: webView, error: error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            showFallbackAfterFailure(in: webView, error: error)
        }

        /// The page could not be loaded (offline, DNS, timeout): show the feed's own copy. A cancelled load is not a failure.
        private func showFallbackAfterFailure(in webView: WKWebView, error: Error) {
            let nsError = error as NSError
            let wasInterrupted =
                nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
                || nsError.domain == "WebKitErrorDomain" && nsError.code == 102
            guard !didLoadReaderHTML, !wasInterrupted else { return }
            loadFallbackHTML(in: webView)
        }

        /// The feed's own copy of the article, or a short note when it has none.
        private func loadFallbackHTML(in webView: WKWebView) {
            var body = (fallbackHTML ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if body.isEmpty {
                body = "<p>This article can't be shown in Reader view. Switch to Web to open the page.</p>"
            }

            didLoadReaderHTML = true
            webView.configuration.userContentController.removeAllContentRuleLists()
            let readerHTML = ReaderContentExtractor.readerHTML(body: body, sourceURL: currentURL)
            webView.loadHTMLString(readerHTML, baseURL: currentURL)
        }
    }
}

private func openExternalURL(_ url: URL) {
    #if os(macOS)
    NSWorkspace.shared.open(url)
    #else
    UIApplication.shared.open(url)
    #endif
}
