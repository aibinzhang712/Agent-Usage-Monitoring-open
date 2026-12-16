import Foundation
import SwiftUI
import CodexTrafficLightCore

final class ProbeState: @unchecked Sendable {
    private let lock = NSLock()
    private var failure = false
    private var invalid = false
    private var other = false
    private var attempts = 0
    private var moment = Date(timeIntervalSince1970: 1_800_000_000)
    func date() -> Date { lock.withLock { moment } }
    func advance(_ seconds: Double) { lock.withLock { moment = moment.addingTimeInterval(seconds) } }
    func fail(_ value: Bool) { lock.lock(); failure = value; lock.unlock() }
    func missing(_ value: Bool) { lock.lock(); invalid = value; lock.unlock() }
    func switchProfile() { lock.lock(); other = true; lock.unlock() }
    func count() -> Int { lock.lock(); defer { lock.unlock() }; return attempts }
    func load() throws -> VPNSubscriptionProfile {
        lock.lock(); let invalid = invalid, other = other; lock.unlock()
        if invalid { throw VPNSubscriptionError.noActiveSubscription }
        return try VPNSubscriptionProfile.current(from: """
        current: \(other ? "second" : "active")
        items:
        - uid: \(other ? "second" : "active")
          type: remote
          name: \(other ? "Second" : "AI 云边")
          url: https://example.invalid/sub
          extra:
            upload: 10
            download: 20
            total: 1000
            expire: 0
          updated: 100
        """)
    }
    func read(_ url: URL) async throws -> VPNAllowance {
        lock.withLock { attempts += 1 }
        let shouldFail = lock.withLock { failure }
        if shouldFail { throw VPNSubscriptionError.unavailable }
        return try VPNAllowance.parse(header: "upload=100;download=200;total=1000")
    }
}

final class HeaderFixture: URLProtocol {
    nonisolated(unsafe) static var reject = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.reject ? 403 : 200,
            httpVersion: "HTTP/1.1", headerFields: ["Subscription-Userinfo": "upload=100;download=200;total=1000;expire=0"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct VPNModelChecks {
    @MainActor static func main() async throws {
        if CommandLine.arguments.contains("--live") {
            let profile = try VPNSubscriptionProfile.local()
            guard let url = profile.subscriptionURL else { fatalError("no HTTPS subscription") }
            let quota: VPNAllowance
            do { quota = try await VPNSubscriptionTransport.read(url) }
            catch { print("LIVE VPN probe failed: " + ((error as? VPNSubscriptionError)?.errorDescription ?? "unknown")); exit(1) }
            print("LIVE VPN \(profile.name): used=\(VPNAllowance.bytes(quota.used)), remaining=\(VPNAllowance.bytes(quota.remaining)), total=\(VPNAllowance.bytes(quota.total))")
            return
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HeaderFixture.self]
        let quota = try await VPNHeaderProbe.read(URL(string: "https://example.invalid/sub")!, configuration: configuration)
        precondition(quota.used == 300 && quota.remaining == 700)
        HeaderFixture.reject = true
        do {
            _ = try await VPNHeaderProbe.read(URL(string: "https://example.invalid/sub")!, configuration: configuration)
            fatalError("non-success subscription response accepted")
        } catch VPNSubscriptionError.http(403, _) {}
        print("PASS VPN native header-only probe and rejected subscription response; offline")
        let state = ProbeState()
        let model = VPNUsageModel(load: { try state.load() }, probe: { try await state.read($0) })
        func wait() async throws {
            for _ in 0..<1000 {
                if !model.loading { return }
                try await Task.sleep(for: .milliseconds(5))
            }
            fatalError("VPN refresh did not finish")
        }
        model.refresh(); model.refresh(force: true)
        try await wait()
        precondition(state.count() == 1 && model.allowance?.used == 300 && !model.cached)
        let date = model.updatedAt
        model.refresh(); try await wait()
        precondition(state.count() == 1, "60-second cache must suppress remote request")
        state.fail(true)
        model.refresh(force: true); try await wait()
        precondition(model.cached && model.error != nil && model.allowance?.used == 300 && model.updatedAt == date, "failure must preserve source time and last remote success")
        model.refresh(); try await wait()
        precondition(state.count() == 2, "automatic retry must wait for backoff")
        model.refresh(force: true); try await wait()
        precondition(state.count() == 3, "manual retry must bypass ordinary backoff")
        state.switchProfile()
        model.refresh(); try await wait()
        precondition(model.name == "Second" && model.allowance?.used == 30 && model.updatedAt == Date(timeIntervalSince1970: 100), "switching profile must never retain previous account usage")
        state.missing(true)
        model.refresh(); try await wait()
        precondition(model.allowance == nil, "missing active profile must not present an unrelated subscription")
        let clock = ProbeState()
        let timed = VPNUsageModel(load: { try clock.load() }, probe: { try await clock.read($0) }, now: { clock.date() })
        func waitTimed() async throws {
            for _ in 0..<1000 {
                if !timed.loading { return }
                try await Task.sleep(for: .milliseconds(5))
            }
            fatalError("timed VPN refresh did not finish")
        }
        timed.refresh(); try await waitTimed()
        clock.advance(59)
        timed.refresh(); try await waitTimed()
        precondition(clock.count() == 1, "59-second-old quota must reuse cache")
        clock.advance(1)
        timed.refresh(); try await waitTimed()
        precondition(clock.count() == 2, "quota must refetch exactly at 60 seconds")
        print("PASS VPN in-flight deduplication, 60s cache, remote failure retention, source timestamps, profile switch and missing active profile; offline")
    }
}
