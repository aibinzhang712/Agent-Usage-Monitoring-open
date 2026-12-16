import Foundation
import CodexTrafficLightCore

@main struct RefreshPolicyChecks {
    static func main() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        var policy = UsageRefreshPolicy()
        precondition(policy.permits(now: date, lastSuccess: nil))
        precondition(!policy.permits(now: date.addingTimeInterval(59), lastSuccess: date))
        precondition(policy.permits(now: date.addingTimeInterval(60), lastSuccess: date))
        precondition(policy.nextDate(now: date, lastSuccess: date, interval: 300) == date.addingTimeInterval(300))
        for delay in [30.0, 60, 120, 240, 300, 300, 300] {
            policy.failed(now: date)
            precondition(policy.retryAt == date.addingTimeInterval(delay))
            precondition(!policy.permits(now: date.addingTimeInterval(delay - 1), lastSuccess: nil, bypassCache: true))
            precondition(policy.permits(now: date.addingTimeInterval(delay), lastSuccess: nil))
            precondition(policy.permits(now: date, lastSuccess: nil, force: true))
        }
        policy.failed(now: date, serverDelay: 600)
        precondition(!policy.permits(now: date.addingTimeInterval(599), lastSuccess: nil, force: true))
        precondition(policy.permits(now: date.addingTimeInterval(600), lastSuccess: nil, force: true))
        precondition(policy.allowingAutomaticDate(date) == date.addingTimeInterval(600))
        policy.succeeded()
        precondition(policy.failureCount == 0 && policy.retryAt == nil && policy.serverRetryAt == nil)
        var resets = QuotaResetRefreshTracker()
        precondition(resets.deadline(key: "codex", reset: date) == date.addingTimeInterval(5))
        resets.attempted(key: "codex", reset: date, now: date.addingTimeInterval(5))
        precondition(resets.deadline(key: "codex", reset: date) == date.addingTimeInterval(20))
        resets.attempted(key: "codex", reset: date, now: date.addingTimeInterval(20))
        precondition(resets.deadline(key: "codex", reset: date) == date.addingTimeInterval(60))
        resets.attempted(key: "codex", reset: date, now: date.addingTimeInterval(60))
        precondition(resets.deadline(key: "codex", reset: date) == nil, "old server timestamp caused an infinite reset loop")
        let next = date.addingTimeInterval(18000)
        precondition(resets.deadline(key: "codex", reset: next) == next.addingTimeInterval(5))
        precondition(resets.deadline(key: "muse", reset: date) == date.addingTimeInterval(5))
        precondition(resets.deadline(key: "codex", reset: nil) == nil)
        print("PASS 60s cache, independent 5m deadline, capped exponential backoff, manual bypass, hard cooldown, bounded reset checks and new-window rearming")
    }
}
