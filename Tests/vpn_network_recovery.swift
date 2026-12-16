// All endpoints and responses here are synthetic; no subscription secrets or live network are used.
import Foundation
import SwiftUI
import CodexTrafficLightCore

final class RecoveryProtocol: URLProtocol {
    enum Event { case network(Int), response(Int, String?, String?) }
    static let lock = NSLock()
    nonisolated(unsafe) static var events: [Event] = []
    nonisolated(unsafe) static var requests = 0
    static func configure(_ value: [Event]) { lock.withLock { events = value; requests = 0 } }
    static func count() -> Int { lock.withLock { requests } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let event = Self.lock.withLock { () -> Event in
            Self.requests += 1
            precondition(!Self.events.isEmpty, "unexpected retry")
            return Self.events.removeFirst()
        }
        switch event {
        case .network(let code): client?.urlProtocol(self, didFailWithError: URLError(URLError.Code(rawValue: code)))
        case .response(let status, let quota, let retry):
            var headers: [String: String] = [:]
            headers["subscription-userinfo"] = quota
            headers["Retry-After"] = retry
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}

final class RecoveryState: @unchecked Sendable {
    let lock = NSLock()
    private var time = Date(timeIntervalSince1970: 1000)
    private var localTime = 100
    private var used = 30
    private var mode = 0
    private var requests = 0
    private var missing = false
    func date() -> Date { lock.withLock { time } }
    func advance(_ value: Double) { lock.withLock { time = time.addingTimeInterval(value) } }
    func setMode(_ value: Int) { lock.withLock { mode = value } }
    func setLocal(used: Int, time: Int) { lock.withLock { self.used = used; self.localTime = time } }
    func setMissing(_ value: Bool) { lock.withLock { missing = value } }
    func count() -> Int { lock.withLock { requests } }
    func load() throws -> VPNSubscriptionProfile {
        let (used, date, missing) = lock.withLock { (used, localTime, missing) }
        if missing { throw VPNSubscriptionError.missingClient }
        return try VPNSubscriptionProfile.current(from: """
        current: sample
        items:
        - uid: sample
          type: remote
          name: Fixture
          url: https://example.invalid/sub
          extra:
            upload: 0
            download: \(used)
            total: 1000
          updated: \(date)
        """)
    }
    func probe(_ url: URL) async throws -> VPNAllowance {
        let mode = lock.withLock { requests += 1; return self.mode }
        if mode == 1 { throw VPNSubscriptionError.network(NSURLErrorTimedOut) }
        if mode == 2 { throw VPNSubscriptionError.http(429, retryAfter: 120) }
        if mode == 3 {
            setLocal(used: 550, time: 2500)
            throw VPNSubscriptionError.network(NSURLErrorTimedOut)
        }
        return try VPNAllowance.parse(header: "upload=100;download=200;total=1000")
    }
}

@main struct VPNRecoveryChecks {
    @MainActor static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RecoveryProtocol.self]
        let url = URL(string: "https://example.invalid/sub")!
        let good = "upload=100;download=200;total=1000"
        RecoveryProtocol.configure([.network(NSURLErrorTimedOut), .response(200, good, nil)])
        let recovered = try await VPNHeaderProbe.read(url, configuration: config)
        precondition(recovered.used == 300 && RecoveryProtocol.count() == 2)
        RecoveryProtocol.configure([.response(503, nil, nil), .response(200, good, nil)])
        _ = try await VPNHeaderProbe.read(url, configuration: config)
        precondition(RecoveryProtocol.count() == 2)
        RecoveryProtocol.configure([.network(NSURLErrorNetworkConnectionLost), .network(NSURLErrorNetworkConnectionLost)])
        do { _ = try await VPNHeaderProbe.read(url, configuration: config); fatalError("repeated failure accepted") }
        catch VPNSubscriptionError.network(NSURLErrorNetworkConnectionLost) {}
        precondition(RecoveryProtocol.count() == 2, "must stop after one retry")
        for event in [RecoveryProtocol.Event.response(403, nil, nil), .response(429, nil, "120"),
                      .response(200, nil, nil), .response(200, "bad quota", nil),
                      .network(NSURLErrorServerCertificateUntrusted), .response(503, nil, "120")] {
            RecoveryProtocol.configure([event])
            do { _ = try await VPNHeaderProbe.read(url, configuration: config); fatalError("bad response accepted") }
            catch is VPNSubscriptionError {}
            precondition(RecoveryProtocol.count() == 1, "permanent/rate-limit/long Retry-After failure retried")
        }
        precondition(VPNSubscriptionError.network(NSURLErrorTimedOut).errorDescription == "连接超时")
        precondition(VPNSubscriptionError.http(429, retryAfter: 120).retryCooldown == 120)
        print("PASS transient timeout/server retry recovery, single-retry bound, permanent errors, missing quota, TLS and Retry-After; offline")

        let state = RecoveryState()
        let model = VPNUsageModel(load: { try state.load() }, probe: { try await state.probe($0) }, now: { state.date() })
        func refresh(force: Bool = true) async throws {
            model.refresh(force: force)
            for _ in 0..<1000 {
                if !model.loading { return }
                try await Task.sleep(for: .milliseconds(5))
            }
            fatalError("model stuck")
        }
        try await refresh()
        precondition(model.allowance?.used == 300 && !model.cached)
        state.advance(2000); state.setMode(1); state.setLocal(used: 400, time: 2000)
        try await refresh()
        precondition(model.allowance?.used == 400 && model.updatedAt == Date(timeIntervalSince1970: 2000) && model.cached)
        precondition(model.error?.contains("连接超时") == true)
        state.setLocal(used: 50, time: 1500)
        try await refresh()
        precondition(model.allowance?.used == 400 && model.updatedAt == Date(timeIntervalSince1970: 2000), "old local data must not replace newer cache")
        state.setMode(3)
        try await refresh()
        precondition(model.allowance?.used == 550 && model.updatedAt == Date(timeIntervalSince1970: 2500), "must re-read Clash cache after network failure")
        state.setMissing(true)
        try await refresh()
        precondition(model.allowance?.used == 550 && model.cached, "temporary metadata read failure must retain known cache")
        state.setMissing(false); state.setMode(2)
        try await refresh()
        let limitedCount = state.count()
        try await refresh()
        precondition(state.count() == limitedCount, "manual refresh must honor rate-limit cooldown")
        state.advance(119); try await refresh(force: false)
        precondition(state.count() == limitedCount)
        state.advance(1); state.setMode(0); try await refresh()
        precondition(state.count() == limitedCount + 1 && model.error == nil && !model.cached)
        print("PASS newer-cache selection, no cache regression, post-failure cache reload, source timestamps, specific errors, cooldown and recovery; offline")
    }
}
