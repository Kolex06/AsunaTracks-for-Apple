import Foundation
import CryptoKit

struct ProgressItem: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let mediaID: Int
    let mediaType: String
    let title: String
    let imageURL: String?
    let progress: Int
    let total: Int
    let unit: String
    let status: String
    var accentRGB: [Double]? = nil
    var lastUpdated: Date? = nil
    var releaseDate: Date? = nil
    var episodeNumber: Double? = nil
    var airType: String? = nil
    var availableEpisodes: Int? = nil
    var fraction: Double? { total > 0 ? min(1, max(0, Double(progress) / Double(total))) : nil }
    var progressLabel: String { total > 0 ? "\(max(0, progress)) / \(total)" : "\(max(0, progress)) logged" }
    var statusLabel: String {
        switch status {
        case "watching": "Watching"
        case "reading": "Reading"
        case "planning": "Planned"
        case "completed", "rewatched", "reread": "Completed"
        case "paused": "On hold"
        case "dropped": "Dropped"
        case "rewatching": "Rewatching"
        case "rereading": "Rereading"
        default: status.capitalized
        }
    }
    var url: URL { URL(string: "asunatracks://media/\(mediaType)/\(mediaID)")! }
}
struct ProgressSnapshot: Codable, Sendable {
    let username: String?
    let updatedAt: Date
    let items: [ProgressItem]
    var accentRGB: [Double]? = nil
    var listItems: [ProgressItem]? = nil
    var libraryIDs: [String]? = nil
    var actionNotice: String? = nil
    static var empty: Self { .init(username: nil, updatedAt: .now, items: []) }
}
/// Only display data is stored here. Session cookies stay in the shared Keychain.
enum ProgressCache {
    #if os(macOS)
    static let group = "B6NP2879G2.space.asunatracks.apple"
    #else
    static let group = "group.space.asunatracks.apple"
    #endif
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: group) ?? .standard
    }
    static func read() -> ProgressSnapshot {
        guard let data = defaults.data(forKey: "progressWidgetSnapshot"), let result = try? JSONDecoder().decode(ProgressSnapshot.self, from: data) else { return .empty }
        return result
    }
    static func write(_ snapshot: ProgressSnapshot) {
        defaults.set(try? JSONEncoder().encode(snapshot), forKey: "progressWidgetSnapshot")
    }
    static func setActionNotice(_ message: String?, username: String) {
        var snapshot = read()
        guard snapshot.username == username else { return }
        snapshot.actionNotice = message
        write(snapshot)
    }
    static func coverFileName(for item: ProgressItem) -> String {
        let digest = SHA256.hash(data: Data((item.imageURL ?? "").utf8))
            .prefix(12).map { String(format: "%02x", $0) }.joined()
        return "cover-\(item.mediaType)-\(item.mediaID)-\(digest).data"
    }
    static func imageFile(for item: ProgressItem) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent(coverFileName(for: item))
    }
    static func cacheCover(_ item: ProgressItem) async -> Data? {
        if let file = imageFile(for: item), let cached = try? Data(contentsOf: file) { return cached }
        guard let raw = item.imageURL, let url = URL(string: raw, relativeTo: URL(string: "https://asunatracks.space")), url.scheme == "https" else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12))
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count < 2_000_000 else { return nil }
            if let file = imageFile(for: item) { try? data.write(to: file, options: .atomic) }
            return data
        } catch { return nil }
    }
    static func clear() {
        write(.empty)
        if let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group), let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            for file in files where file.lastPathComponent.hasPrefix("cover-") && file.pathExtension == "data" { try? FileManager.default.removeItem(at: file) }
        }
    }
}

/// Server timestamps may include fractional seconds; missing times stay unknown.
enum WidgetDate {
    static func parse(_ text: String?) -> Date? {
        guard let text else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}

/// Matches the website's next-episode label using the API's absolute timestamp.
enum EpisodeReleaseTime {
    static func label(episode: Double?, timestamp: String?, now: Date = .now, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let prefix = episode.flatMap { $0.isFinite && $0 > 0 ? "Ep " + $0.formatted(.number.locale(locale).precision(.fractionLength(0...1))) : nil } ?? "Next episode"
        guard let date = WidgetDate.parse(timestamp) else { return "\(prefix) · Date not announced" }
        let remaining = date.timeIntervalSince(now)
        guard remaining > 0 else { return "\(prefix) · Awaiting release confirmation" }
        if remaining < 86400 {
            let hours = Int(remaining / 3600), minutes = Int(remaining / 60) % 60
            let countdown = hours > 0 ? "\(hours)h \(minutes)m" : minutes > 0 ? "\(minutes)m" : "<1m"
            return "\(prefix) · in \(countdown)"
        }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        let formatter = DateFormatter(); formatter.locale = locale; formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate(calendar.component(.year, from: date) == calendar.component(.year, from: now) ? "dMMMjm" : "dMMMyjm")
        return "\(prefix) · \(formatter.string(from: date))"
    }
}
