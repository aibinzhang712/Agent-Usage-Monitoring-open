import Foundation

/// Independent per-service cache, exponential backoff and non-bypassable provider cooldown.
public struct UsageRefreshPolicy: Sendable {
    public private(set) var failureCount = 0
    public private(set) var retryAt: Date?
    public private(set) var serverRetryAt: Date?
    public init() {}

    public func permits(now: Date, lastSuccess: Date?, force: Bool = false, bypassCache: Bool = false) -> Bool {
        if let serverRetryAt, serverRetryAt > now { return false }
        if force { return true }
        if let retryAt, retryAt > now { return false }
        if failureCount > 0 || bypassCache { return true }
        return lastSuccess.map { now.timeIntervalSince($0) >= 60 } ?? true
    }
    public func nextDate(now: Date, lastSuccess: Date?, interval: TimeInterval) -> Date {
        let base = failureCount > 0 ? (retryAt ?? now) : lastSuccess?.addingTimeInterval(interval) ?? now
        return max(base, serverRetryAt ?? .distantPast)
    }
    public func allowingAutomaticDate(_ date: Date) -> Date {
        max(date, retryAt ?? .distantPast, serverRetryAt ?? .distantPast)
    }
    public mutating func succeeded() { self = Self() }
    public mutating func failed(now: Date, serverDelay: TimeInterval? = nil) {
        failureCount = min(6, failureCount + 1)
        retryAt = now.addingTimeInterval(min(300, 30 * pow(2, Double(failureCount - 1))))
        if let serverDelay {
            serverRetryAt = max(serverRetryAt ?? .distantPast, now.addingTimeInterval(max(0, serverDelay)))
        }
    }
}

/// A reset gets at most three supplemental checks, spaced 5s / +15s / +40s.
/// If a server still returns the old reset timestamp, normal refresh takes over.
public struct QuotaResetRefreshTracker: Sendable {
    private struct Record: Sendable { var reset: Date; var attempts = 0; var lastAttempt: Date? }
    private var records: [String: Record] = [:]
    public init() {}
    public mutating func deadline(key: String, reset: Date?) -> Date? {
        guard let reset else { records.removeValue(forKey: key); return nil }
        if records[key]?.reset != reset { records[key] = Record(reset: reset) }
        guard let record = records[key], record.attempts < 3 else { return nil }
        let initial = reset.addingTimeInterval(5)
        guard let last = record.lastAttempt else { return initial }
        return max(initial, last.addingTimeInterval(record.attempts == 1 ? 15 : 40))
    }
    public mutating func attempted(key: String, reset: Date, now: Date) {
        if records[key]?.reset != reset { records[key] = Record(reset: reset) }
        records[key]?.attempts += 1
        records[key]?.lastAttempt = now
    }
}
