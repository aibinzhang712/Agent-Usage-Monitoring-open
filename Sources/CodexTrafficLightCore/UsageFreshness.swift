import Foundation

/// Display the source-data time, never the time of a failed attempt or a redraw.
public struct UsageFreshness: Equatable, Sendable {
    public let label: String
    public let isWarning: Bool
    public let help: String

    public static func describe(title: String, updatedAt: Date?, hasData: Bool, loading: Bool,
                                error: String? = nil, cached: Bool = false, expired: Bool = false,
                                unavailable: String = "待更新", nextCheck: Date? = nil, now: Date) -> Self {
        let label: String
        let warning: Bool
        if loading { label = "更新中"; warning = false }
        else if !hasData { label = unavailable; warning = error != nil && unavailable != "未连接" }
        else if error != nil { label = "旧数据"; warning = true }
        else if expired { label = "待更新"; warning = true }
        else if cached { label = "缓存"; warning = true }
        else if let updatedAt { label = age(since: updatedAt, now: now); warning = false }
        else { label = "时间未知"; warning = false }

        var lines = [title]
        if let updatedAt, hasData {
            let prefix = cached ? "缓存数据时间：" : "最后成功更新："
            lines.append(prefix + updatedAt.formatted(.dateTime.year().month().day().hour().minute().second()))
        } else { lines.append(hasData ? "数据时间：未知" : "尚无可用数据") }
        if loading { lines.append("正在查询最新用量") }
        if expired { lines.append("已到额度重置时间，等待新数据") }
        if let error, !loading { lines.append("更新情况：" + error) }
        if let nextCheck {
            lines.append("下一次自动检查：" + (nextCheck <= now ? "即将进行" : "约 " + nextCheck.formatted(.dateTime.month().day().hour().minute().second())))
        }
        lines.append("点击打开完整用量窗口")
        return Self(label: label, isWarning: warning, help: lines.joined(separator: "\n"))
    }

    public static func age(since date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "刚更新" }
        if seconds < 3600 { return "\(Int(seconds / 60))分前" }
        if seconds < 86400 { return "\(Int(seconds / 3600))小时前" }
        if seconds < 365 * 86400 { return "\(Int(seconds / 86400))天前" }
        return "\(Int(seconds / (365 * 86400)))年前"
    }
}
