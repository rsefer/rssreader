import SwiftUI

struct FeedSyncStatusView: View {
    @EnvironmentObject private var service: FreshRSSService

    private var statusText: String {
        if service.isLoading {
            return "Syncing feeds…"
        }
        if service.isUpdatingReadStatus {
            return "Saving read updates…"
        }
        if let lastSyncDate = service.lastSyncDate {
            let relativeDate = RelativeDateTimeFormatter().localizedString(for: lastSyncDate, relativeTo: .now)
            return "Last synced \(relativeDate)"
        }
        return "Not synced yet"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    guard !service.isLoading, !service.isUpdatingReadStatus else { return }
                    Task { await service.syncCurrentMode() }
                } label: {
                    HStack(spacing: 8) {
                        if service.isLoading || service.isUpdatingReadStatus {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityLabel(service.isLoading ? "Syncing feeds" : "Saving read updates")
                                .transition(.opacity)
                        } else {
                            (service.syncErrorMessage == nil ? LucideIcon.circleCheck : .triangleAlert).view()
                                .foregroundStyle(service.syncErrorMessage == nil ? Color.secondary : Theme.danger)
                                .transition(.opacity)
                        }

                        Text(statusText)
                            .font(.caption)
                            .foregroundStyle(service.syncErrorMessage == nil ? Color.secondary : Theme.danger)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentTransition(.opacity)
                    }
                    .softAnimation(.softFade, value: statusText)
                    .softAnimation(.softFade, value: service.isLoading || service.isUpdatingReadStatus)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Sync now")
                .accessibilityHint("Syncs your feeds now")

                if service.syncErrorMessage != nil {
                    Button("Retry sync", lucide: .rotateCw) {
                        Task { await service.syncCurrentMode() }
                    }
                    .buttonStyle(.borderless)
                    .disabled(service.isLoading || service.isUpdatingReadStatus)
                }
            }

            if let errorMessage = service.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !service.pendingReadChanges.isEmpty {
                HStack(spacing: 8) {
                    LucideIcon.rotateCw.view()
                        .foregroundStyle(Theme.warning)
                    Text("\(service.pendingReadChanges.count) read update(s) pending")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Retry updates", lucide: .rotateCw) {
                        Task { await service.retryPendingReadChanges() }
                    }
                    .buttonStyle(.borderless)
                    .disabled(service.isLoading || service.isUpdatingReadStatus)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }
}
