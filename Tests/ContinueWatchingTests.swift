import Foundation

private final class ContinueStub: URLProtocol, @unchecked Sendable {
    static var mode = "normal"
    static var progress = 3
    static var requests: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
        let path = request.url!.path
        let body: String
        if path == "/api/me" { body = "{\"user\":{\"id\":\(Self.mode == "other-account" ? 99 : 10),\"username\":\"test\"}}" }
        else if path == "/public/api/anime/7" { body = "{\"media\":{\"id\":7,\"media_type\":\"anime\",\"title\":\"Airing title\",\"status\":\"Currently Airing\",\"episodes\":12,\"released_episodes\":\(Self.mode == "detail-blocked" ? 3 : 4)}}" }
        else if request.httpMethod == "POST" { Self.progress = 4; body = "{\"media\":{\"id\":7,\"media_type\":\"anime\",\"title\":\"Test anime\"}}" }
        else {
            let reading = Self.mode == "reading"
            let release = Self.mode.hasPrefix("detail-") ? "null" : Self.mode == "unreleased" ? "3" : "12"
            let airing = Self.mode.hasPrefix("detail-") ? "Currently Airing" : "Finished Airing"
            body = "{\"items\":[{\"media\":{\"id\":7,\"media_type\":\"\(reading ? "manga" : "anime")\",\"title\":\"Test title\",\"episodes\":12,\"chapters\":20,\"released_episodes\":\(release),\"status\":\"\(airing)\"},\"status\":\"\(reading ? "reading" : Self.mode == "planned" ? "planning" : "watching")\",\"progress\":\(Self.progress),\"notes\":\"Fresh server notes\",\"rating\":8,\"favorite\":true}]}"
        }
        let failure = Self.mode == "refresh-fails" && Self.progress == 4 && path == "/api/list"
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: failure ? 503 : 200, httpVersion: nil, headerFields: ["Content-Type":"application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct ContinueWatchingTests {
    static func entry(_ id: Int, type: String = "anime", status: String = "watching", progress: Int = 3, total: Int = 12, date: String? = nil) throws -> ListEntry {
        var row: [String: Any] = ["media": ["id":id,"media_type":type,"title":"Test title", "episodes":total,"chapters":total], "status":status,"progress":progress]
        if let date { row["updated_at"] = date }
        return try Coding.decoder.decode(ListEntry.self, from: JSONSerialization.data(withJSONObject: row))
    }
    @MainActor static func main() async throws {
        let clock = WidgetDate.parse("2026-10-26T12:00:00Z")!
        func release(_ seconds: Double) -> String { ISO8601DateFormatter().string(from: clock.addingTimeInterval(seconds)) }
        func label(_ seconds: Double) -> String { EpisodeReleaseTime.label(episode: 5, timestamp: release(seconds), now: clock, locale: Locale(identifier: "en_GB"), timeZone: TimeZone(secondsFromGMT: 0)!) }
        precondition(!label(86400).contains(" · in "), "24 hours exactly must show the date")
        precondition(label(86399) == "Ep 5 · in 23h 59m")
        precondition(label(2700) == "Ep 5 · in 45m")
        precondition(label(30) == "Ep 5 · in <1m")
        precondition(label(0).contains("Awaiting release confirmation"), "The clock reaching zero must not claim release confirmation")
        precondition(EpisodeReleaseTime.label(episode: nil, timestamp: "bad", now: clock).contains("Date not announced"))
        let oslo = EpisodeReleaseTime.label(episode: 5, timestamp: "2026-10-29T15:30:00+00:00", now: clock, locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "Europe/Oslo")!)
        precondition(oslo.contains("29") && oslo.contains("16:30"), "Use the API instant and the device time zone, including DST")
        let tokyo = EpisodeReleaseTime.label(episode: 5, timestamp: "2026-10-29T15:30:00+00:00", now: clock, locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "Asia/Tokyo")!)
        precondition(tokyo.contains("30") && tokyo.contains("00:30"), "The local release day can differ from the UTC day")
        let next = try Coding.decoder.decode(Media.self, from: Data(#"{"id":7,"media_type":"anime","title":"Scheduled","status":"Currently Airing","next_episode":5,"next_episode_at":"2026-10-29T15:30:00+00:00","released_episodes":4}"#.utf8))
        precondition(next.nextEpisode == 5 && next.showsNextEpisode)
        let nextRoundTrip = try Coding.decoder.decode(Media.self, from: Coding.encoder.encode(next))
        precondition(nextRoundTrip.nextEpisodeAt == next.nextEpisodeAt)
        let merged = try entry(7).media.resolvingEpisodeRelease(with: next)
        precondition(merged.nextEpisode == 5 && merged.nextEpisodeAt == next.nextEpisodeAt && merged.releasedEpisodes == 4)
        let old = try entry(1, date: "2026-05-01T00:00:00Z"), recent = try entry(2, status:"rewatching", date:"2026-06-01T00:00:00Z")
        let unknown = try entry(3), book = try entry(4, type:"manga",status:"reading"), dropped = try entry(5,status:"dropped"), completed = try entry(6,status:"completed")
        precondition(ContinueQueue.entries([unknown,old,book,recent,dropped,completed,recent],reading:false).map(\.id) == [recent.id,old.id,unknown.id])
        precondition(ContinueQueue.entries([old,book],reading:true).map(\.id) == [book.id])
        let beyond = try entry(9,progress:20), noTotal = try entry(10,total:0), negative = try entry(11,progress:-2)
        precondition(ContinueQueue.fraction(beyond) == 1 && ContinueQueue.fraction(noTotal) == nil && ContinueQueue.progress(negative) == 0)
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [ContinueStub.self]
        let api = APIClient(configuration:config,restoreSession:false), service = ContinueProgressClient(api:api)
        let displayed = try entry(7)
        let result = try await service.advance(displayed,accountID:10)
        precondition(result.list.items.first?.progress == 4)
        precondition(ContinueStub.requests.filter { $0.httpMethod == "POST" }.map { $0.url!.path } == ["/api/media/anime/7/episodes/4/watched"])
        let posted = ContinueStub.requests.count
        _ = try await service.advance(displayed,accountID:10)
        precondition(ContinueStub.requests.count == posted + 2 && ContinueStub.requests.suffix(2).allSatisfy { $0.httpMethod == "GET" }, "Stale cards must refresh without logging another episode")
        ContinueStub.mode = "unreleased"; ContinueStub.progress = 3
        let beforeRelease = ContinueStub.requests.filter { $0.httpMethod == "POST" }.count
        let waiting = try await service.advance(displayed, accountID: 10)
        precondition(waiting.list.items.first?.canAdvance == false)
        precondition(ContinueStub.requests.filter { $0.httpMethod == "POST" }.count == beforeRelease, "A stale card must not post an unreleased episode")
        for (status, released, progress, allowed) in [("Currently Airing", 4, 3, true), ("Currently Airing", 4, 4, false), ("Not yet aired", 0, 0, false), ("Finished Airing", 12, 11, true)] {
            let data = try JSONSerialization.data(withJSONObject: ["media": ["id":7,"media_type":"anime","title":"Release test","status":status,"episodes":12,"released_episodes":released], "status":"watching","progress":progress])
            let entry = try Coding.decoder.decode(ListEntry.self, from: data)
            precondition(entry.canAdvance == allowed)
        }
        let unconfirmed = try Coding.decoder.decode(ListEntry.self, from: Data(#"{"media":{"id":7,"media_type":"anime","title":"Unknown release","status":"Currently Airing","episodes":12},"status":"watching","progress":0}"#.utf8))
        let unknownRelease = try entry(88)
        precondition(unknownRelease.media.needsEpisodeReleaseCheck)
        precondition(unconfirmed.media.needsEpisodeReleaseCheck && unconfirmed.media.availableEpisodeCount == 0)
        ContinueStub.mode = "detail-blocked"; ContinueStub.progress = 3
        let beforeDetail = ContinueStub.requests.filter { $0.httpMethod == "POST" }.count
        let checked = try await service.advance(displayed, accountID: 10)
        precondition(checked.list.items.first?.media.releasedEpisodes == 3 && checked.list.items.first?.canAdvance == false)
        precondition(ContinueStub.requests.filter { $0.httpMethod == "POST" }.count == beforeDetail, "Missing list metadata must be checked against the title API before posting")
        var directCheck = unconfirmed; directCheck.progress = 3
        do { try await api.advance(directCheck); fatalError("Unconfirmed episode reached the watched endpoint") } catch {}
        precondition(ContinueStub.requests.filter { $0.httpMethod == "POST" }.count == beforeDetail, "Direct Watch/widget transport must also check release metadata")
        ContinueStub.mode = "detail-available"; ContinueStub.progress = 3
        let available = try await service.advance(displayed, accountID: 10)
        precondition(available.list.items.first?.progress == 4, "Release checking must still allow episodes that are out")
        ContinueStub.mode = "planned"; ContinueStub.progress = 3
        let beforePlanned = ContinueStub.requests.count
        _ = try await service.advance(displayed,accountID:10)
        precondition(ContinueStub.requests.count == beforePlanned + 2)
        ContinueStub.mode = "other-account"
        do { _ = try await service.advance(displayed,accountID:10); fatalError("Cross-account write accepted") } catch {}
        ContinueStub.mode = "normal"
        var checks = 0
        let beforeSwitch = ContinueStub.requests.filter { $0.httpMethod == "POST" }.count
        do { _ = try await service.advance(displayed,accountID:10, accountStillCurrent: { checks += 1; return checks == 1 }); fatalError("Write after logout accepted") } catch {}
        precondition(ContinueStub.requests.filter { $0.httpMethod == "POST" }.count == beforeSwitch)
        ContinueStub.mode = "reading"; ContinueStub.progress = 3
        let reading = try entry(7, type:"manga", status:"reading", total:20)
        let readingResult = try await service.advance(reading, accountID:10)
        precondition(readingResult.list.items.first?.progress == 4)
        let chapterWrite = ContinueStub.requests.last { $0.httpMethod == "POST" }!
        precondition(chapterWrite.url!.path == "/api/list")
        let payload: Data
        if let data = chapterWrite.httpBody { payload = data }
        else {
            let stream = chapterWrite.httpBodyStream!; stream.open(); defer { stream.close() }
            var data = Data(); var bytes = [UInt8](repeating:0,count:4096)
            while stream.hasBytesAvailable { let n = stream.read(&bytes,maxLength:bytes.count); if n <= 0 { break }; data.append(bytes,count:n) }
            payload = data
        }
        let fields = try JSONSerialization.jsonObject(with:payload) as! [String:Any]
        precondition(fields["progress"] as? Int == 4 && fields["notes"] as? String == "Fresh server notes" && fields["favorite"] as? Bool == true)
        ContinueStub.mode = "refresh-fails"; ContinueStub.progress = 3
        do { _ = try await service.advance(displayed,accountID:10); fatalError("Unconfirmed refresh treated as success") } catch { precondition(error.localizedDescription.contains("Update sent")) }
        print("PASS: active anime/reading queues, recent sorting, deduplication, unknown totals, episode endpoint, stale taps, planned entries, account changes, and uncertain refresh; no live writes")
    }
}
