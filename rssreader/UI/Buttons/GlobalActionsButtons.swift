import SeferBrand
import SwiftUI

struct GlobalActionsButtons: View {
    @EnvironmentObject private var service: FreshRSSService
    let openSettings: () -> Void

    var body: some View {
        Group {
            OpenSettingsButton(openSettings: openSettings)
            SyncButton()
                .environmentObject(service)
            MarkAllAsReadButton()
                .environmentObject(service)
        }
        #if os(iOS)
        .tint(Brand.foreground)
        #endif
    }
}
