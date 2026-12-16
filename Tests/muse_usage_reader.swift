// Offline end-to-end Muse discovery/cache/auth tests. No real cookies or network requests.
import Foundation
import CodexTrafficLightCore

final class MuseFixture: URLProtocol {
    static let lock = NSLock()
    nonisolated(unsafe) static var calls: [URLRequest] = []
    nonisolated(unsafe) static var revision = 0
    nonisolated(unsafe) static var immutable = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        Self.calls.append(request)
        let revision = Self.revision
        let chunkRoot = Self.immutable ? "static/immutable/chunks/" : "static/chunks/"
        Self.lock.unlock()
        let old = String(repeating: "a", count: 42), new = String(repeating: "b", count: 42)
        var status = 200
        var body = ""
        if request.httpMethod == "POST" {
            if revision == 2 { status = 401 }
            else if revision == 3 { body = "1:{\"success\":false}" }
            else if revision == 1 && request.value(forHTTPHeaderField: "Next-Action") == old {
                status = 404; body = "Server action not found."
            } else { body = #"1:{"success":true,"subscription":{"tier":{"name":"Free"},"usage":{"percentUsed":28,"resetsAt":2000000000}}}"# }
        } else if request.url?.path == "/" {
            body = "<script src=\"/_next/\(chunkRoot)app.js\"></script><script src=\"/_next/\(chunkRoot)loader.js\"></script>"
        } else if request.url?.lastPathComponent == "app.js" {
            body = "e.A(123).then(({preloadHatchSettingsData:a})=>a())"
        } else if request.url?.lastPathComponent == "loader.js" {
            body = "[123,e=>{e.v(e=>Promise.all([\"\(chunkRoot)settings.js\"]))}]"
        } else if request.url?.lastPathComponent == "settings.js" {
            body = "createServerReference(\"\(revision == 1 ? new : old)\",x,y,z,\"fetchSubscriptionAction\")"
        } else { status = 404 }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
    static func setRevision(_ value: Int) { lock.lock(); revision = value; lock.unlock() }
    static func useImmutable() { lock.lock(); immutable = true; revision = 0; calls = []; lock.unlock() }
    static func requests() -> [URLRequest] { lock.lock(); defer { lock.unlock() }; return calls }
}

@main struct MuseReaderChecks {
    static func main() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MuseFixture.self]
        let reader = MuseUsageReader(configuration: configuration)
        do { _ = try await reader.read(cookie: ""); fatalError("missing session accepted") }
        catch MuseUsageError.signInRequired {}
        precondition(MuseFixture.requests().isEmpty, "signed-out refresh must not contact network")
        let first = try await reader.read(cookie: "fixture=opaque")
        precondition(first.remaining == 72 && first.plan == "Free")
        let firstCount = MuseFixture.requests().count
        precondition(firstCount == 5, "expected page + lazy settings discovery + subscription")
        _ = try await reader.read(cookie: "fixture=opaque")
        precondition(MuseFixture.requests().count == firstCount + 1, "must cache action ID")
        MuseFixture.setRevision(1)
        _ = try await reader.read(cookie: "fixture=opaque")
        precondition(MuseFixture.requests().count == firstCount + 7, "stale action must rediscover and retry once")
        for request in MuseFixture.requests() where request.url?.path != "/" {
            precondition(request.value(forHTTPHeaderField: "Cookie") == nil, "public JS must not receive credentials")
        }
        MuseFixture.setRevision(2)
        do { _ = try await reader.read(cookie: "fixture=opaque"); fatalError("expired login accepted") }
        catch MuseUsageError.signInRequired {}
        MuseFixture.setRevision(3)
        do { _ = try await reader.read(cookie: "fixture=opaque"); fatalError("changed contract accepted") }
        catch MuseUsageError.interfaceChanged {}
        MuseFixture.useImmutable()
        let modernReader = MuseUsageReader(configuration: configuration)
        let modern = try await modernReader.read(cookie: "fixture=opaque")
        precondition(modern.remaining == 72)
        let modernRequests = MuseFixture.requests()
        precondition(modernRequests.count == 5, "immutable chunks must discover lazy Settings and subscription")
        precondition(modernRequests.filter { $0.url?.path != "/" }.allSatisfy {
            $0.url!.path.hasPrefix("/_next/static/immutable/chunks/") && $0.value(forHTTPHeaderField: "Cookie") == nil
        }, "preserve immutable paths and credential scope")
        _ = try await modernReader.read(cookie: "fixture=opaque")
        precondition(MuseFixture.requests().count == 6, "immutable deployment must cache action ID")
        print("PASS Muse legacy/immutable lazy Settings discovery, cached action, deploy recovery, credential scope, expired login, malformed payload; offline")
    }
}
