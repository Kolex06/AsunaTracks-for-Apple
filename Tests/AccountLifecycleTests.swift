import Foundation

private final class LogoutStub: URLProtocol, @unchecked Sendable {
    static var fail = true
    static var expired = true
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        if request.url!.path != "/api/auth/logout" {
            precondition(["/api/account/settings", "/api/list"].contains(request.url!.path))
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.expired ? 401 : 503, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(#"{"error":"Unavailable"}"#.utf8)); client?.urlProtocolDidFinishLoading(self)
            return
        }
        precondition(request.httpMethod == "POST")
        if Self.fail { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"user":null}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
private final class SessionCounter: @unchecked Sendable {
    let lock = NSLock()
    private var value = 0
    func clear() { lock.withLock { value += 1 } }
    var count: Int { lock.withLock { value } }
}
@main struct AccountLifecycleTests {
    @MainActor static func main() async throws {
        let counter = SessionCounter()
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [LogoutStub.self]
        let api = APIClient(configuration: config, restoreSession: false, clearSession: { counter.clear() })
        let store = AppStore(api: api)
        let media = try Coding.decoder.decode(Media.self, from: Data(#"{"id":1,"media_type":"anime","title":"Example"}"#.utf8))
        store.user = User(id: 1, username: "local-test", displayName: nil)
        store.entries = [ListEntry(media: media, status: "watching", progress: 1)]
        do { try await store.signOut(); fatalError("Offline sign-out must report that remote revocation was unconfirmed") }
        catch { precondition(error.localizedDescription.contains("Signed out on this device")) }
        precondition(store.user == nil && store.entries.isEmpty)
        precondition(counter.count == 1 && ProgressPublisher.clearCount == 1)
        LogoutStub.fail = false
        store.user = User(id: 1, username: "local-test", displayName: nil)
        try await store.signOut()
        precondition(store.user == nil && counter.count == 2 && ProgressPublisher.clearCount == 2)
        store.user = User(id: 1, username: "local-test", displayName: nil)
        await store.refreshAccountTheme()
        precondition(store.user == nil && counter.count == 3)
        store.user = User(id: 1, username: "local-test", displayName: nil)
        do { try await store.refreshList(); fatalError("Expired list session accepted") } catch ServiceError.authenticationRequired {}
        precondition(store.user == nil && counter.count == 4)
        LogoutStub.expired = false
        store.user = User(id: 1, username: "local-test", displayName: nil)
        store.entries = [ListEntry(media: media, status: "watching", progress: 1)]
        await store.refreshAccountTheme()
        precondition(store.user?.id == 1 && counter.count == 4, "An offline theme request must retain the current account")
        do { try await store.refreshList(); fatalError("Offline request accepted") } catch {}
        precondition(store.user?.id == 1 && store.entries.count == 1 && counter.count == 4)
        print("PASS: offline/online sign-out clears local account, widget state and session; remote failures remain explicit; real account and keychain untouched")
    }
}
