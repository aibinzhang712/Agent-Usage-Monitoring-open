import Foundation

public enum QuotaResetCountdown {
    /// Minute precision for short windows; day/hour precision for longer windows.
    public static func label(until reset: Date, now: Date = Date()) -> String? {
        let seconds = reset.timeIntervalSince(now)
        guard seconds.isFinite, seconds > 0 else { return nil }
        let roundedMinutes = ceil(seconds / 60)
        guard roundedMinutes < Double(Int.max) else { return nil }
        let minutes = max(1, Int(roundedMinutes))
        let days = minutes / 1440
        let hours = minutes % 1440 / 60
        let remainder = minutes % 60
        if days > 0 { return hours > 0 ? "\(days)天\(hours)小时后" : "\(days)天后" }
        if hours > 0 { return remainder > 0 ? "\(hours)小时\(remainder)分后" : "\(hours)小时后" }
        return "\(remainder)分钟后"
    }
}
