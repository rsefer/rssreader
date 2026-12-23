import SwiftUI

struct SaveToKarakeepButton: View {
    let item: FeedItem
    @ObservedObject var service: KarakeepService

    var body: some View {
        Button("Save to Karakeep", lucide: .bookmark) {
            guard service.isConfigured else {
                service.saveFeedback = .init(
                    message: "Add your server URL and API key in Settings > Karakeep first.", isError: true
                )
                return
            }
            service.saveFeedback = .init(message: "Saving to Karakeep...")
            Task { @MainActor in
                do {
                    let result = try await service.save(item)
                    let links = try KarakeepClient.bookmarkLinks(
                        server: service.serverURL, bookmarkID: result.bookmarkID
                    )
                    let message: String
                    switch result {
                    case .saved:
                        message = "Saved to Karakeep."
                    case .alreadyExists:
                        message = "This article is already in Karakeep."
                    }
                    service.saveFeedback = .init(message: message, bookmarkLinks: links)
                } catch {
                    service.saveFeedback = .init(
                        message: "Could not save to Karakeep: \(error.localizedDescription)", isError: true
                    )
                }
            }
        }
        .disabled(item.url == nil || service.isSaving)
        .help("Save this article to Karakeep")
    }
}
