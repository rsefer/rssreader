import SwiftUI

struct RSSFeedFilterButton: View {
		let subscriptions: [FeedSubscription]
		@Binding var selectedSubscriptionID: String?
		let selectedTitle: String

	var body: some View {
		Menu {
			Button("All Feeds") { selectedSubscriptionID = nil }
			Divider()
			ForEach(subscriptions) { subscription in
				Button {
					selectedSubscriptionID = subscription.id
				} label: {
					Label(subscription.title, lucide: .check)
				}
			}
		} label: {
			LucideIcon.funnel.view(size: 20)
				.foregroundStyle(selectedSubscriptionID != nil ? Theme.accent : Color.primary)
		}
	}
}
