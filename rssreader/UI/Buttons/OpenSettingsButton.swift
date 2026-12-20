import SwiftUI

struct OpenSettingsButton: View {
    let openSettings: () -> Void

    var body: some View {
        Button("Settings", lucide: .settings) {
            openSettings()
        }
        .help("Settings")

    }
}
