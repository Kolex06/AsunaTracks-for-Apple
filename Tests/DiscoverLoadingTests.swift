import Foundation

private final class DiscoverStub: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    static var active = 0
    static var maximum = 0
    static var requests = 0
    static var rejectSeason = true
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let section = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "section" }?.value ?? "spotlight"
        let reject = Self.lock.withLock {
            Self.active += 1; Self.maximum = max(Self.maximum, Self.active); Self.requests += 1
            return Self.rejectSeason && section == "season"
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + (section == "season" ? 0.25 : 0.01)) { [self] in
            Self.lock.withLock { Self.active -= 1 }
            let body = reject ? #"{"error":"Season unavailable"}"# : section == "characters" ? #"{"items":[]}"# : #"{"items":[{"id":1,"media_type":"anime","title":"Test pick"}]}"#
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: reject ? 503 : 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}
@main struct DiscoverLoadingTests {
    @MainActor static func main() async throws {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [DiscoverStub.self]
        let api = APIClient(configuration: config, restoreSession: false)
        let feed = DiscoverCatalogFeed()
        let load = Task { await feed.load(scope: "account-1", api: api) }
        try await Task.sleep(for: .milliseconds(100))
        precondition(feed.media["spotlight"]?.first?.title == "Test pick", "Fast rails must publish before a slow rail finishes")
        precondition(feed.loading.contains("season"))
        precondition(feed.media["tracked"]?.count == 1 && feed.characters.isEmpty, "An available worker must load later rails while season is still waiting")
        await load.value
        precondition(feed.errors["season"] != nil && feed.media["upcoming"]?.count == 1, "One failed rail must not block the others")
        precondition(DiscoverStub.lock.withLock { DiscoverStub.maximum <= 2 && DiscoverStub.requests == 9 })
        await feed.load(scope: "account-1", api: api)
        precondition(DiscoverStub.lock.withLock { DiscoverStub.requests == 9 }, "Reappearance must retain loaded rails")
        DiscoverStub.lock.withLock { DiscoverStub.rejectSeason = false }
        await feed.retry("season", api: api)
        precondition(feed.errors["season"] == nil && feed.media["season"]?.count == 1)
        precondition(DiscoverStub.lock.withLock { DiscoverStub.requests == 10 }, "Retry only the failed section")
        DiscoverStub.lock.withLock { DiscoverStub.rejectSeason = true }
        let refresh = Task { await feed.load(scope: "account-1", refresh: UUID(), api: api) }
        try await Task.sleep(for: .milliseconds(2))
        precondition(feed.media["season"]?.count == 1, "A same-account refresh must retain previous titles while waiting")
        await refresh.value
        precondition(feed.media["season"]?.count == 1 && feed.errors["season"] != nil, "A failed refresh must preserve the last successful titles")
        DiscoverStub.lock.withLock { DiscoverStub.rejectSeason = false }
        let switchAccount = Task { await feed.load(scope: "account-2", api: api) }
        try await Task.sleep(for: .milliseconds(1))
        precondition(feed.media["season"] == nil, "Changing account must immediately clear previous results")
        await switchAccount.value
        let recommendations = RecommendationFeed()
        let context = RecommendationContext(accountID: 2, libraryRevision: "a", showNsfw: false)
        await recommendations.load(context: context, api: api, force: false)
        let count = DiscoverStub.lock.withLock { DiscoverStub.requests }
        await recommendations.load(context: context, api: api, force: false)
        precondition(DiscoverStub.lock.withLock { DiscoverStub.requests == count })
        await recommendations.load(context: context, api: api, force: true)
        precondition(DiscoverStub.lock.withLock { DiscoverStub.requests == count + 1 })
        // The startup view task is cancelled when account restoration changes its scope.
        // Exercise this in optimized builds too; a two-second process check missed the crash.
        for iteration in 0..<10 {
            let cancelled = Task { await feed.load(scope: "cancel-\(iteration)", api: api) }
            try await Task.sleep(for: .milliseconds(2))
            cancelled.cancel()
            await feed.load(scope: "replacement-\(iteration)", api: api)
            await cancelled.value
            precondition(feed.media["spotlight"]?.count == 1 && feed.loading.isEmpty)
        }
        print("PASS: bounded eager Discover loading, immediate fast results, independent failures, scoped retention, targeted retries, account clearing, recommendation cache/explicit refresh, and repeated startup cancellation")
    }
}
