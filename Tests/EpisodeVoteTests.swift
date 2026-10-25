import Foundation

private final class EpisodeStub: URLProtocol, @unchecked Sendable {
    static var requests: [URLRequest] = []
    static var reject = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
        let json = Self.reject ? "{\"error\":\"Sign in first\"}" : request.httpMethod == "POST" ? "{\"ok\":true}" : #"{"items":[{"id":41,"episode_number":2.5,"votes":{"up":8,"down":3,"score":5,"user_vote":-1}}],"page":1,"pagination":{"has_next_page":true}}"#
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.reject ? 401 : 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
@main struct EpisodeVoteTests {
    static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [EpisodeStub.self]
        let api = APIClient(configuration: config, restoreSession: false)
        let page = try await api.episodePage(mediaID: 1, page: 2)
        precondition(page.hasMore && page.items[0].votes?.score == 5)
        let votes = page.items[0].votes!
        precondition(votes.toggling(-1) == 0 && votes.toggling(1) == 1)
        for vote in [-1, 1, 0] { try await api.voteEpisode(mediaID: 1, episode: 2.5, vote: vote) }
        precondition(EpisodeStub.requests[0].url!.path == "/api/media/anime/1/episodes")
        precondition(URLComponents(url: EpisodeStub.requests[0].url!, resolvingAgainstBaseURL: false)!.queryItems!.contains(URLQueryItem(name: "page", value: "2")))
        for (offset, request) in EpisodeStub.requests.dropFirst().enumerated() {
            let data: Data
            if let body = request.httpBody { data = body }
            else {
                let stream = request.httpBodyStream!; stream.open(); defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 1024); var body = Data()
                while stream.hasBytesAvailable { let n = stream.read(&bytes, maxLength: bytes.count); if n <= 0 { break }; body.append(bytes, count: n) }
                data = body
            }
            let payload = try JSONSerialization.jsonObject(with: data) as! [String: Int]
            precondition(payload == ["vote": [-1, 1, 0][offset]])
            precondition(request.url!.path == "/api/media/anime/1/episodes/2.5/vote" && request.httpMethod == "POST")
        }
        try await api.voteEpisode(mediaID: 1, episode: 3, vote: 1)
        precondition(EpisodeStub.requests.last!.url!.path == "/api/media/anime/1/episodes/3/vote")
        let count = EpisodeStub.requests.count
        for value in [Double.nan, .infinity, -1, 0] {
            do { try await api.voteEpisode(mediaID: 1, episode: value, vote: 1); fatalError("Invalid number accepted") } catch {}
        }
        do { try await api.voteEpisode(mediaID: 1, episode: 1, vote: 2); fatalError("Invalid vote accepted") } catch {}
        precondition(EpisodeStub.requests.count == count)
        EpisodeStub.reject = true
        do { try await api.voteEpisode(mediaID: 1, episode: 1, vote: 1); fatalError("Unauthenticated vote accepted") } catch {}
        print("PASS: episode totals, selected vote and clear/switch semantics, pagination, fractional paths, input validation and rejected authentication; no live votes submitted")
    }
}
