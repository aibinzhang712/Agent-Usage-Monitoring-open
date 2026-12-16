import Cocoa
import WebKit
import CodexTrafficLightCore

final class RefreshFixture: @unchecked Sendable {
    private let lock = NSLock()
    private var time = Date(timeIntervalSince1970: 1_800_000_000)
    private var counts = [0, 0, 0]
    private var codexFailure = false
    private var vpnLimited = false
    private var codexReset = Date(timeIntervalSince1970: 1_800_500_000)
    private var museReset = Date(timeIntervalSince1970: 1_800_600_000)
    func date() -> Date { lock.withLock { time } }
    func advance(_ seconds: Double) { lock.withLock { time = time.addingTimeInterval(seconds) } }
    func count(_ index: Int) -> Int { lock.withLock { counts[index] } }
    func failCodex(_ value: Bool) { lock.withLock { codexFailure = value } }
    func limitVPN(_ value: Bool) { lock.withLock { vpnLimited = value } }
    func resets(codex: Date, muse: Date) { lock.withLock { codexReset = codex; museReset = muse } }
    func codex() throws -> UsageDisplaySnapshot {
        let values = lock.withLock { counts[0] += 1; return (time, codexReset, codexFailure) }
        if values.2 { throw CodexAppServerQuotaError.launchFailed("fixture") }
        return try UsageDisplaySnapshot.parse(Data("{\"rateLimits\":{\"primary\":{\"usedPercent\":23,\"windowDurationMins\":300,\"resetsAt\":\(values.1.timeIntervalSince1970)},\"secondary\":{\"usedPercent\":40,\"windowDurationMins\":10080,\"resetsAt\":1800900000}}}".utf8), now: values.0)
    }
    func muse() throws -> MuseUsageSnapshot {
        let values = lock.withLock { counts[1] += 1; return (time, museReset) }
        return try MuseUsageSnapshot.parse("{\"success\":true,\"subscription\":{\"usage\":{\"percentUsed\":30,\"resetsAt\":\(values.1.timeIntervalSince1970)}}}", now: values.0)
    }
    func vpn() throws -> VPNAllowance {
        let limited = lock.withLock { counts[2] += 1; return vpnLimited }
        if limited { throw VPNSubscriptionError.http(429, retryAfter: 120) }
        return try VPNAllowance.parse(header: "upload=100;download=200;total=1000")
    }
}

@main struct RefreshSchedulerChecks {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        func make(_ fixture: RefreshFixture) -> UsagePanelModel {
            let muse = MuseAccount(store: .nonPersistent(), now: { fixture.date() }, readUsage: { _ in try fixture.muse() })
            let vpn = VPNUsageModel(load: {
                try VPNSubscriptionProfile.current(from: """
                current: fixture
                items:
                - uid: fixture
                  type: remote
                  name: Fixture
                  url: https://example.invalid/sub
                """)
            }, probe: { _ in try fixture.vpn() }, now: { fixture.date() })
            return UsagePanelModel(muse: muse, vpn: vpn, now: { fixture.date() }, readCodex: { try fixture.codex() })
        }
        func wait(_ model: UsagePanelModel) {
            let deadline = Date().addingTimeInterval(5)
            while (model.loading || model.muse.loading || model.vpn.loading) && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.005))
            }
            precondition(!model.loading && !model.muse.loading && !model.vpn.loading)
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        let state = RefreshFixture(), model = make(state)
        model.refresh(); wait(model)
        precondition((0..<3).allSatisfy { state.count($0) == 1 })
        model.setBackgroundRefreshEnabled(true)
        state.advance(60); model.runAutomaticRefresh(); wait(model)
        precondition((0..<3).allSatisfy { state.count($0) == 1 }, "background cadence must remain five minutes")
        let owner = UUID()
        model.setPanelVisible(true, owner: owner); model.runAutomaticRefresh(); wait(model)
        precondition(state.count(0) == 2 && state.count(1) == 2 && state.count(2) == 1, "open panel must check AI at one minute without accelerating VPN")
        state.advance(60); model.runAutomaticRefresh(); wait(model)
        precondition(state.count(0) == 3 && state.count(1) == 3 && state.count(2) == 1)
        model.setPanelVisible(false, owner: owner)
        state.advance(180); model.runAutomaticRefresh(); wait(model)
        precondition(state.count(0) == 3 && state.count(1) == 3 && state.count(2) == 2, "VPN must refresh at five minutes independently")
        model.setBackgroundRefreshEnabled(false)
        state.advance(1000); model.runAutomaticRefresh(); wait(model)
        precondition(state.count(0) == 3 && state.count(2) == 2, "closed menu mode must stop automatic work")
        model.setPanelVisible(true, owner: owner); model.runAutomaticRefresh(); wait(model)
        precondition(state.count(0) == 4 && state.count(1) == 4 && state.count(2) == 3)
        model.setPanelVisible(false, owner: owner)
        print("PASS independent five-minute background cadence, visible AI one-minute checks, fixed VPN cadence, closed menu stop and reopen")

        let failure = RefreshFixture(), failed = make(failure)
        failed.refresh(); wait(failed); failed.setBackgroundRefreshEnabled(true)
        failure.failCodex(true); failed.refreshCodex(force: true); wait(failed)
        for _ in 0..<5 { failed.refresh(); wait(failed) }
        precondition(failure.count(0) == 2, "repeated hover bypassed backoff")
        failure.advance(29); failed.runAutomaticRefresh(); wait(failed)
        precondition(failure.count(0) == 2)
        failure.advance(1); failed.runAutomaticRefresh(); wait(failed)
        precondition(failure.count(0) == 3 && failure.count(1) == 1 && failure.count(2) == 1)
        failure.advance(59); failed.runAutomaticRefresh(); wait(failed)
        precondition(failure.count(0) == 3)
        failure.advance(1); failed.runAutomaticRefresh(); wait(failed)
        precondition(failure.count(0) == 4)
        failure.failCodex(false); failed.refreshCodex(force: true); wait(failed)
        precondition(failure.count(0) == 5 && failed.error == nil)
        failed.setBackgroundRefreshEnabled(false)
        print("PASS automatic backoff without cross-service requests; manual bypass and success recovery")

        let rate = RefreshFixture(), limited = make(rate)
        limited.refresh(); wait(limited); limited.setBackgroundRefreshEnabled(true)
        rate.limitVPN(true); limited.vpn.refresh(force: true); wait(limited)
        precondition(rate.count(2) == 2)
        limited.refresh(force: true); wait(limited)
        precondition(rate.count(2) == 2, "manual request bypassed server cooldown")
        rate.advance(119); limited.runAutomaticRefresh(); wait(limited)
        precondition(rate.count(2) == 2)
        rate.advance(1); rate.limitVPN(false); limited.runAutomaticRefresh(); wait(limited)
        precondition(rate.count(2) == 3 && limited.vpn.error == nil)
        limited.setBackgroundRefreshEnabled(false)
        print("PASS server cooldown governs automatic and manual requests")

        let reset = RefreshFixture(), resetModel = make(reset), start = reset.date()
        reset.resets(codex: start.addingTimeInterval(10), muse: start.addingTimeInterval(20))
        resetModel.refresh(); wait(resetModel); resetModel.setBackgroundRefreshEnabled(true)
        for step in [15.0, 10, 5, 10, 30, 10] {
            reset.advance(step); resetModel.runAutomaticRefresh(); wait(resetModel)
        }
        precondition(reset.count(0) == 4 && reset.count(1) == 4 && reset.count(2) == 1,
                     "reset checks must bypass cache, target only the due service and stop after three probes")
        reset.advance(150); resetModel.runAutomaticRefresh(); wait(resetModel)
        precondition(reset.count(0) == 4 && reset.count(1) == 4)
        reset.resets(codex: reset.date().addingTimeInterval(10), muse: reset.date().addingTimeInterval(1000))
        resetModel.refreshCodex(force: true); wait(resetModel)
        reset.advance(15); resetModel.runAutomaticRefresh(); wait(resetModel)
        precondition(reset.count(0) == 6, "a new reset window did not rearm")
        resetModel.setBackgroundRefreshEnabled(false)
        print("PASS reset follow-up cache bypass, independent windows, maximum three checks for stale reset timestamps and new-window rearming; offline")
    }
}
