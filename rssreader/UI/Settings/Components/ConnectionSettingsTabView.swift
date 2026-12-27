import CloudKit
import SeferBrand
import SeferUI
import SwiftUI

struct ConnectionSettingsTabView: View {
    @EnvironmentObject private var service: FreshRSSService

    @Binding var url: String
    @Binding var username: String
    @Binding var password: String
    @Binding var isTesting: Bool
    @Binding var testResult: SettingsView.TestResult?

    let testConnection: () async -> Void
    let saveAndDismiss: () -> Void
    let resultLabel: (SettingsView.TestResult) -> AnyView

    @State private var iCloudAccountStatus: CKAccountStatus = .couldNotDetermine

    var body: some View {
        platformBody
            .task {
                iCloudAccountStatus = (try? await CKContainer(identifier: CloudKitSyncService.containerIdentifier).accountStatus()) ?? .couldNotDetermine
            }
    }

    @ViewBuilder
    private var platformBody: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 14) {
            iCloudStatusSection
            connectionSection

            Text("The Google Reader-compatible API must be enabled in your FreshRSS instance under Administration -> Authentication.")
                .font(BrandFont.tiny)
                .foregroundStyle(Brand.mutedForeground)
        }
        #else
        Form {
            iCloudStatusSection
            connectionSection
        }
        .themedForm()
        #endif
    }

    @ViewBuilder
    private var connectionSection: some View {
        #if os(macOS)
        SettingsCard(
            title: "FreshRSS Connection",
            subtitle: "Server URL and username sync through iCloud"
        ) {
            credentialsContent
        }
        #else
        Section {
            credentialsContent
        } header: {
            Text("FreshRSS Connection")
                .font(BrandFont.heading)
        } footer: {
            Text(
                "Your password stays in Keychain, and your server URL and username sync through iCloud when available. The Google Reader-compatible API must be enabled in your FreshRSS instance under Administration -> Authentication."
            )
            .font(BrandFont.tiny)
            .foregroundStyle(Brand.mutedForeground)
        }
        #endif
    }

    @ViewBuilder
    private var iCloudStatusSection: some View {
        #if os(macOS)
        SettingsCard(title: "iCloud Sync", subtitle: nil) {
            iCloudStatusContent
        }
        #else
        Section("iCloud Sync") {
            iCloudStatusContent
        }
        #endif
    }

    @ViewBuilder
    private var iCloudStatusContent: some View {
        connectionFieldRow("Account") {
            HStack(spacing: 6) {
                (iCloudAccountStatus == .available ? LucideIcon.circleCheck : .circleX).view()
                    .foregroundStyle(iCloudAccountStatus == .available ? Brand.success : Brand.mutedForeground)
                Text(iCloudStatusLabel)
                    .font(BrandFont.tiny)
                    .foregroundStyle(iCloudAccountStatus == .available ? Brand.foreground : Brand.mutedForeground)
            }
        }
    }

    private var iCloudStatusLabel: String {
        switch iCloudAccountStatus {
        case .available: return "Signed in"
        case .noAccount: return "Not signed in to iCloud"
        case .restricted: return "iCloud access restricted"
        case .temporarilyUnavailable: return "iCloud temporarily unavailable"
        case .couldNotDetermine: return "Checking…"
        @unknown default: return "Unknown"
        }
    }

    @ViewBuilder
    private var credentialsContent: some View {
        connectionFieldRow("Server URL") {
            TextField(serverURLPlaceholder, text: $url)
                .textContentType(.URL)
                .textFieldStyle(.roundedBorder)
                .plainTextInput(isURL: true)
        }

        settingsDivider

        connectionFieldRow("Username") {
            TextField("", text: $username)
                .textContentType(.username)
                .textFieldStyle(.roundedBorder)
                .plainTextInput()
        }

        settingsDivider

        connectionFieldRow("Password") {
            SecureField("", text: $password)
                .textContentType(.password)
                .textFieldStyle(.roundedBorder)
                .plainTextInput()
        }

        settingsDivider

        HStack(spacing: 10) {
            Button(isTesting ? "Testing..." : "Test Connection") {
                Task { await testConnection() }
            }
            .buttonStyle(.bordered)
            .disabled(isTesting || url.isEmpty || username.isEmpty || password.isEmpty)

            if isTesting {
                ProgressView()
                    .controlSize(.small)
            }

            Spacer()

            Button("Save", action: saveAndDismiss)
                .buttonStyle(.borderedProminent)
                #if os(macOS)
            .controlSize(.large)
                #endif
                .disabled(url.isEmpty || username.isEmpty || password.isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
        }

        if let testResult {
            resultLabel(testResult)
        }
    }

    @ViewBuilder
    private func connectionFieldRow<Field: View>(_ title: String, @ViewBuilder field: () -> Field) -> some View {
        #if os(macOS)
        SettingsFieldRow(title: title, content: field)
        #else
        LabeledContent(title) {
            field()
        }
        #endif
    }

    @ViewBuilder
    private var settingsDivider: some View {
        #if os(macOS)
        Hairline()
        #endif
    }

    private var serverURLPlaceholder: String {
        #if os(macOS)
        "https://rss.example.com"
        #else
        ""
        #endif
    }
}
