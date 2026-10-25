import Foundation

private final class SocialStub: URLProtocol, @unchecked Sendable {
    static var received: [URLRequest] = []
    static var reject = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.received.append(request)
        let collectionResponse = request.url!.path == "/api/collections" || request.url!.path.hasSuffix("/clone") || request.url!.path == "/api/collections/8"
        let data = Data((Self.reject ? "{\"error\":\"Not allowed\"}" : collectionResponse ? "{\"collection\":{\"id\":8,\"title\":\"My collection\"}}" : request.url!.path.contains("/like/") ? "{\"user_liked\":true,\"like_count\":7}" : "{\"ok\":true}").utf8)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.reject ? 403 : 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
@main struct CommunityAPITests {
    static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SocialStub.self]
        let api = APIClient(configuration: config, restoreSession: false)
        let result = try await api.setSocialLike(target: "activity", id: 19, liked: true)
        precondition(result.userLiked && result.likeCount == 7)
        _ = try await api.setSocialLike(target: "activity_comment", id: 6, liked: false)
        try await api.publishCommunity(body: "Reply text", attachment: "https://example.com/animated.gif", postID: 19, parentID: 6)
        try await api.publishCommunity(body: "Post text", attachment: "", postID: nil, parentID: nil)
        let requests = SocialStub.received
        precondition(requests.map { $0.url!.path } == ["/api/social/like/activity/19", "/api/social/like/activity_comment/6", "/api/activity/19/comments", "/api/activity"])
        precondition(requests.allSatisfy { $0.httpMethod == "POST" })
        func body(_ r: URLRequest) throws -> [String: Any] {
            let data: Data
            if let value = r.httpBody { data = value }
            else {
                let stream = r.httpBodyStream!; stream.open(); defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 4096); var value = Data()
                while stream.hasBytesAvailable { let n = stream.read(&bytes, maxLength: bytes.count); if n <= 0 { break }; value.append(bytes, count: n) }
                data = value
            }
            return try JSONSerialization.jsonObject(with: data) as! [String: Any]
        }
        let likeBody = try body(requests[0]), unlikeBody = try body(requests[1])
        precondition(likeBody["liked"] as? Bool == true)
        precondition(unlikeBody["liked"] as? Bool == false)
        let reply = try body(requests[2])
        precondition(reply["parent_id"] as? Int == 6 && reply["attachment_url"] as? String == "https://example.com/animated.gif")
        let postBody = try body(requests[3])
        precondition(postBody["parent_id"] == nil)
        do { _ = try await api.setSocialLike(target: "unsupported", id: 1, liked: true); fatalError("Unsupported target accepted") } catch {}
        precondition(SocialStub.received.count == 4)
        try await api.setCollectionReaction(id: 8, kind: "like", enabled: true)
        try await api.setCollectionReaction(id: 8, kind: "like", enabled: false)
        try await api.setCollectionReaction(id: 8, kind: "follow", enabled: true)
        var draft = CollectionDraft(); draft.title = "My collection"; draft.collectionType = "watch_order"; draft.visibility = "private"; draft.tags = ["Adventure"]; draft.ranked = true
        let created = try await api.saveCollection(id: nil, draft: draft)
        let edited = try await api.saveCollection(id: 8, draft: draft)
        let cloned = try await api.cloneCollection(id: 8)
        precondition(created.id == 8 && edited.id == 8 && cloned.id == 8)
        let collectionRequests = Array(SocialStub.received.dropFirst(4))
        precondition(collectionRequests.map { $0.url!.path } == ["/api/collections/8/like", "/api/collections/8/like", "/api/collections/8/follow", "/api/collections", "/api/collections/8", "/api/collections/8/clone"])
        let liked = try body(collectionRequests[0]), unliked = try body(collectionRequests[1])
        precondition(liked["enabled"] as? Bool == true && unliked["enabled"] as? Bool == false)
        let savedDraft = try body(collectionRequests[3])
        precondition(savedDraft["collection_type"] as? String == "watch_order" && savedDraft["visibility"] as? String == "private" && savedDraft["ranked"] as? Bool == true)
        try await api.addCollectionTitle(id: 8, mediaID: 32)
        let addTitle = try body(SocialStub.received.last!)
        precondition(SocialStub.received.last?.url?.path == "/api/collections/8/items" && addTitle["media_id"] as? Int == 32)
        let count = SocialStub.received.count
        do { try await api.setCollectionReaction(id: 8, kind: "invalid", enabled: true); fatalError("Invalid reaction accepted") } catch {}
        do { _ = try await api.saveCollection(id: nil, draft: CollectionDraft()); fatalError("Empty title accepted") } catch {}
        precondition(SocialStub.received.count == count)
        SocialStub.reject = true
        do { _ = try await api.setSocialLike(target: "activity", id: 19, liked: false); fatalError("Rejected write succeeded") } catch {}
        print("PASS: explicit like/unlike, server counts, comment replies, GIF attachments, post creation, and rejected writes using a local URLProtocol stub; no live mutations")
    }
}
