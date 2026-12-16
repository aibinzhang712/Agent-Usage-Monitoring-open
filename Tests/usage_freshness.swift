import Foundation
import CodexTrafficLightCore

@main struct FreshnessChecks {
    static func main() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for (seconds, label) in [(0.0, "刚更新"), (59, "刚更新"), (60, "1分前"), (3599, "59分前"), (3600, "1小时前"), (86400, "1天前")] {
            precondition(UsageFreshness.age(since: now.addingTimeInterval(-seconds), now: now) == label)
        }
        let old = now.addingTimeInterval(-120)
        let normal = UsageFreshness.describe(title: "Codex", updatedAt: old, hasData: true, loading: false, nextCheck: now.addingTimeInterval(60), now: now)
        precondition(normal.label == "2分前" && !normal.isWarning && normal.help.contains("最后成功更新：") && normal.help.contains("下一次自动检查："))
        let failed = UsageFreshness.describe(title: "Codex", updatedAt: old, hasData: true, loading: false, error: "连接失败", now: now)
        precondition(failed.label == "旧数据" && failed.isWarning && failed.help.contains("连接失败"))
        precondition(failed.help.contains(old.formatted(.dateTime.year().month().day().hour().minute().second())), "failed attempts must preserve source timestamp")
        let loading = UsageFreshness.describe(title: "Codex", updatedAt: old, hasData: true, loading: true, error: "连接失败", now: now)
        precondition(loading.label == "更新中" && !loading.help.contains("更新情况：连接失败"))
        let cache = UsageFreshness.describe(title: "VPN", updatedAt: old, hasData: true, loading: false, cached: true, now: now)
        precondition(cache.label == "缓存" && cache.help.contains("缓存数据时间：") && !cache.help.contains("最后成功更新："))
        let missing = UsageFreshness.describe(title: "VPN", updatedAt: nil, hasData: true, loading: false, now: now)
        precondition(missing.label == "时间未知")
        let signedOut = UsageFreshness.describe(title: "Muse", updatedAt: nil, hasData: false, loading: false, error: "需要登录", unavailable: "未连接", now: now)
        precondition(signedOut.label == "未连接" && signedOut.help.contains("尚无可用数据"))
        let expired = UsageFreshness.describe(title: "Codex", updatedAt: old, hasData: true, loading: false, expired: true, now: now)
        precondition(expired.label == "待更新" && expired.isWarning)
        print("PASS relative age boundaries, source timestamps, old-data/loading distinction, cache source, missing time, login and reset state")
    }
}
