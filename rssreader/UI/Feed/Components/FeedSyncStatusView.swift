import SeferBrand
import SwiftUI

struct FeedSyncStatusView: View {
    @EnvironmentObject private var service: FreshRSSService
    /// Keeps "Syncing feeds…" up for the whole manual refresh, including the beat held after a fast answer.
    @State private var isRefreshing = false

    private var isSyncing: Bool { service.isLoading || isRefreshing }

    private var statusText: String {
        if isSyncing {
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
                    guard !isSyncing, !service.isUpdatingReadStatus else { return }
                    isRefreshing = true
                    Task {
                        await service.refreshCurrentMode()
                        isRefreshing = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isSyncing || service.isUpdatingReadStatus {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityLabel(isSyncing ? "Syncing feeds" : "Saving read updates")
                                .transition(.opacity)
                        } else {
                            (service.syncErrorMessage == nil ? LucideIcon.circleCheck : .triangleAlert).view()
                                .foregroundStyle(service.syncErrorMessage == nil ? Color.secondary : Brand.danger)
                                .transition(.opacity)
                        }

                        Text(statusText)
                            .font(.caption)
                            .foregroundStyle(service.syncErrorMessage == nil ? Color.secondary : Brand.danger)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentTransition(.opacity)
                    }
                    .softAnimation(.softFade, value: statusText)
                    .softAnimation(.softFade, value: isSyncing || service.isUpdatingReadStatus)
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
                    .foregroundStyle(Brand.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !service.pendingReadChanges.isEmpty {
                HStack(spacing: 8) {
                    LucideIcon.rotateCw.view()
                        .foregroundStyle(Brand.warning)
                    Text("\(service.pendingReadChanges.count) read update(s) pending")
                        .font(.caption)
                        .foregroundStyle(Brand.warning)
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
