import SeferBrand
import SeferUI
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

    private var isBusy: Bool { isSyncing || service.isUpdatingReadStatus }
    private var hasSyncError: Bool { service.syncErrorMessage != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                SidebarStatusLine(
                    statusText,
                    icon: hasSyncError ? "triangle-alert" : "circle-check",
                    tone: hasSyncError ? .danger : .muted,
                    isBusy: isBusy
                ) {
                    isRefreshing = true
                    Task {
                        await service.refreshCurrentMode()
                        isRefreshing = false
                    }
                }
                .help("Sync now")
                .accessibilityHint("Syncs your feeds now")

                if hasSyncError {
                    Button("Retry sync", lucide: .rotateCw) {
                        Task { await service.syncCurrentMode(refreshingSubscriptions: true) }
                    }
                    .buttonStyle(.borderless)
                    .disabled(service.isLoading || service.isUpdatingReadStatus)
                }
            }

            if let errorMessage = service.errorMessage {
                Text(errorMessage)
                    .font(BrandFont.tiny)
                    .foregroundStyle(Brand.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, SidebarMetrics.rowPadding)
            }

            if !service.pendingReadChanges.isEmpty {
                SidebarStatusLine(
                    "\(service.pendingReadChanges.count) read update(s) pending",
                    icon: "rotate-cw",
                    tone: .attention
                ) {
                    Task { await service.retryPendingReadChanges() }
                }
                .disabled(service.isLoading || service.isUpdatingReadStatus)
                .help("Retry updates")
                .accessibilityHint("Retries the read updates")
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
    }
}
