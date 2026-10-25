import Foundation
import Observation

struct RecommendationContext: Hashable {
    let accountID: Int?
    let libraryRevision: String
    let showNsfw: Bool?
    init(accountID: Int?, libraryRevision: String, showNsfw: Bool?) {
        self.accountID = accountID; self.libraryRevision = libraryRevision; self.showNsfw = showNsfw
    }
    init(user: User?, entries: [ListEntry]) {
        self.init(accountID: user?.id, libraryRevision: entries.map {
            "\($0.id):\($0.status):\($0.progress ?? 0):\($0.rating ?? -1):\($0.favorite ?? false):\($0.repeatCount ?? 0):\($0.updatedAt ?? "")"
        }.sorted().joined(separator: "|"), showNsfw: user?.showNsfw)
    }
}

/// Account-scoped, in-memory results. A late response can never replace a newer account/list.
@MainActor @Observable
final class RecommendationFeed {
    private(set) var response: DiscoverRecommendationResponse?
    private(set) var context: RecommendationContext?
    private(set) var loading = false
    private(set) var error: String?
    @ObservationIgnored private var requestID = UUID()
    @ObservationIgnored private var loadedAt: Date?

    func load(context next: RecommendationContext, api: APIClient = .shared, force: Bool = true) async {
        if !force, context == next, response != nil, let loadedAt, Date.now.timeIntervalSince(loadedAt) < 120 { return }
        let request = UUID()
        requestID = request
        if context != next { response = nil }
        context = next
        error = nil
        guard next.accountID != nil else { response = nil; loading = false; return }
        loading = true
        defer { if request == requestID { loading = false } }
        do {
            let result: DiscoverRecommendationResponse = try await api.request("api/discover/section", query: ["section": "for-you"])
            try Task.checkCancellation()
            guard request == requestID, context == next else { return }
            response = result; loadedAt = .now
        } catch {
            guard request == requestID, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}

/// Loads Discover rails independently before scrolling, with bounded network work.
@MainActor @Observable
final class DiscoverCatalogFeed {
    private(set) var media: [String: [Media]] = [:]
    private(set) var characters: [AsunaCharacter] = []
    private(set) var loading: Set<String> = []
    private(set) var errors: [String: String] = [:]
    @ObservationIgnored private var scope: String?
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var generation = UUID()
    static let sections = ["spotlight", "season", "upcoming", "hidden", "tracked", "anime", "manga", "characters", "recent"]
    private enum Payload { case media([Media]), characters([AsunaCharacter]) }

    func load(scope next: String, api: APIClient = .shared) async {
        if scope == next && loaded { return }
        let token = UUID(); generation = token
        if scope != next { media = [:]; characters = []; errors = [:] }
        scope = next; loaded = false; loading = Set(Self.sections)
        // Void child tasks avoid returning actor-isolated payloads through task-group futures.
        // Each worker publishes on the main actor as soon as its next section is ready.
        await withTaskGroup(of: Void.self) { group in
            for worker in 0..<3 {
                let sections = stride(from: worker, to: Self.sections.count, by: 3).map { Self.sections[$0] }
                group.addTask { [weak self] in
                    for section in sections {
                        guard !Task.isCancelled else { return }
                        do {
                            let payload = try await Self.fetch(section, api: api)
                            await self?.finish(payload, error: nil, section: section, token: token)
                        } catch {
                            guard !Task.isCancelled else { return }
                            await self?.finish(nil, error: error.localizedDescription, section: section, token: token)
                        }
                    }
                }
            }
            await group.waitForAll()
        }
        if generation == token { loaded = loading.isEmpty && !Task.isCancelled; loading = [] }
    }
    func retry(_ section: String, api: APIClient = .shared) async {
        guard Self.sections.contains(section), !loading.contains(section) else { return }
        let token = generation
        loading.insert(section); errors[section] = nil
        defer { if generation == token { loading.remove(section) } }
        do {
            let payload = try await Self.fetch(section, api: api)
            guard generation == token, !Task.isCancelled else { return }
            apply(payload, error: nil, section: section)
        } catch {
            if generation == token, !Task.isCancelled { errors[section] = error.localizedDescription }
        }
    }
    private func finish(_ payload: Payload?, error: String?, section: String, token: UUID) {
        guard generation == token, !Task.isCancelled else { return }
        apply(payload, error: error, section: section)
        loading.remove(section)
    }
    private func apply(_ payload: Payload?, error: String?, section: String) {
        switch payload {
        case .media(let items): media[section] = items
        case .characters(let items): characters = items
        case nil: break
        }
        errors[section] = error
    }
    private static func fetch(_ section: String, api: APIClient) async throws -> Payload {
        if section == "characters" {
            let page: CharacterPage = try await api.request("api/discover/section", query: ["section": section])
            return .characters(page.items)
        }
        let page: MediaPage = try await api.request(section == "spotlight" ? "api/discover/spotlight" : "api/discover/section",
            query: section == "spotlight" ? [:] : ["section": section])
        return .media(page.items)
    }
}
