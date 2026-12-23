import SeferBrand
import SeferUI
import SwiftUI

struct AutoRefreshSettingsTabView: View {
    @EnvironmentObject private var service: FreshRSSService

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 14) {
            autoRefreshSection

            Text("Reader refreshes while it is open, and when you switch back to it after a few minutes away.")
                .font(BrandFont.tiny)
                .foregroundStyle(Brand.mutedForeground)
        }
        #else
        Form {
            autoRefreshSection
        }
        .themedForm()
        #if os(macOS)
        .padding()
        #endif
        #endif
    }

    @ViewBuilder
    private var autoRefreshSection: some View {
        #if os(macOS)
        SettingsCard(
            title: "Automatic Refresh",
            subtitle: "Keep feeds synced while the app is open"
        ) {
            autoRefreshContent
        }
        #else
        Section("Auto Refresh") {
            autoRefreshContent
        }
        #endif
    }

    @ViewBuilder
    private var autoRefreshContent: some View {
        autoRefreshRow("Enable automatic refresh") {
            Toggle("Enable automatic refresh", isOn: $service.autoRefreshEnabled)
                .toggleStyle(.switch)
                #if os(macOS)
            .labelsHidden()
                #endif
        }

        autoRefreshDivider

        autoRefreshRow("Refresh interval") {
            HStack {
                #if !os(macOS)
                Text("Refresh every")
                #endif
                Spacer()
                Text("\(service.autoRefreshIntervalMinutes) minute\(service.autoRefreshIntervalMinutes == 1 ? "" : "s")")
                Stepper(value: $service.autoRefreshIntervalMinutes, in: 1...240) {
                }
            }

            .disabled(!service.autoRefreshEnabled)
        }

        #if !os(macOS)
        Text(
            "When enabled, feeds sync automatically while the app is open and when you return to it. iOS may also refresh them in the background from time to time, so you open to the latest articles. How often is up to iOS."
        )
        .font(BrandFont.tiny)
        .foregroundStyle(Brand.mutedForeground)
        #endif
    }

    @ViewBuilder
    private func autoRefreshRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        #if os(macOS)
        SettingsRow(title: title, detail: nil, content: content)
        #else
        content()
        #endif
    }

    @ViewBuilder
    private var autoRefreshDivider: some View {
        #if os(macOS)
        Hairline()
        #endif
    }
}
