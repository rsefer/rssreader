import SeferBrand
import SeferUI
import SwiftUI

struct EmptyDetailPlaceholderView: View {
    let isConfigured: Bool
    let openSettings: () -> Void

    var body: some View {
        Empty("Select an article to read", icon: "newspaper") {
            if !isConfigured {
                Button("Open Settings", action: openSettings)
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.primary)
            }
        }
    }
}
