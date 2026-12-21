import SeferBrand
import SwiftUI

/// Offers to take back "Mark All as Read" for a few seconds, since it can touch hundreds of articles.
struct ReadUndoToast: ViewModifier {
    @ObservedObject var service: FreshRSSService
    private static let visibleFor: Duration = .seconds(8)

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom) {
                if let undo = service.readUndo {
                    let message = "\(undo.itemIDs.count) marked as read"
                    HStack(spacing: 8) {
                        LucideIcon.circleCheck.view(size: 14)
                            .foregroundStyle(Brand.success)
                            .accessibilityHidden(true)
                        Text(message)
                            .font(BrandFont.small)
                            .foregroundStyle(Brand.foreground)
                            .lineLimit(1)
                        Button("Undo") { Task { await service.undoMarkAllAsRead() } }
                            .buttonStyle(.plain)
                            .font(BrandFont.small.weight(.semibold))
                            .foregroundStyle(Brand.primary)
                        Button("Dismiss", lucide: .circleX) { service.dismissReadUndo() }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                            .foregroundStyle(Brand.subtleForeground)
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 14)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Brand.divider, lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .transition(.opacity)
                    .task(id: undo.id) {
                        AccessibilityNotification.Announcement(message).post()
                        try? await Task.sleep(for: Self.visibleFor)
                        if !Task.isCancelled { service.dismissReadUndo() }
                    }
                }
            }
            .softAnimation(.softFade, value: service.readUndo?.id)
    }
}
