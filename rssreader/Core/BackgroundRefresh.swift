#if os(iOS)
import BackgroundTasks
import os

/// Asks iOS to wake the app now and then to sync. iOS picks the moment (rarely sooner than 15 minutes), and may skip it
/// when the phone is idle, low on power or the app is seldom opened; the offline cache means a missed one costs nothing.
enum BackgroundRefresh {
    /// Also listed in `Config/Info-iOS.plist` under `BGTaskSchedulerPermittedIdentifiers`.
    static let identifier = "com.seferdesign.rssreader.refresh"
    static let minimumInterval: TimeInterval = 15 * 60

    static func schedule(after interval: TimeInterval) {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: max(interval, minimumInterval))
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            Log.sync.error("Could not schedule a background refresh: \(error.localizedDescription, privacy: .public)")
        }
    }
}
#endif
