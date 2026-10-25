import Foundation

private final class NativeStub: URLProtocol, @unchecked Sendable {
    static var requests: [URLRequest] = []
    static var reject = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
        let payload = Self.reject ? "{\"error\":\"Denied\"}" : "{\"ok\":true,\"liked\":true,\"saved\":true,\"like_count\":5}"
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.reject ? 403 : 200, httpVersion: nil, headerFields: ["Content-Type":"application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(payload.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
@main struct NativeServicesTests {
    static func main() async throws {
        func decode<T: Decodable>(_ file: String, _ type: T.Type) throws -> T { try Coding.decoder.decode(type, from: Data(contentsOf: URL(fileURLWithPath: "Tests/Fixtures/"+file))) }
        let store = try decode("native-api-store.json", PointsStorePage.self)
        precondition(!store.items.isEmpty && store.items.first?.price == 260)
        let wrapped = try decode("native-api-wrapped.json", WrappedPage.self)
        precondition(wrapped.monthlyActivity?.count == 12 && wrapped.summary?.episodesWatched != nil && wrapped.topAnime?.first?.id == 32)
        let playback = try decode("native-api-playback.json", SavedPlaybackPage.self)
        precondition(playback.items.count == 2 && playback.items.first?.mediaId == 8953)
        precondition(playback.items.allSatisfy { $0.fraction >= 0 && $0.fraction <= 1 })
        precondition(SavedPlayback.clock(97.64) == "1:37" && SavedPlayback.clock(.infinity) == "0:00")
        let seconds = try SavedPlayback.seconds("12:30"); precondition(seconds == 750)
        for invalid in ["12:60", "-1:00", "abc", "1:2:3"] { do { _ = try SavedPlayback.seconds(invalid); fatalError("Invalid clock accepted") } catch {} }
        let map = try decode("native-api-map.json", NativeMapPage.self)
        precondition(map.items.first?.canViewProfile == false && map.items.first?.username == nil, "Anonymous map responses must not need or invent a profile")
        let amvs = try decode("native-api-amvs.json", NativeAMVPage.self)
        precondition(amvs.items.first?.safeURL?.host == "asunatracks.space")
        let conversation = try Coding.decoder.decode(DirectMessagePage.self, from: Data(#"{"user":{"id":7,"username":"sample"},"items":[{"id":8,"body":"Reply","is_mine":true,"deleted_at":null}]}"#.utf8))
        precondition(conversation.items.first?.isMine == true)
        let notices = try Coding.decoder.decode(NotificationsPage.self, from: Data(#"{"unread_count":1,"items":[{"id":3,"title":"Update","read_at":null,"url":"/collections/2"}]}"#.utf8))
        precondition(notices.unreadCount == 1)
        let edits = try Coding.decoder.decode(CatalogEditsPage.self, from: Data(#"{"suggestions":[{"id":2,"status":"pending","fields":{"title":"New","episodes":12,"tags":["Action"],"flag":true,"nested":{"one":null}},"target":{"label":"Sample","original":{"title":"Old"},"current":{"title":"Current"}}}]}"#.utf8))
        precondition(edits.suggestions.first?.fields?["tags"]?.display == "Action")
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [NativeStub.self]
        let api = APIClient(configuration: config, restoreSession: false)
        try await api.sendDirectMessage(recipient: "sample", body: "Message")
        try await api.sendDirectMessage(recipient: "sample", body: "Edited", editing: 8)
        try await api.deleteDirectMessage(id: 8)
        try await api.markNotificationsRead(id: 3)
        try await api.markNotificationsRead()
        try await api.savePlayback(mediaID: 32, episode: 1.5, position: 750, duration: 1400, state: "paused")
        try await api.playbackAction("watched", items: playback.items)
        try await api.storeAction("buy", item: store.items[0])
        try await api.storeAction("equip", item: store.items[0])
        try await api.storeAction("unequip", item: store.items[0])
        _ = try await api.amvAction(id: 9, liked: true)
        _ = try await api.amvAction(id: 9, saved: false)
        try await api.commentOnAMV(id: 9, body: "Reply", parentID: 4)
        let ops: [CollectionOperation] = [.suggest(mediaID: 32, note: "Reason"), .review(id: 4, status: "approved", note: "Fits"), .removeSuggestion(4), .collaborator(username: "sample", enabled: true), .collaborator(username: "sample", enabled: false), .reorder([3,1,2]), .note(id: 3, title: "Heading", body: "Public", privateNote: "Editors only"), .removeTitle(3), .editComment(id: 5, body: "Edited"), .deleteComment(5)]
        for op in ops { try await api.updateCollection(id: 2, operation: op) }
        func body(_ request: URLRequest) throws -> [String: Any] {
            var data = request.httpBody ?? Data()
            if let stream = request.httpBodyStream { stream.open(); defer { stream.close() }; var bytes = [UInt8](repeating: 0, count: 8192); while stream.hasBytesAvailable { let n = stream.read(&bytes, maxLength: bytes.count); if n <= 0 { break }; data.append(bytes, count: n) } }
            return data.isEmpty ? [:] : try JSONSerialization.jsonObject(with: data) as! [String:Any]
        }
        let requests = NativeStub.requests
        precondition(requests[0].url?.path == "/api/messages" && requests[1].url?.path == "/api/messages/message/8" && requests[2].httpMethod == "DELETE")
        let sent = try body(requests[0]); precondition(sent["body"] as? String == "Message" && sent["recipient"] as? String == "sample")
        let position = try body(requests[5]); precondition(position["position_seconds"] as? Int == 750 && position["episode"] as? Double == 1.5)
        let bulk = try body(requests[6]); precondition(bulk["action"] as? String == "watched")
        let reorderRequest = requests.first { $0.url?.path.hasSuffix("/reorder") == true }!; let reorder = try body(reorderRequest)
        precondition(reorder["item_ids"] as? [Int] == [3,1,2])
        let noteRequest = requests.first { $0.url?.path == "/api/collections/2/items/3" && $0.httpMethod == "POST" }!; let note = try body(noteRequest)
        precondition(note["private_note"] as? String == "Editors only")
        let media = try Coding.decoder.decode(Media.self, from: Data(#"{"id":32,"media_type":"anime","title":"Original"}"#.utf8))
        _ = try await api.suggestCatalogEdit(target: .media(media), fields: ["title":"Corrected"], note: "Source")
        let correction = try body(NativeStub.requests.last!)
        precondition(correction["target_type"] as? String == "media" && correction["media_id"] as? Int == 32)
        let count = NativeStub.requests.count
        do { try await api.sendDirectMessage(recipient: "sample", body: String(repeating: "x", count: 601)); fatalError("Oversized message accepted") } catch {}
        do { try await api.savePlayback(mediaID: 1, episode: 1, position: 90, duration: 20, state: "paused"); fatalError("Invalid duration accepted") } catch {}
        do { try await api.updateCollection(id: 2, operation: .reorder([1,1])); fatalError("Duplicate IDs accepted") } catch {}
        do { try await api.updateCollection(id: 2, operation: .review(id: 1, status: "invalid", note: "")); fatalError("Invalid status accepted") } catch {}
        precondition(NativeStub.requests.count == count)
        NativeStub.reject = true
        do { try await api.markNotificationsRead(); fatalError("Rejected write accepted") } catch {}
        print("Native API contracts and 23 mutation requests validated with local stubs; no real messages, points, playback or collections changed")
    }
}
