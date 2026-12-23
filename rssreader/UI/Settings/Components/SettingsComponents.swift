import SeferBrand
import SwiftUI

#if os(macOS)
struct SettingsCard<Content: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(BrandFont.heading)
                    .foregroundStyle(Brand.foreground)
                if let subtitle {
                    Text(subtitle)
                        .font(BrandFont.small)
                        .foregroundStyle(Brand.mutedForeground)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                content
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.raised, in: RoundedRectangle(cornerRadius: BrandLayout.radiusMedium))
        .overlay(RoundedRectangle(cornerRadius: BrandLayout.radiusMedium).strokeBorder(Brand.divider, lineWidth: 1))
    }
}

struct SettingsRow<Content: View>: View {
    let title: String
    let detail: String?
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(BrandFont.body)
                if let detail {
                    Text(detail)
                        .font(BrandFont.small)
                        .foregroundStyle(Brand.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 20)

            content
        }
    }
}

struct SettingsFieldRow<Content: View>: View {
    let title: String
    var titleWidth: CGFloat = 120
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 16) {
            Text(title)
                .lineLimit(1)
                .frame(width: titleWidth, alignment: .leading)

            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
#endif

extension View {
    /// A settings form on the iPhone and iPad: grouped rows on the page's own colors.
    func themedForm() -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(Brand.sidebar)
            .listRowBackground(Brand.background)
            .listRowSeparatorTint(Brand.divider)
    }
}
