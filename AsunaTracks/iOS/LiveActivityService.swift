import Foundation
import Security

struct LiveActivityCredential: Codable {
    let accountID: Int
    let username: String
    let token: String
    let expiresAt: Date
    var valid: Bool { expiresAt > .now && !token.isEmpty }
}
struct LiveActivityRegistration: Decodable {
    let available: Bool
    let registered: Bool
    let enabled: Bool
    let deliveryError: String?
}

private final class LiveActivityRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

/// Separate bearer-only transport: website cookies cannot authenticate these routes.
actor LiveActivityService {
    private let session: URLSession
    init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 10
        session = URLSession(configuration: configuration, delegate: LiveActivityRedirectPolicy(), delegateQueue: nil)
    }
    func user(credential: LiveActivityCredential) async throws -> User {
        let response: UserResponse = try await request("public/api/me", credential: credential)
        guard let user = response.user, user.id == credential.accountID else { throw ServiceError.authenticationRequired }
        return user
    }
    func register(installation: String, environment: String, token: Data, credential: LiveActivityCredential) async throws {
        guard ["sandbox", "production"].contains(environment) else { throw ServiceError.message("Invalid push environment.") }
        try validate(token)
        try await mutate(path(installation), method: "PUT", body: ["enabled": true, "environment": environment,
            "push_to_start_token": token.map { String(format: "%02x", $0) }.joined()], credential: credential)
    }
    func registerActivity(installation: String, delivery: String, activityID: String, token: Data, credential: LiveActivityCredential) async throws {
        guard UUID(uuidString: delivery) != nil, !activityID.isEmpty else { throw ServiceError.message("Invalid Live Activity identity.") }
        try validate(token)
        try await mutate(path(installation) + "/activities", method: "POST", body: ["delivery_id": delivery,
            "activity_id": activityID, "push_token": token.map { String(format: "%02x", $0) }.joined()], credential: credential)
    }
    func registration(installation: String, credential: LiveActivityCredential) async throws -> LiveActivityRegistration {
        try await request(path(installation), credential: credential)
    }
    func disable(installation: String, credential: LiveActivityCredential) async throws {
        try await mutate(path(installation), method: "DELETE", credential: credential)
    }
    func dismissed(installation: String, delivery: String, credential: LiveActivityCredential) async throws {
        guard UUID(uuidString: delivery) != nil else { throw ServiceError.message("Invalid Live Activity identity.") }
        try await mutate(path(installation) + "/activities/" + delivery, method: "DELETE", credential: credential)
    }
    private func path(_ installation: String) throws -> String {
        guard UUID(uuidString: installation) != nil else { throw ServiceError.message("Invalid installation identity.") }
        return "api/apple/live-activities/devices/" + installation
    }
    private func validate(_ token: Data) throws {
        guard (16...512).contains(token.count) else { throw ServiceError.message("Invalid Live Activity token.") }
    }
    private func mutate(_ path: String, method: String, body: [String: Any]? = nil, credential: LiveActivityCredential) async throws {
        struct Acknowledgement: Decodable { let ok: Bool }
        let response: Acknowledgement = try await request(path, method: method, body: body, credential: credential)
        guard response.ok else { throw ServiceError.message("The server did not accept the Live Activity update.") }
    }
    private func request<T: Decodable>(_ path: String, method: String = "GET", body: [String: Any]? = nil, credential: LiveActivityCredential) async throws -> T {
        guard credential.valid else { throw ServiceError.authenticationRequired }
        var request = URLRequest(url: APIClient.origin.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("Bearer " + credential.token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(status) else {
            if status == 401 { throw ServiceError.authenticationRequired }
            // Do not log or echo payloads containing session or APNs tokens.
            throw ServiceError.message(status == 404 || status == 503 ? "Background Watching Now is not available on the server yet." : "Background Watching Now could not update (\(status)).")
        }
        return try Coding.decoder.decode(T.self, from: data)
    }
}

enum LiveActivityPreferences {
    static func enabled(_ accountID: Int, defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: "liveActivity.autoEnabled.\(accountID)") }
    static func setEnabled(_ enabled: Bool, accountID: Int, defaults: UserDefaults = .standard) { defaults.set(enabled, forKey: "liveActivity.autoEnabled.\(accountID)") }
    static func installation(accountID: Int, environment: String, defaults: UserDefaults = .standard) -> String {
        let key = "liveActivity.installation.\(accountID).\(environment)"
        if let value = defaults.string(forKey: key), UUID(uuidString: value) != nil { return value }
        let value = UUID().uuidString.lowercased(); defaults.set(value, forKey: key); return value
    }
}

enum LiveActivityCredentialVault {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "space.asunatracks.live-activity-session", kSecAttrAccount as String: "current"]
    static func read() -> LiveActivityCredential? {
        var lookup = query; lookup[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(LiveActivityCredential.self, from: data)
    }
    static func save(_ credential: LiveActivityCredential) throws {
        let data = try JSONEncoder().encode(credential)
        let update = [kSecValueData as String: data] as CFDictionary
        let status = SecItemUpdate(query as CFDictionary, update)
        if status == errSecItemNotFound {
            var item = query; item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw ServiceError.message("Could not securely save the background session.") }
        } else if status != errSecSuccess { throw ServiceError.message("Could not securely save the background session.") }
    }
    static func clear() { SecItemDelete(query as CFDictionary) }
}
