import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

enum ProgressPublisher {
    static func recentEntries(_ entries: [ListEntry]) -> [ListEntry] {
        // Parse each date once, rather than constructing formatters on every sort comparison.
        entries.enumerated().map { (offset: $0.offset, entry: $0.element, date: WidgetDate.parse($0.element.updatedAt)) }
            .sorted { left, right in
                if left.date == right.date { return left.offset < right.offset }
                return (left.date ?? .distantPast) > (right.date ?? .distantPast)
            }.map(\.entry)
    }
    static func publish(entries: [ListEntry], user: User?) {
        let sorted = recentEntries(entries)
        func item(_ entry: ListEntry) -> ProgressItem {
            ProgressItem(id: entry.id, mediaID: entry.media.id, mediaType: entry.media.mediaType,
                title: entry.media.displayTitle, imageURL: entry.media.imageUrl, progress: entry.progress ?? 0,
                total: entry.media.total, unit: entry.media.unit, status: entry.status, accentRGB: user?.accountTheme.accentRGB,
                lastUpdated: WidgetDate.parse(entry.updatedAt), availableEpisodes: entry.media.needsEpisodeReleaseCheck ? nil : entry.media.availableEpisodeCount)
        }
        let items = sorted.filter(\.active).prefix(8).map(item)
        // Upcoming needs membership in the full library, rather than just the eight visible titles.
        ProgressCache.write(.init(username: user?.username, updatedAt: .now, items: Array(items),
            accentRGB: user?.accountTheme.accentRGB, listItems: sorted.prefix(12).map(item), libraryIDs: sorted.map(\.id)))
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
    static func clear() {
        ProgressCache.clear()
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
