import SeferBrand
import SwiftUI
import Kingfisher

private final class ThumbnailRequestModifier: ImageDownloadRequestModifier {
    private let timeout: TimeInterval

    init(timeout: TimeInterval = 8) {
        self.timeout = timeout
    }

    func modified(for request: URLRequest) -> URLRequest? {
        var modifiedRequest = request
        modifiedRequest.timeoutInterval = timeout
        // Nothing is downloaded in Low Data Mode; pictures already cached still show.
        modifiedRequest.allowsConstrainedNetworkAccess = false
        return modifiedRequest
    }
}

private final class ThumbnailURLPolicy {
    static let shared = ThumbnailURLPolicy()

    /// When each URL last failed. A failure is remembered for a while rather than for the whole session, because a
    /// timeout while offline would otherwise hide that picture until the app is relaunched.
    private var failedURLs: [String: Date] = [:]
    private let lock = NSLock()
    private let failureMemory: TimeInterval = 10 * 60
    private let maxRememberedFailures = 500

    private let disallowedExtensions: Set<String> = [
        "html", "htm", "php", "asp", "aspx", "jsp", "cgi", "cfm",
    ]

    private init() {}

    func shouldAttempt(_ url: URL) -> Bool {
        guard isSupportedURL(url), !isKnownFailed(url) else {
            return false
        }

        let ext = url.pathExtension.lowercased()
        if ext.isEmpty {
            return true
        }

        return !disallowedExtensions.contains(ext)
    }

    func markFailed(_ url: URL) {
        lock.withLock {
            if failedURLs.count >= maxRememberedFailures {
                let cutoff = Date().addingTimeInterval(-failureMemory)
                failedURLs = failedURLs.filter { $0.value > cutoff }
                if failedURLs.count >= maxRememberedFailures { failedURLs.removeAll() }
            }
            failedURLs[url.absoluteString] = Date()
        }
    }

    private func isKnownFailed(_ url: URL) -> Bool {
        lock.withLock {
            guard let failedAt = failedURLs[url.absoluteString] else { return false }
            if Date().timeIntervalSince(failedAt) < failureMemory { return true }
            failedURLs.removeValue(forKey: url.absoluteString)
            return false
        }
    }

    private func isSupportedURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), (scheme == "http" || scheme == "https") else {
            return false
        }

        return !(url.host?.isEmpty ?? true)
    }
}

struct RemoteThumbnailView: View {
    let primaryURL: URL?
    let fallbackURL: URL?
    let loadImages: Bool
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    let placeholderIcon: LucideIcon

    @State private var activeURL: URL?
    @State private var isHeldBack = false

    private let requestModifier = ThumbnailRequestModifier()

    var body: some View {
        Group {
            if loadImages, !isHeldBack, let displayURL = displayURL {
                remoteImage(for: displayURL)
            } else {
                placeholder
            }
        }
        .frame(width: width, height: height)
        .background(Brand.hover)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .onAppear {
            isHeldBack = false
            activeURL = initialURL()
        }
        .onChange(of: primaryURL?.absoluteString, initial: false) { _, _ in
            isHeldBack = false
            activeURL = initialURL()
        }
        .onChange(of: fallbackURL?.absoluteString, initial: false) { _, _ in
            activeURL = initialURL()
        }
        .onChange(of: loadImages, initial: false) { _, _ in
            activeURL = initialURL()
        }
    }

    private var displayURL: URL? {
        if let activeURL, ThumbnailURLPolicy.shared.shouldAttempt(activeURL) {
            return activeURL
        }

        let fallbackCandidate = selectPreferredURL(primary: fallbackURL, fallback: nil)
        if let fallbackCandidate, ThumbnailURLPolicy.shared.shouldAttempt(fallbackCandidate) {
            return fallbackCandidate
        }

        return nil
    }

    private func initialURL() -> URL? {
        selectPreferredURL(primary: primaryURL, fallback: fallbackURL)
    }

    private func selectPreferredURL(primary: URL?, fallback: URL?) -> URL? {
        if let primary, ThumbnailURLPolicy.shared.shouldAttempt(primary) {
            return primary
        }

        if let fallback, ThumbnailURLPolicy.shared.shouldAttempt(fallback) {
            return fallback
        }

        return nil
    }

    private func handleFailure(for url: URL) {
        ThumbnailURLPolicy.shared.markFailed(url)

        if primaryURL == url {
            activeURL = selectPreferredURL(primary: fallbackURL, fallback: nil)
        } else {
            activeURL = nil
        }
    }

    @ViewBuilder
    private func remoteImage(for displayURL: URL) -> some View {
        let isFavicon = isGoogleFaviconURL(displayURL)
        let scale = PlatformDisplayScale.current
        KFImage.url(displayURL)
            .requestModifier(requestModifier)
            .setProcessor(DownsamplingImageProcessor(size: CGSize(width: width * scale, height: height * scale)))
            .scaleFactor(scale)
            .memoryCacheExpiration(isFavicon ? .days(7) : .seconds(300))
            .diskCacheExpiration(isFavicon ? .days(30) : .days(7))
            .fade(duration: 0.2)
            .placeholder {
                ProgressView()
                    .scaleEffect(0.6)
            }
            .onFailure { error in
                // Scrolled away mid-download; the picture is fine.
                guard !error.isTaskCancelled else { return }
                // Low Data Mode, not a bad picture: don't remember it as failed.
                if case .responseError(reason: .URLSessionError(let underlying)) = error,
                    (underlying as? URLError)?.networkUnavailableReason == .constrained
                {
                    isHeldBack = true
                    return
                }
                handleFailure(for: displayURL)
            }
            .cancelOnDisappear(true)
            .resizable()
            .scaledToFill()
    }

    private func isGoogleFaviconURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "www.google.com" && url.path == "/s2/favicons"
    }

    private var placeholder: some View {
        placeholderIcon.image
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: min(width, height) * 0.48, height: min(width, height) * 0.48)
            .foregroundStyle(Brand.subtleForeground)
    }
}

private enum PlatformDisplayScale {
    static var current: CGFloat {
        #if os(macOS)
        return NSScreen.main?.backingScaleFactor ?? 2
        #else
        return UITraitCollection.current.displayScale > 0 ? UITraitCollection.current.displayScale : 3
        #endif
    }
}
