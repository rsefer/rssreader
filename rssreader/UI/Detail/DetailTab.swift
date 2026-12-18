import Foundation

enum DetailTab: String, CaseIterable {
    case web = "Web"
    case reader = "Reader"
    case aiSummary = "AI Summary"

    var icon: LucideIcon {
        switch self {
        case .web: return .globe
        case .reader: return .alignLeft
        case .aiSummary: return .sparkles
        }
    }
}
