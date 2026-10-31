import Foundation

private final class TransportStub: URLProtocol, @unchecked Sendable {
    static var code: URLError.Code?
    static var status = 200
    static var body = "{}"
    static var requests = 0
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests += 1
        precondition(request.url?.host == "asunatracks.space" && request.url?.scheme == "https")
        if let code = Self.code {
            client?.urlProtocol(self, didFailWithError: NSError(domain: NSURLErrorDomain, code: code.rawValue,
                userInfo: [NSLocalizedDescriptionKey: "Connection failed to 192.0.2.1:8123", NSURLErrorFailingURLStringErrorKey: "http://192.0.2.1:8123"]))
            return
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
@main struct APITransportTests {
    static func main() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TransportStub.self]
        let api = APIClient(configuration: configuration, restoreSession: false)
        for code in [URLError.Code.timedOut, .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet] {
            TransportStub.code = code
            do { let _: APIMessage = try await api.request("api/discover/section", query: ["section":"tracked"]); fatalError("Failure accepted") }
            catch { precondition(!error.localizedDescription.contains("192.0.2.1") && !error.localizedDescription.contains("8123")) }
        }
        TransportStub.code = .cancelled
        do { let _: APIMessage = try await api.request("api/discover/spotlight"); fatalError("Cancellation accepted") }
        catch is CancellationError {} catch { fatalError("Cancellation must not become a visible network error") }
        TransportStub.code = nil
        TransportStub.status = 503
        TransportStub.body = #"{"error":"HTTPConnectionPool(host='192.0.2.1', port=8123): upstream timeout"}"#
        do { let _: APIMessage = try await api.request("api/discover/section"); fatalError("503 accepted") }
        catch { precondition(error.localizedDescription.contains("asunatracks.space") && !error.localizedDescription.contains("192.0.2.1")) }
        TransportStub.status = 400; TransportStub.body = #"{"error":"Title is required"}"#
        do { let _: APIMessage = try await api.request("api/collections", method:"POST", body:Data("{}".utf8)); fatalError("400 accepted") }
        catch { precondition(error.localizedDescription == "Title is required") }
        TransportStub.status = 401
        do { let _: APIMessage = try await api.request("api/list"); fatalError("401 accepted") }
        catch ServiceError.authenticationRequired {} catch { fatalError("Authentication classification lost") }
        precondition(TransportStub.requests == 8, "Neither reads nor uncertain writes should be replayed automatically")
        print("PASS: domain-only network errors, upstream traceback isolation, cancellation, validation, authentication and no implicit write retries")
    }
}
