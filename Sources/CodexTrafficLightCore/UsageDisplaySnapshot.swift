import Foundation

/// Display data is separate from task state; missing windows remain unavailable.
public struct UsageDisplaySnapshot: Codable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        public let remaining: Double
        public let resetsAt: Date?
    }
    public let fiveHour: Window?
    public let weekly: Window?
    public let fetchedAt: Date
    public let plan: String?

    public static func parse(_ data: Data, now: Date = Date()) throws -> Self {
        struct Bucket: Decodable {
            struct Limit: Decodable {
                let usedPercent: Double
                let windowDurationMins: Int?
                let resetsAt: Double?
            }
            let limitId: String?
            let primary: Limit?
            let secondary: Limit?
            let planType: String?
        }
        struct Response: Decodable {
            let rateLimits: Bucket?
            let rateLimitsByLimitId: [String: Bucket]?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let bucket = response.rateLimitsByLimitId?["codex"]
            ?? response.rateLimitsByLimitId?.values.first(where: { $0.limitId == "codex" })
            ?? response.rateLimits.flatMap { $0.limitId == nil || $0.limitId == "codex" ? $0 : nil }
        guard let bucket else { throw CodexAppServerQuotaError.missingQuota }
        let windows = [bucket.primary, bucket.secondary].compactMap { $0 }
        func window(_ duration: Int) -> Window? {
            guard let value = windows.first(where: { $0.windowDurationMins == duration }),
                  value.usedPercent.isFinite else { return nil }
            return Window(remaining: min(100, max(0, 100 - value.usedPercent)),
                          resetsAt: value.resetsAt.flatMap {
                              $0.isFinite && $0 > 0 && $0 <= 253_402_300_799 ? Date(timeIntervalSince1970: $0) : nil
                          })
        }
        let fiveHour = window(300), weekly = window(10_080)
        guard fiveHour != nil || weekly != nil else { throw CodexAppServerQuotaError.missingQuota }
        return Self(fiveHour: fiveHour, weekly: weekly, fetchedAt: now, plan: bucket.planType)
    }
}
