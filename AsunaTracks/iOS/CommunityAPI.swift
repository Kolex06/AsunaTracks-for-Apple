import Foundation

extension APIClient {
    func setSocialLike(target: String, id: Int, liked: Bool) async throws -> SocialLikeResponse {
        guard ["activity", "activity_comment"].contains(target) else { throw ServiceError.message("Unsupported like target.") }
        return try await request("api/social/like/\(target)/\(id)", method: "POST",
                                 body: JSONSerialization.data(withJSONObject: ["liked": liked]))
    }
    func publishCommunity(body: String, attachment: String, postID: Int?, parentID: Int?) async throws {
        var payload: [String: Any] = ["body": body, "attachment_url": attachment]
        if let parentID { payload["parent_id"] = parentID }
        let path = postID.map { "api/activity/\($0)/comments" } ?? "api/activity"
        let _: MutationAcknowledgement = try await request(path, method: "POST", body: JSONSerialization.data(withJSONObject: payload))
    }
}

extension APIClient {
    func setCollectionReaction(id: Int, kind: String, enabled: Bool) async throws {
        guard id > 0, ["like", "follow"].contains(kind) else { throw ServiceError.message("Invalid collection action.") }
        let _: MutationAcknowledgement = try await request("api/collections/\(id)/\(kind)", method: "POST", body: JSONSerialization.data(withJSONObject: ["enabled": enabled]))
    }
    func saveCollection(id: Int?, draft: CollectionDraft) async throws -> TrackCollection {
        guard !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, draft.title.count <= 100 else { throw ServiceError.message("Enter a collection title of up to 100 characters.") }
        let result: CollectionResponse = try await request(id.map { "api/collections/\($0)" } ?? "api/collections", method: "POST", body: Coding.encoder.encode(draft))
        return result.collection
    }
    func cloneCollection(id: Int) async throws -> TrackCollection {
        let result: CollectionResponse = try await request("api/collections/\(id)/clone", method: "POST", body: Data("{}".utf8))
        return result.collection
    }
}

extension APIClient {
    func addCollectionTitle(id: Int, mediaID: Int) async throws {
        guard id > 0, mediaID > 0 else { throw ServiceError.message("Invalid collection title.") }
        let _: MutationAcknowledgement = try await request("api/collections/\(id)/items", method: "POST", body: JSONSerialization.data(withJSONObject: ["media_id": mediaID]))
    }
}


enum CollectionOperation: Sendable {
    case suggest(mediaID: Int, note: String)
    case review(id: Int, status: String, note: String)
    case removeSuggestion(Int)
    case collaborator(username: String, enabled: Bool)
    case reorder([Int])
    case note(id: Int, title: String, body: String, privateNote: String)
    case removeTitle(Int)
    case editComment(id: Int, body: String)
    case deleteComment(Int)
    case delete
}

extension APIClient {
    func updateCollection(id: Int, operation: CollectionOperation) async throws {
        guard id > 0 else { throw ServiceError.message("Invalid collection.") }
        var path = "api/collections/\(id)"
        var method = "POST"
        var payload: [String: Any] = [:]
        switch operation {
        case .suggest(let mediaID, let note):
            guard mediaID > 0 else { throw ServiceError.message("Choose a title.") }
            path += "/suggestions"; payload = ["media_id": mediaID, "note": note]
        case .review(let suggestionID, let status, let note):
            guard ["pending", "approved", "rejected"].contains(status), suggestionID > 0 else { throw ServiceError.message("Invalid suggestion review.") }
            path += "/suggestions/\(suggestionID)"; payload = ["status": status, "review_note": note]
        case .removeSuggestion(let suggestionID): path += "/suggestions/\(suggestionID)"; method = "DELETE"
        case .collaborator(let username, let enabled):
            guard !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ServiceError.message("Enter a username.") }
            path += "/collaborators"; payload = ["username": username, "enabled": enabled]
        case .reorder(let ids):
            guard Set(ids).count == ids.count, ids.allSatisfy({ $0 > 0 }) else { throw ServiceError.message("Invalid collection order.") }
            path += "/reorder"; payload = ["item_ids": ids]
        case .note(let itemID, let title, let body, let privateNote):
            path += "/items/\(itemID)"; payload = ["note_title": title, "note": body, "private_note": privateNote]
        case .removeTitle(let itemID): path += "/items/\(itemID)"; method = "DELETE"
        case .editComment(let commentID, let body): path = "api/collections/comments/\(commentID)"; payload = ["body": body]
        case .deleteComment(let commentID): path = "api/collections/comments/\(commentID)"; method = "DELETE"
        case .delete: method = "DELETE"
        }
        let _: MutationAcknowledgement = try await request(path, method: method, body: method == "DELETE" ? nil : JSONSerialization.data(withJSONObject: payload))
    }
}
