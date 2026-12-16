import SwiftUI
import CodexTrafficLightCore

struct MuseUsageSection: View {
    @ObservedObject var account: MuseAccount
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                ServiceBadge(symbol: "sparkles", tint: .blue, service: .muse)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Muse").font(.system(size: 14, weight: .semibold))
                    Text("AI 订阅额度").font(.system(size: 11)).foregroundStyle(Color.primary)
                }
                Spacer()
                if account.loading { ProgressView().controlSize(.mini) }
                VStack(alignment: .trailing, spacing: 3) {
                    Button(account.needsSignIn ? "连接账号 ↗" : account.snapshot?.plan ?? "账号 ↗") { account.connect() }
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.blue)
                        .help("登录 Muse 或切换账号")
                    if let snapshot = account.snapshot { UsageUpdatedLabel(date: snapshot.fetchedAt) }
                }
            }
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let snapshot = account.snapshot
                let expired = snapshot?.resetsAt.map { $0 <= context.date } ?? false
                let remaining = expired ? nil : snapshot?.remaining
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("每周额度").font(.system(size: 12)).foregroundStyle(Color.primary)
                        Spacer()
                        Text(remaining.map { "\(Int($0.rounded()))% 剩余" } ?? (expired ? "待刷新" : account.loading ? "获取中…" : "待连接"))
                            .font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.primary).monospacedDigit()
                    }
                    AllowanceBar(remaining: remaining, tint: .blue)
                    if expired { Text("已到重置时间，请刷新额度") }
                    else if let reset = snapshot?.resetsAt, let countdown = QuotaResetCountdown.label(until: reset, now: context.date) {
                        let date = Text(" · " + reset.formatted(.dateTime.month().day().hour().minute())).fontWeight(.medium)
                        Text("\(emphasizedCountdown(countdown + "重置"))\(date)")
                    } else { Text(account.needsSignIn ? "连接 Muse 后，额度自动显示在这里" : "重置时间暂不可用") }
                    if !expired, let label = snapshot?.tokenLabel { Text(tokenText(label)).foregroundStyle(Color.primary) }
                    if let label = snapshot?.topupLabel, !label.isEmpty { Text("额外额度 · " + tokenText(label)) }
                }.font(.system(size: 12)).foregroundStyle(Color.primary).monospacedDigit()
            }
            if let error = account.error, error != MuseUsageError.signInRequired.errorDescription {
                Text(error + (account.snapshot == nil ? "" : " · 显示上次数据"))
                    .font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(13).background(ServiceSurface())
    }

    private func tokenText(_ label: String) -> String {
        var text = label
        if let start = text.firstIndex(of: "("), let end = text.lastIndex(of: ")"), start < end {
            text = String(text[text.index(after: start)..<end])
        }
        if text.hasSuffix(" tokens left") { return "剩余 " + text.replacingOccurrences(of: " tokens left", with: " tokens") }
        return text.replacingOccurrences(of: "% used", with: "% 已用")
    }
}

/// Emphasize the digits while leaving dense Chinese glyphs at their regular weight.
func emphasizedCountdown(_ label: String) -> Text {
    var result = Text("")
    var segment = ""
    var numeric = false
    for character in label {
        if !segment.isEmpty, character.isNumber != numeric {
            result = Text("\(result)\(Text(segment).fontWeight(numeric ? .semibold : .regular))")
            segment = ""
        }
        numeric = character.isNumber
        segment.append(character)
    }
    if !segment.isEmpty { result = Text("\(result)\(Text(segment).fontWeight(numeric ? .semibold : .regular))") }
    return result
}
