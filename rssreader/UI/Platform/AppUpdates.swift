#if os(macOS)
import SDCUpdate

extension AppUpdater {
    /// Looks for newer releases and installs them through sdc-update, from the checkout `make install-mac` registered.
    /// Tests and the demo never ask.
    static let reader = AppUpdater(name: "Reader", backend: AppBootstrap.isRunningTests || AppBootstrap.isDemoMode ? nil : HelperBackend())
}
#endif
