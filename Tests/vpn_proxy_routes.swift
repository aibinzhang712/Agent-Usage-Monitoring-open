import Foundation
import Darwin
import CodexTrafficLightCore

final class RouteState: @unchecked Sendable {
    static let shared = RouteState()
    private let lock = NSLock()
    private var mode = 0
    private var primary = 0
    private var fallback = 0
    func reset(_ mode: Int) { lock.withLock { self.mode = mode; primary = 0; fallback = 0 } }
    func hit(primary: Bool) -> Int { lock.withLock { if primary { self.primary += 1 } else { fallback += 1 }; return mode } }
    func counts() -> (Int, Int) { lock.withLock { (primary, fallback) } }
}

class PrimaryRoute: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let mode = RouteState.shared.hit(primary: true)
        if mode == 0 || mode == 3 { client?.urlProtocol(self, didFailWithError: URLError(.timedOut)); return }
        if mode == 4 { client?.urlProtocol(self, didFailWithError: URLError(.serverCertificateUntrusted)); return }
        let status = mode == 1 ? 407 : mode == 2 ? 429 : 403
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
final class FallbackRoute: PrimaryRoute {
    override func startLoading() {
        let mode = RouteState.shared.hit(primary: false)
        if mode == 3 { client?.urlProtocol(self, didFailWithError: URLError(.timedOut)); return }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["subscription-userinfo": "upload=100;download=200;total=1000"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main struct VPNRouteChecks {
    static func main() async throws {
        precondition(ClashProxyEndpoint.parse("mixed-port: 7897\nport: 7899")?.port == 7897)
        precondition(ClashProxyEndpoint.parse("mixed-port: 0\nport: '7899' # http")?.port == 7899)
        precondition(ClashProxyEndpoint.parse("verge_mixed_port: 7897")?.port == 7897)
        precondition(ClashProxyEndpoint.parse("proxies:\n  - name: node\n    port: 443") == nil)
        precondition(ClashProxyEndpoint.parse("mixed-port: 65536\nport: -1") == nil)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("vpn-routes-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try "mixed-port: 10001".write(to: root.appendingPathComponent("clash-verge.yaml"), atomically: true, encoding: .utf8)
        try "mixed-port: 10002".write(to: root.appendingPathComponent("config.yaml"), atomically: true, encoding: .utf8)
        precondition(ClashProxyEndpoint.discover(directory: root, reachable: { _ in true })?.port == 10001)
        precondition(ClashProxyEndpoint.discover(directory: root, reachable: { $0 == 10002 })?.port == 10002)
        precondition(ClashProxyEndpoint.discover(directory: root, reachable: { _ in false }) == nil)
        let dictionary = ClashProxyEndpoint(port: 10001)!.configuration.connectionProxyDictionary!
        precondition(dictionary["HTTPSProxy"] as? String == "127.0.0.1" && dictionary["HTTPSPort"] as? Int == 10001)

        let listener = socket(AF_INET, SOCK_STREAM, 0)
        precondition(listener >= 0)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bound = withUnsafePointer(to: &address) { p in p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        precondition(bound == 0 && listen(listener, 8) == 0)
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) { p in p.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(listener, $0, &size) } }
        let port = Int(UInt16(bigEndian: address.sin_port))
        precondition(ClashProxyEndpoint.isListening(port: port))
        close(listener)
        precondition(!ClashProxyEndpoint.isListening(port: port))
        print("PASS configured runtime port discovery, nested node-port rejection, loopback listener preflight, inactive-core fallback")

        let primary = URLSessionConfiguration.ephemeral
        primary.protocolClasses = [PrimaryRoute.self]
        let fallback = URLSessionConfiguration.ephemeral
        fallback.protocolClasses = [FallbackRoute.self]
        let url = URL(string: "https://example.invalid/sub")!
        for mode in [0, 1] {
            RouteState.shared.reset(mode)
            let quota = try await VPNHeaderProbe.read(url, configuration: primary, fallbackConfiguration: fallback)
            precondition(quota.used == 300)
            let counts = RouteState.shared.counts()
            precondition(counts.0 == 1 && counts.1 == 1, "temporary proxy failure/auth must switch route once")
        }
        for mode in [2, 3, 4, 5] {
            RouteState.shared.reset(mode)
            do { _ = try await VPNHeaderProbe.read(url, configuration: primary, fallbackConfiguration: fallback); fatalError("bad route accepted") }
            catch is VPNSubscriptionError {}
            let counts = RouteState.shared.counts()
            precondition(counts.0 == 1 && counts.1 == (mode == 3 ? 1 : 0), "rate limit/TLS/origin auth must not bypass policy; no third request")
        }
        print("PASS actual alternate-session selection, proxy auth fallback, one-retry bound, rate-limit/TLS/origin-auth preservation; offline")
    }
}
