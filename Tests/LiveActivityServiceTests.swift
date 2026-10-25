import Foundation

private final class LiveActivityStub: URLProtocol, @unchecked Sendable {
    static var requests: [URLRequest] = []
    static var status = 200
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
        let body = Self.status != 200 ? #"{"error":"Unavailable"}"# : request.url!.path == "/public/api/me" ? #"{"user":{"id":7,"username":"test"}}"# : request.httpMethod == "GET" ? #"{"available":true,"registered":false,"enabled":false,"delivery_error":null,"deliveries":[]}"# : #"{"ok":true}"#
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
@main struct LiveActivityServiceTests {
    static func main() async throws {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [LiveActivityStub.self]
        let service = LiveActivityService(configuration: config)
        let credential = LiveActivityCredential(accountID: 7, username: "test", token: "dummy-test-session", expiresAt: .now.addingTimeInterval(600))
        _ = try await service.user(credential: credential)
        let installation = UUID().uuidString, delivery = UUID().uuidString
        let start = Data(repeating: 0xab, count: 32), update = Data(repeating: 0xcd, count: 32)
        try await service.register(installation: installation, environment: "sandbox", token: start, credential: credential)
        try await service.registerActivity(installation: installation, delivery: delivery, activityID: "apple-activity", token: update, credential: credential)
        let status = try await service.registration(installation: installation, credential: credential)
        precondition(status.available && !status.registered && !status.enabled)
        try await service.dismissed(installation: installation, delivery: delivery, credential: credential)
        try await service.disable(installation: installation, credential: credential)
        let requests = LiveActivityStub.requests
        precondition(requests.map { $0.httpMethod! } == ["GET", "PUT", "POST", "GET", "DELETE", "DELETE"])
        precondition(requests[1].url!.path == "/api/apple/live-activities/devices/\(installation)")
        precondition(requests[2].url!.path == requests[1].url!.path + "/activities")
        precondition(requests[4].url!.path.hasSuffix("/activities/\(delivery)"))
        precondition(requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer dummy-test-session" && $0.value(forHTTPHeaderField: "Cookie") == nil })
        func body(_ request: URLRequest) throws -> [String: Any] {
            let data: Data
            if let value = request.httpBody { data = value }
            else {
                let stream = request.httpBodyStream!; stream.open(); defer { stream.close() }
                var dataValue = Data(), buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; dataValue.append(buffer, count: n) }
                data = dataValue
            }
            return try JSONSerialization.jsonObject(with: data) as! [String: Any]
        }
        let startBody = try body(requests[1]), updateBody = try body(requests[2])
        precondition(startBody["enabled"] as? Bool == true && startBody["environment"] as? String == "sandbox")
        precondition(startBody["push_to_start_token"] as? String == String(repeating: "ab", count: 32))
        precondition(updateBody["delivery_id"] as? String == delivery && updateBody["activity_id"] as? String == "apple-activity")
        precondition(updateBody["push_token"] as? String == String(repeating: "cd", count: 32))
        let count = requests.count
        do { try await service.register(installation: "invalid", environment: "sandbox", token: start, credential: credential); fatalError("Invalid installation") } catch {}
        do { try await service.register(installation: installation, environment: "invalid", token: start, credential: credential); fatalError("Invalid environment") } catch {}
        do { try await service.register(installation: installation, environment: "sandbox", token: Data(), credential: credential); fatalError("Invalid token") } catch {}
        let expired = LiveActivityCredential(accountID: 7, username: "test", token: "expired", expiresAt: .distantPast)
        do { _ = try await service.registration(installation: installation, credential: expired); fatalError("Expired session") } catch {}
        precondition(LiveActivityStub.requests.count == count)
        LiveActivityStub.status = 503
        do { try await service.register(installation: installation, environment: "sandbox", token: start, credential: credential); fatalError("Unavailable backend") }
        catch { precondition(error.localizedDescription.contains("not available")) }
        LiveActivityStub.status = 401
        do { _ = try await service.registration(installation: installation, credential: credential); fatalError("Unauthorized session") }
        catch { guard case ServiceError.authenticationRequired = error else { fatalError("Wrong authentication failure") } }
        let suite = "Asuna-LiveActivityTests-\(UUID())"
        let isolated = UserDefaults(suiteName: suite)!
        defer { isolated.removePersistentDomain(forName: suite) }
        let id = LiveActivityPreferences.installation(accountID: 7, environment: "sandbox", defaults: isolated)
        precondition(id == LiveActivityPreferences.installation(accountID: 7, environment: "sandbox", defaults: isolated))
        precondition(id != LiveActivityPreferences.installation(accountID: 8, environment: "sandbox", defaults: isolated))
        precondition(id != LiveActivityPreferences.installation(accountID: 7, environment: "production", defaults: isolated))
        precondition(!LiveActivityPreferences.enabled(7, defaults: isolated))
        LiveActivityPreferences.setEnabled(true, accountID: 7, defaults: isolated)
        precondition(LiveActivityPreferences.enabled(7, defaults: isolated) && !LiveActivityPreferences.enabled(8, defaults: isolated))
        print("PASS: bearer-only ActivityKit registration, exact token/payload routes, account/environment identity, explicit consent, unavailable/expired/unauthorized handling; no live token writes")
    }
}
