import SeferUI
import SwiftUI

/// The window's toast: the offer to take back "Mark All", and how saving to Karakeep went. The newest one shows, except that an error waits for Undo.
struct AppToasts: ViewModifier {
    @ObservedObject var service: FreshRSSService
    @ObservedObject var karakeep: KarakeepService
    @Environment(\.openURL) private var openURL
    @State private var toast: Toast?
    @State private var undoToastID: UUID?
    private static let undoWindow: Duration = .seconds(8)

    func body(content: Content) -> some View {
        content
            .toast($toast)
            .onChange(of: service.readUndo?.id) { showReadUndo() }
            .onChange(of: karakeep.saveFeedback?.id) { showSaveFeedback() }
            .onChange(of: service.errorMessage) { showError() }
            // Expires with its toast, or on time if another toast has taken its place.
            .task(id: service.readUndo?.id) {
                guard service.readUndo != nil, (try? await Task.sleep(for: Self.undoWindow)) != nil else { return }
                service.dismissReadUndo()
            }
    }

    private func showReadUndo() {
        guard let undo = service.readUndo else {
            if toast?.id == undoToastID { toast = nil }
            // An error that arrived while Undo was up.
            showError()
            return
        }
        let shown = Toast(
            .success, "\(undo.itemIDs.count) marked as \(undo.markedRead ? "read" : "unread")",
            action: ("Undo", { Task { await service.undoMarkAll() } }))
        undoToastID = shown.id
        toast = shown
    }

    /// Waits while Undo is offered, so the error never takes its place.
    private func showError() {
        #if os(iOS)
        // The Mac has these in the sync status, and an empty list shows its own.
        if service.readUndo == nil, let message = service.errorMessage, !service.items.isEmpty {
            toast = Toast(.failure, message)
        }
        #endif
    }

    private func showSaveFeedback() {
        guard let feedback = karakeep.saveFeedback else { return }
        if feedback.isError {
            toast = Toast(.failure, feedback.message)
        } else if let links = feedback.bookmarkLinks {
            toast = Toast(.success, feedback.message, action: ("Open Karakeep", { open(links) }))
        } else {
            // No links and no error yet: the save is still going.
            toast = Toast(.progress, feedback.message)
        }
    }

    /// The Karakeep app if it takes the link, else the web page.
    private func open(_ links: KarakeepClient.BookmarkLinks) {
        openURL(links.appURL) { accepted in
            guard !accepted else { return }
            openURL(links.webURL) { webAccepted in
                if !webAccepted {
                    karakeep.saveFeedback = .init(
                        message: "The bookmark was saved, but Karakeep could not be opened.", isError: true)
                }
            }
        }
    }
}
