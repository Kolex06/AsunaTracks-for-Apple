import Foundation

struct MessageThreadsPage: Decodable { let items: [MessageThread] }
struct MessageThread: Decodable, Identifiable {
    let id: Int?
    let otherUser: User
    let body: String?
    let unreadCount: Int?
    let deletedAt: String?
    var identity: String { otherUser.username }
}
struct DirectMessagePage: Decodable { let user: User?; let items: [DirectMessage] }
struct DirectMessage: Decodable, Identifiable {
    let id: Int
    let body: String?
    let isMine: Bool?
    let createdAt: String?
    let editedAt: String?
    let deletedAt: String?
}
struct NotificationsPage: Decodable { let items: [TrackNotification]; let unreadCount: Int? }
struct TrackNotification: Decodable, Identifiable {
    let id: Int
    let title: String?
    let body: String?
    let url: String?
    let actor: User?
    let createdAt: String?
    let readAt: String?
}
struct SavedPlaybackPage: Decodable { let items: [SavedPlayback] }
struct SavedPlayback: Decodable, Identifiable {
    let mediaId: Int
    let mediaType: String?
    let episode: Double
    let title: String
    let titleEnglish: String?
    let imageUrl: String?
    let episodeImageUrl: String?
    let episodeTitle: String?
    let positionSeconds: Double?
    let durationSeconds: Double?
    let state: String?
    let source: String?
    let updatedAt: String?
    var id: String { "\(mediaId):\(episode)" }
    var displayTitle: String { titleEnglish.flatMap { $0.isEmpty ? nil : $0 } ?? title }
    var fraction: Double { guard let total = durationSeconds, total > 0 else { return 0 }; return min(1, max(0, (positionSeconds ?? 0) / total)) }
    static func clock(_ seconds: Double?) -> String {
        let value = seconds.flatMap { $0.isFinite ? min(Double(Int.max / 2), max(0, $0)) : nil } ?? 0
        let total = Int(value); return "\(total / 60):" + String(format: "%02d", total % 60)
    }
    static func seconds(_ clock: String) throws -> Int {
        let parts = clock.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]), minutes >= 0, minutes <= 1_000_000, seconds >= 0, seconds < 60 else { throw ServiceError.message("Enter a time as minutes:seconds, for example 12:30.") }
        return minutes * 60 + seconds
    }
}
struct WrappedPage: Decodable {
    let year: Int
    let availableYears: [Int]?
    let user: User?
    let summary: WrappedSummary?
    let topAnime: [Media]?
    let topManga: [Media]?
    let topGenres: [WrappedGenre]?
    let monthlyActivity: [Int]?
    let resolution: String?
    let degeneracy: String?
}
struct WrappedSummary: Decodable {
    let episodesWatched: Int?
    let chaptersRead: Int?
    let animeCompleted: Int?
    let mangaCompleted: Int?
    let daysActive: Int?
    let listActivity: Int?
    let meanScore: Double?
}
struct WrappedGenre: Decodable, Identifiable { let name: String; let kind: String?; let count: Int; var id: String { "\(kind ?? ""):\(name)" } }
struct PointsStorePage: Decodable { let points: Int?; let user: User?; let items: [PointsStoreItem] }
struct PointsStoreItem: Decodable, Identifiable {
    let id: Int
    let name: String
    let description: String?
    let type: String?
    let price: Int?
    let value: String?
    let imageUrl: String?
    let available: Bool?
    let owned: Bool?
    let equipped: Bool?
}

extension APIClient {
    func sendDirectMessage(recipient: String, body: String, editing id: Int? = nil) async throws {
        guard !recipient.isEmpty, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, body.count <= 600 else { throw ServiceError.message("Enter a message of 1–600 characters.") }
        let path = id.map { "api/messages/message/\($0)" } ?? "api/messages"
        let _: MutationAcknowledgement = try await request(path, method: "POST", body: JSONSerialization.data(withJSONObject: ["recipient": recipient, "body": body]))
    }
    func deleteDirectMessage(id: Int) async throws {
        let _: MutationAcknowledgement = try await request("api/messages/message/\(id)", method: "DELETE")
    }
    func markNotificationsRead(id: Int? = nil) async throws {
        let payload: [String: Any] = id.map { ["id": $0] } ?? [:]
        let _: MutationAcknowledgement = try await request("api/notifications/read", method: "POST", body: JSONSerialization.data(withJSONObject: payload))
    }
    func savePlayback(mediaID: Int, episode: Double, position: Int, duration: Int, state: String) async throws {
        guard mediaID > 0, episode.isFinite, episode >= 0, position >= 0, duration >= position, ["playing", "paused", "stopped"].contains(state) else { throw ServiceError.message("Check the episode, position, duration, and playback state.") }
        let _: MutationAcknowledgement = try await request("api/playback-progress", method: "POST", body: JSONSerialization.data(withJSONObject: ["media_id": mediaID, "episode": episode, "position_seconds": position, "duration_seconds": duration, "state": state, "source": "Manual"]))
    }
    func playbackAction(_ action: String, items: [SavedPlayback]) async throws {
        guard ["remove", "watched"].contains(action), !items.isEmpty else { throw ServiceError.message("Choose playback entries first.") }
        let _: MutationAcknowledgement = try await request("api/playback-progress", method: "POST", body: JSONSerialization.data(withJSONObject: ["action": action, "items": items.map { ["media_id": $0.mediaId, "episode": $0.episode] }]))
    }
    func storeAction(_ action: String, item: PointsStoreItem) async throws {
        guard ["buy", "equip", "unequip"].contains(action) else { throw ServiceError.message("Invalid store action.") }
        let path = action == "unequip" ? "api/store/unequip" : "api/store/items/\(item.id)/\(action)"
        let body = action == "unequip" ? try JSONSerialization.data(withJSONObject: ["type": item.type ?? ""]) : Data("{}".utf8)
        let _: MutationAcknowledgement = try await request(path, method: "POST", body: body)
    }
}

/// Catalog diffs can contain strings, arrays, objects, numbers, booleans or null.
enum NativeAPIValue: Decodable, Sendable {
    case text(String), number(Double), bool(Bool), array([NativeAPIValue]), object([String: NativeAPIValue]), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let x = try? c.decode(String.self) { self = .text(x) }
        else if let x = try? c.decode(Bool.self) { self = .bool(x) }
        else if let x = try? c.decode(Double.self) { self = .number(x) }
        else if let x = try? c.decode([NativeAPIValue].self) { self = .array(x) }
        else { self = .object(try c.decode([String: NativeAPIValue].self)) }
    }
    var display: String {
        switch self {
        case .text(let x): x
        case .number(let x): x.formatted()
        case .bool(let x): x ? "Yes" : "No"
        case .array(let x): x.map(\.display).joined(separator: ", ")
        case .object(let x): x.keys.sorted().map { "\($0): \(x[$0]!.display)" }.joined(separator: "\n")
        case .null: "Not set"
        }
    }
}
struct CatalogEditsPage: Decodable { let suggestions: [CatalogEdit] }
struct CatalogEdit: Decodable, Identifiable {
    let id: Int
    let status: String?
    let target: CatalogEditTarget?
    let fields: [String: NativeAPIValue]?
    let note: String?
    let rejectionReason: String?
    let createdAt: String?
}
struct CatalogEditTarget: Decodable {
    let label: String?
    let kind: String?
    let original: [String: NativeAPIValue]?
    let current: [String: NativeAPIValue]?
}

struct NativeMapPage: Decodable {
    let items: [NativeMapPerson]
    let viewerCanIdentify: Bool?
    let minimumAccountAgeDays: Int?
}
struct NativeMapPerson: Decodable, Identifiable {
    let mapKey: String
    let username: String?
    let displayName: String?
    let markerLabel: String?
    let canViewProfile: Bool?
    let mapAnonymous: Bool?
    let mapLocation: NativeMapLocation?
    var id: String { mapKey }
}
struct NativeMapLocation: Decodable { let label: String?; let country: String?; let lat: Double?; let lng: Double?; let precision: String? }
struct NativeAMVPage: Decodable { let items: [NativeAMV] }
struct NativeAMV: Decodable, Identifiable {
    let id: Int?
    let title: String?
    let name: String?
    let url: String
    let folder: String?
    let owner: User?
    let tags: [String]?
    let likeCount: Int?
    let commentCount: Int?
    let saved: Bool?
    let liked: Bool?
    var displayTitle: String { title ?? name ?? "AMV" }
    var safeURL: URL? { URL(string: url, relativeTo: APIClient.origin).flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0.absoluteURL : nil } }
}
struct NativeAMVComments: Decodable { let comments: [CommunityComment]; let item: AMVActionResponse? }
struct AMVActionResponse: Decodable { let liked: Bool?; let userLiked: Bool?; let likeCount: Int?; let saved: Bool? }

extension APIClient {
    func amvAction(id: Int, liked: Bool? = nil, saved: Bool? = nil) async throws -> AMVActionResponse {
        guard id > 0, (liked != nil) != (saved != nil) else { throw ServiceError.message("Choose one AMV action.") }
        let path = liked != nil ? "api/social/like/amv/\(id)" : "api/amvs/\(id)/save"
        let payload: [String: Bool] = liked.map { ["liked": $0] } ?? ["saved": saved ?? false]
        return try await request(path, method: "POST", body: JSONSerialization.data(withJSONObject: payload))
    }
    func commentOnAMV(id: Int, body: String, parentID: Int? = nil) async throws {
        guard id > 0, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ServiceError.message("Write a comment first.") }
        var payload: [String: Any] = ["body": body]
        if let parentID { payload["parent_id"] = parentID }
        let _: MutationAcknowledgement = try await request("api/amvs/\(id)/comments", method: "POST", body: JSONSerialization.data(withJSONObject: payload))
    }
}

enum CatalogSuggestionTarget {
    case media(Media)
    case character(AsunaCharacter)
    var title: String { switch self { case .media(let media): media.displayTitle; case .character(let character): character.name } }
    var fields: [String: String] {
        switch self {
        case .media(let media): ["title": media.title, "title_english": media.titleEnglish ?? "", "title_japanese": media.titleJapanese ?? "", "synopsis": media.synopsis ?? ""]
        case .character(let character): ["name": character.name, "name_kanji": character.nameKanji ?? "", "about": character.about ?? "", "aliases": (character.aliases ?? []).joined(separator: "\n")]
        }
    }
}
struct CatalogSubmitResponse: Decodable { let suggestion: CatalogEdit? }
extension APIClient {
    func suggestCatalogEdit(target: CatalogSuggestionTarget, fields: [String: String], note: String) async throws -> CatalogSubmitResponse {
        guard !fields.isEmpty, fields.keys.allSatisfy({ target.fields[$0] != nil }) else { throw ServiceError.message("Change at least one supported field.") }
        var payload: [String: Any] = ["fields": fields, "note": note]
        switch target {
        case .media(let media): payload["target_type"] = "media"; payload["media_type"] = media.mediaType; payload["media_id"] = media.id
        case .character(let character): payload["target_type"] = "character"; payload["character_id"] = character.id
        }
        return try await request("api/suggestions", method: "POST", body: JSONSerialization.data(withJSONObject: payload))
    }
}
