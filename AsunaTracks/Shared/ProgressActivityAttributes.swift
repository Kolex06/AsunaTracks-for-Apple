#if os(iOS)
import ActivityKit
import Foundation

struct ProgressActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var progress: Int
        var total: Int
        var status: String
        var episode: Double? = nil
        var episodeTitle: String? = nil
        var source: String? = nil
        var updatedAt: Date
    }
    let item: ProgressItem
    var deliveryID: String? = nil
}
#endif
