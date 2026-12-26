import Foundation

struct Genre: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let kind: String?
}

struct CommunityScore: Codable, Hashable {
    let score10: Double?
    let count: Int?
    var rating: Double? = nil
    var displayRating: Double? { rating ?? score10 }
    enum CodingKeys: String, CodingKey { case score10, count, rating }
}

struct Media: Codable, Identifiable, Hashable {
    let id: Int
    let mediaType: String
    let title: String
    let titleEnglish: String?
    let synopsis: String?
    let imageUrl: String?
    let bannerImageUrl: String?
    let score: Double?
    let episodes: Int?
    let chapters: Int?
    let year: Int?
    let status: String?
    let type: String?
    let genres: [Genre]?
    let asunatracksScore: CommunityScore?
    var releasedEpisodes: Int?
    let listEntry: TrackingFields?
    var nextEpisode: Double? = nil
    var nextEpisodeAt: String? = nil
    var trailer: MediaTrailer? = nil
    var raw: MediaRawDetails? = nil
    var trailerVideo: MediaTrailer? {
        guard mediaType == "anime" else { return nil }
        return [trailer, raw?.trailer].compactMap { $0 }.first { $0.videoID != nil }
    }
    var characters: [AsunaCharacter]? = nil
    var trackedCount: Int? = nil
    var favoriteCount: Int? = nil
    var searchCount: Int? = nil
    var titleJapanese: String? = nil
    var volumes: Int? = nil
    var ageRating: String? = nil
    var startDate: String? = nil
    var endDate: String? = nil
    var season: String? = nil
    var recommendationLabel: String? = nil
    var recommendationReason: [String]? = nil
    var similarUserCount: Int? = nil
    var watchOrderAdjusted: Bool? = nil
    var displayTitle: String { titleEnglish.flatMap { $0.isEmpty ? nil : $0 } ?? title }
    var total: Int { (mediaType == "manga" ? chapters : episodes) ?? 0 }
    var unit: String { mediaType == "manga" ? "chapters" : "episodes" }
    var totalLabel: String { "\(total) \(total == 1 ? String(unit.dropLast()) : unit)" }
    var showsNextEpisode: Bool {
        guard mediaType == "anime" else { return false }
        let airing = (status ?? "").lowercased()
        guard !["finished airing", "finished"].contains(airing) else { return false }
        return nextEpisodeAt != nil || airing.contains("airing") || airing.contains("releasing") || airing.contains("not yet") || airing.contains("upcoming")
    }
    func resolvingEpisodeRelease(with details: Media?) -> Media {
        guard let details else { return self }
        var result = self
        if needsEpisodeReleaseCheck { result.releasedEpisodes = details.availableEpisodeCount }
        result.nextEpisode = details.nextEpisode
        result.nextEpisodeAt = details.nextEpisodeAt
        return result
    }
    var needsEpisodeReleaseCheck: Bool {
        mediaType == "anime" && releasedEpisodes == nil && !["finished airing", "finished"].contains((status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
    /// Announced series length is not the number available to watch.
    var availableEpisodeCount: Int? {
        guard mediaType == "anime" else { return nil }
        let airing = (status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if airing.contains("not yet") || airing.contains("not_yet") { return 0 }
        if let releasedEpisodes {
            let released = max(0, releasedEpisodes)
            return total > 0 ? min(total, released) : released
        }
        // Do not guess the release count for an ongoing series.
        if needsEpisodeReleaseCheck { return 0 }
        return max(0, total)
    }
    var identity: String { "\(mediaType):\(id)" }
}

struct MediaRawDetails: Codable, Hashable { var trailer: MediaTrailer? }
struct MediaTrailer: Codable, Hashable {
    var youtubeId: String?
    var url: String?
    var embedUrl: String?
    var title: String?
    var embeddable: Bool?
    var videoID: String? {
        func valid(_ value: String?) -> String? {
            guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines),
                  (6...64).contains(text.count), text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else { return nil }
            return text
        }
        if let id = valid(youtubeId) { return id }
        for raw in [url, embedUrl].compactMap({ $0 }) {
            guard let parsed = URLComponents(string: raw), ["https", "http"].contains(parsed.scheme?.lowercased() ?? ""), let host = parsed.host?.lowercased() else { continue }
            let parts = parsed.path.split(separator: "/").map(String.init)
            if ["youtu.be", "www.youtu.be"].contains(host), let id = valid(parts.first) { return id }
            if ["youtube.com", "www.youtube.com", "m.youtube.com", "youtube-nocookie.com", "www.youtube-nocookie.com"].contains(host) {
                if let id = valid(parsed.queryItems?.first(where: { $0.name == "v" })?.value) { return id }
                if parts.count == 2, ["embed", "shorts", "live", "v"].contains(parts[0]), let id = valid(parts[1]) { return id }
            }
        }
        return nil
    }
    var watchURL: URL? { videoID.flatMap { URL(string: "https://www.youtube.com/watch?v=\($0)") } }
    var thumbnailURL: String? { videoID.map { "https://img.youtube.com/vi/\($0)/hqdefault.jpg" } }
}


extension MediaTrailer {
    init(from decoder: Decoder) throws {
        if let address = try? decoder.singleValueContainer().decode(String.self) {
            self.init(url: address)
            return
        }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            youtubeId: try values.decodeIfPresent(String.self, forKey: .youtubeId),
            url: try values.decodeIfPresent(String.self, forKey: .url),
            embedUrl: try values.decodeIfPresent(String.self, forKey: .embedUrl),
            title: try values.decodeIfPresent(String.self, forKey: .title),
            embeddable: try values.decodeIfPresent(Bool.self, forKey: .embeddable)
        )
    }
}

struct TrackingFields: Codable, Hashable {
    var status: String?
    var progress: Int?
    var progressVolumes: Int?
    var rating: Double?
    var favorite: Bool?
    var notes: String?
    var repeatCount: Int?
    var startDate: String?
    var finishDate: String?
}

struct ListEntry: Codable, Identifiable, Hashable {
    var media: Media
    var status: String
    var progress: Int?
    var progressVolumes: Int?
    var rating: Double?
    var favorite: Bool?
    var notes: String?
    var repeatCount: Int?
    var startDate: String?
    var finishDate: String?
    var updatedAt: String? = nil
    var id: String { media.identity }
    var active: Bool { ["watching", "reading", "rewatching", "rereading"].contains(status) }
    var canAdvance: Bool {
        guard active else { return false }
        let totalLimit = media.total > 0 ? media.total : nil
        let limit = media.mediaType == "anime" && !media.needsEpisodeReleaseCheck ? media.availableEpisodeCount : totalLimit
        return limit.map { max(0, progress ?? 0) < $0 } ?? true
    }
    var waitingForEpisode: Bool {
        media.mediaType == "anime" && active && !canAdvance && (media.total == 0 || max(0, progress ?? 0) < media.total)
    }
}

struct User: Codable, Identifiable {
    let id: Int
    let username: String
    let displayName: String?
    var avatarUrl: String? = nil
    var bannerUrl: String? = nil
    var bio: String? = nil
    var role: String? = nil
    var isSponsor: Bool? = nil
    var showNsfw: Bool? = nil
    var profilePrivate: Bool? = nil
    var watchingNowPrivate: Bool? = nil
    var playbackListPrivate: Bool? = nil
    var malSyncInterval: String? = nil
    var activityProgressWindow: Int? = nil
    var uiTheme: String? = nil
    var uiAccentColor: String? = nil
    var uiColorIntensity: Double? = nil
    var accountTheme: AccountTheme { AccountTheme(name: uiTheme, hex: uiAccentColor, intensity: uiColorIntensity) }
}
struct MediaPage: Decodable { let items: [Media]; let pagination: Pagination? }
struct Pagination: Decodable { let hasNextPage: Bool? }
struct DetailResponse: Decodable { let media: Media }
struct ListResponse: Codable { let items: [ListEntry]; var theme: AccountTheme? = nil }
struct UserResponse: Decodable { let user: User? }
struct GenreResponse: Decodable { let genres: [Genre] }
struct APIMessage: Decodable { let error: String? }

enum LibraryStatus: String, CaseIterable, Identifiable {
    case watching, planning, completed, onHold = "paused", dropped, rewatching
    var id: String { rawValue }
    var label: String {
        switch self {
        case .watching: "In progress"
        case .planning: "Planned"
        case .completed: "Completed"
        case .onHold: "On hold"
        case .dropped: "Dropped"
        case .rewatching: "Revisiting"
        }
    }
    func value(for media: Media) -> String {
        if media.mediaType == "manga" {
            if self == .watching { return "reading" }
            if self == .rewatching { return "rereading" }
        }
        return rawValue
    }
    func matches(_ entry: ListEntry) -> Bool { value(for: entry.media) == entry.status }
}

enum Coding {
    static var decoder: JSONDecoder { let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase; return d }
    static var encoder: JSONEncoder { let e = JSONEncoder(); e.keyEncodingStrategy = .convertToSnakeCase; return e }
}

/// Matches the website's preset/custom-color selection and intensity calculation.
struct AccountTheme: Codable, Equatable {
    var name: String? = nil
    var hex: String? = nil
    var intensity: Double? = nil
    static let presets = ["pink": "ff3f8d", "blue": "38bdf8", "green": "34d399", "gold": "f59e0b", "red": "ef4444", "mono": "cbd5e1"]
    static func normalized(_ value: String?) -> String? {
        var text = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasPrefix("#") { text.removeFirst() }
        guard [3, 6].contains(text.count), text.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
        return text
    }
    var accentRGB: [Double] {
        let preset = Self.presets[name ?? "pink"] ?? Self.presets["pink"]!
        let custom = Self.normalized(hex)
        let selected = custom.map { Self.presets.values.contains($0) && $0 != preset ? preset : $0 } ?? preset
        let value = UInt32(selected, radix: 16)!
        let raw = [Double((value >> 16) & 255), Double((value >> 8) & 255), Double(value & 255)]
        let amount = min(100, max(15, intensity == nil || intensity == 0 || !(intensity!.isFinite) ? 74 : intensity!)) / 100
        return zip([148.0, 163, 184], raw).map { ($0 + ($1 - $0) * amount) / 255 }
    }
    var secondaryRGB: [Double] {
        let rgb = accentRGB
        let r = rgb[0], g = rgb[1], b = rgb[2]
        let high = rgb.max()!, low = rgb.min()!, d = high - low
        let lightness = (high + low) / 2
        var hue = 0.0, saturation = 0.0
        if d != 0 {
            saturation = lightness > 0.5 ? d / (2 - high - low) : d / (high + low)
            if high == r { hue = (g - b) / d + (g < b ? 6 : 0) }
            else if high == g { hue = (b - r) / d + 2 }
            else { hue = (r - g) / d + 4 }
            hue /= 6
        }
        let h = (hue + 28 / 360).truncatingRemainder(dividingBy: 1)
        let s = min(1, saturation + 0.08), l = min(0.78, max(0.18, lightness + 0.04))
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s, a = 2 * l - q
        func channel(_ input: Double) -> Double {
            var t = input
            if t < 0 { t += 1 }; if t > 1 { t -= 1 }
            if t < 1 / 6 { return a + (q - a) * 6 * t }
            if t < 0.5 { return q }
            if t < 2 / 3 { return a + (q - a) * (2 / 3 - t) * 6 }
            return a
        }
        return [channel(h + 1 / 3), channel(h), channel(h - 1 / 3)]
    }
}

struct AsunaCharacter: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let nameKanji: String?
    let imageUrl: String?
    let about: String?
    let aliases: [String]?
    let favoriteCount: Int?
    let appearanceCount: Int?
    let media: [Media]?
    let voiceActors: [CharacterVoice]?
    var imageFallbacks: [String]? = nil
}
struct CharacterVoice: Codable, Hashable {
    let person: VoicePerson?
    let language: String?
}
struct VoicePerson: Codable, Hashable {
    let name: String?
}
struct CharacterPage: Decodable { let items: [AsunaCharacter]; let pagination: Pagination?; var hasNext: Bool? = nil }
struct CharacterResponse: Decodable { let character: AsunaCharacter }

struct NovelCatalogPage: Decodable {
    let items: [Media]
    let hasNext: Bool
    let total: Int?
}

struct EpisodePage: Decodable {
    let items: [MediaEpisode]
    let hasNext: Bool?
    let total: Int?
    let pagination: EpisodePagination?
    var hasMore: Bool { pagination?.hasNextPage ?? hasNext ?? false }
}
struct EpisodePagination: Decodable { let hasNextPage: Bool? }
struct EpisodeVotes: Decodable {
    let up: Int?
    let down: Int?
    let score: Int?
    let userVote: Int?
    func toggling(_ direction: Int) -> Int { userVote == direction ? 0 : direction }
}
struct MediaEpisode: Decodable, Identifiable {
    let id: Int
    let episodeNumber: Double?
    let title: String?
    let aired: String?
    let imageUrl: String?
    let coverImageUrl: String?
    let filler: Bool?
    let recap: Bool?
    let watchedAt: String?
    var votes: EpisodeVotes?
    var number: String { episodeNumber.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "?" }
}

/// Matches the site's bannerFaceCrop scoring, including headroom and groups of faces.
enum BannerFaceFocus {
    static func position(faces: [[Double]], visible: Double, axis: Int, fallback: Double) -> Double {
        let fallback = fallback.isFinite ? min(1, max(0, fallback)) : 0.5
        guard [0, 1].contains(axis), visible.isFinite, visible > 0, visible < 1 else { return fallback }
        let limit = 1 - visible
        let regions = faces.compactMap { box -> (start: Double, end: Double, weight: Double)? in
            guard box.count == 4, box.allSatisfy({ $0.isFinite && (0...1).contains($0) }),
                  box[0] < box[2], box[1] < box[3] else { return nil }
            let length = box[axis + 2] - box[axis]
            return (max(0, box[axis] - length * (axis == 1 ? 0.38 : 0.22)),
                    min(1, box[axis + 2] + length * 0.2),
                    sqrt((box[2] - box[0]) * (box[3] - box[1])))
        }
        guard !regions.isEmpty else { return fallback }
        func clamp(_ start: Double) -> Double { max(0, min(limit, start)) }
        let preferred = fallback * limit
        var candidates = [preferred, 0, limit]
        for region in regions {
            candidates += [clamp(region.start), clamp(region.end - visible), clamp((region.start + region.end - visible) / 2)]
        }
        var best = preferred, bestScore = -Double.infinity
        for start in candidates {
            let end = start + visible
            var score = -abs(start - preferred) * 0.001
            for region in regions {
                let overlap = max(0, min(end, region.end) - max(start, region.start))
                let coverage = overlap / (region.end - region.start)
                score += region.weight * (pow(coverage, 3) - coverage * abs(start + visible / 2 - (region.start + region.end) / 2) * 0.12)
            }
            if score > bestScore { best = start; bestScore = score }
        }
        return best / limit
    }
}
