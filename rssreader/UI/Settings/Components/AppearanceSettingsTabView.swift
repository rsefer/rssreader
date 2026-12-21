import SeferBrand
import SwiftUI

struct AppearanceSettingsTabView: View {
    var body: some View {
        #if os(macOS)
        SettingsCard(title: "App Icon", subtitle: "Light, dark, or follow the system") {
            AppIconPicker()
        }
        #else
        Form {
            Section("App Icon") {
                AppIconPicker()
            }
        }
        .themedForm()
        #endif
    }
}

/// The app icon: System (light or dark with the device, the default), or Light or Dark always.
private struct AppIconPicker: View {
    @AppStorage(AppIconChoice.key) private var raw = AppIconChoice.system.rawValue

    private var choice: AppIconChoice { AppIconChoice.stored(raw) }

    var body: some View {
        if AppIconChoice.canChange {
            VStack(alignment: .leading, spacing: 12) {
                Picker("App icon", selection: $raw) {
                    ForEach(AppIconChoice.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 14) {
                    ForEach([AppIconChoice.light, .dark]) { option in
                        sample(option)
                    }
                    Spacer(minLength: 0)
                }

                Text(Self.note)
                    .font(BrandFont.small)
                    .foregroundStyle(Brand.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .onChange(of: raw, initial: true) {
                #if os(macOS)
                choice.apply()
                #else
                Task { await choice.apply() }
                #endif
            }
        }
    }

    /// A picture of one icon, outlined when it is in use (both for System).
    private func sample(_ option: AppIconChoice) -> some View {
        let chosen = choice == .system || choice == option
        let shape = RoundedRectangle(cornerRadius: 56 * 0.2237, style: .continuous)
        return VStack(spacing: 4) {
            Image(option.assetName ?? "")
                .resizable()
                .frame(width: 56, height: 56)
                .clipShape(shape)
                .overlay(shape.stroke(chosen ? Brand.primary : Brand.divider, lineWidth: chosen ? 2 : 1))
            Text(option.title)
                .font(BrandFont.small)
                .foregroundStyle(Brand.mutedForeground)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(option.title) icon\(chosen ? ", in use" : "")")
    }

    private static var note: String {
        #if os(macOS)
        "System follows your Mac's light or dark setting. A fixed icon shows in the Dock while the app is open; Finder, and the Dock when the app is closed, keep the System one."
        #else
        "System follows your device's light or dark setting. iOS asks you to confirm a change of icon."
        #endif
    }
}

#Preview("Appearance") {
    AppearanceSettingsTabView()
}
