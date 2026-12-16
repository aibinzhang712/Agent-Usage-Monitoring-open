import SwiftUI
import CodexTrafficLightCore

@MainActor
final class VPNUsageModel: ObservableObject {
    @Published private(set) var name = "VPN 订阅"
    @Published private(set) var allowance: VPNAllowance?
    @Published private(set) var updatedAt: Date?
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var cached = true
    private var lastSuccess: Date?
    private var profileID: String?
    private var profileURL: URL?
    private var refreshPolicy = UsageRefreshPolicy()
    private let now: @Sendable () -> Date
    private let load: @Sendable () throws -> VPNSubscriptionProfile
    private let probe: @Sendable (URL) async throws -> VPNAllowance

    init(load: @escaping @Sendable () throws -> VPNSubscriptionProfile = { try VPNSubscriptionProfile.local() },
         probe: @escaping @Sendable (URL) async throws -> VPNAllowance = { try await VPNSubscriptionTransport.read($0) },
         now: @escaping @Sendable () -> Date = { Date() }) {
        self.load = load; self.probe = probe; self.now = now
    }

    private func readProfile() async throws -> VPNSubscriptionProfile {
        try await Task.detached(priority: .utility) { [load] in try load() }.value
    }

    private func adoptNewerLocalCache(_ profile: VPNSubscriptionProfile) {
        guard let local = profile.allowance else { return }
        if allowance == nil || profile.updatedAt.map({ $0 > (updatedAt ?? .distantPast) }) == true {
            allowance = local
            updatedAt = profile.updatedAt
            cached = true
        }
    }

    func nextAutomaticRefresh(at date: Date, interval: TimeInterval) -> Date? {
        loading ? nil : refreshPolicy.nextDate(now: date, lastSuccess: lastSuccess, interval: interval)
    }

    func refresh(force: Bool = false) {
        guard !loading else { return }
        loading = true
        Task {
            defer { loading = false }
            do {
                let profile = try await readProfile()
                if profileID != profile.id || profileURL != profile.subscriptionURL {
                    profileID = profile.id; profileURL = profile.subscriptionURL
                    allowance = nil; updatedAt = nil; lastSuccess = nil; refreshPolicy.succeeded()
                }
                name = profile.name
                adoptNewerLocalCache(profile)
                // Manual refresh bypasses ordinary backoff, never provider cooldown.
                guard refreshPolicy.permits(now: now(), lastSuccess: lastSuccess, force: force) else { return }
                error = nil
                do {
                    guard let url = profile.subscriptionURL else { throw VPNSubscriptionError.unavailable }
                    allowance = try await probe(url)
                    updatedAt = now(); lastSuccess = updatedAt; cached = false
                    refreshPolicy.succeeded()
                } catch {
                    // Clash may have refreshed while our network attempt was in flight.
                    if let latest = try? await readProfile(), latest.id == profile.id, latest.subscriptionURL == profile.subscriptionURL {
                        adoptNewerLocalCache(latest)
                    }
                    cached = true
                    let failure = error as? VPNSubscriptionError
                    refreshPolicy.failed(now: now(), serverDelay: failure?.retryCooldown)
                    let reason = failure?.errorDescription ?? "订阅网络连接失败"
                    self.error = reason + (allowance == nil ? " · 暂无可用缓存" : " · 显示缓存")
                }
            } catch {
                // A missing/changed active profile must never fall back to another account.
                if case VPNSubscriptionError.noActiveSubscription = error {
                    allowance = nil; updatedAt = nil; profileID = nil; profileURL = nil
                    lastSuccess = nil
                }
                if refreshPolicy.permits(now: now(), lastSuccess: lastSuccess, force: force, bypassCache: true) {
                    refreshPolicy.failed(now: now())
                }
                self.error = (error as? VPNSubscriptionError)?.errorDescription ?? "暂时无法读取 VPN 订阅"
                cached = true
            }
        }
    }

}

struct VPNUsageSection: View {
    @ObservedObject var model: VPNUsageModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                ServiceBadge(symbol: "globe", tint: .teal, service: .vpn)
                VStack(alignment: .leading, spacing: 2) {
                    Text("VPN 订阅").font(.system(size: 14, weight: .semibold))
                    Text(model.name).font(.system(size: 11)).foregroundStyle(Color.primary).lineLimit(1)
                }
                Spacer()
                if model.loading { ProgressView().controlSize(.mini) }
                if let usage = model.allowance {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(VPNAllowance.bytes(usage.remaining)).font(.system(size: 17, weight: .semibold)).monospacedDigit()
                        if let date = model.updatedAt { UsageUpdatedLabel(date: date, cached: model.cached) }
                    }
                }
            }
            if let usage = model.allowance {
                AllowanceBar(remaining: usage.remainingPercent, tint: .teal)
                HStack {
                    Text("已用 \(VPNAllowance.bytes(usage.used))")
                    Spacer()
                    Text("共 \(VPNAllowance.bytes(usage.total))")
                }.font(.system(size: 12)).foregroundStyle(Color.primary).monospacedDigit()
                if let expiry = usage.expiresAt {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        let days = max(0, Int(expiry.timeIntervalSince(context.date) / 86400))
                        HStack {
                            Text(expiry <= context.date ? "套餐已到期" : days == 0 ? "24 小时内到期" : "\(days) 天后到期")
                                .fontWeight(.semibold)
                                .foregroundStyle(expiry <= context.date || days <= 3 ? Color.orange : Color.primary)
                            Spacer()
                            Text(expiry.formatted(.dateTime.year().month().day())).foregroundStyle(Color.primary)
                        }
                    }.font(.system(size: 12))
                } else { Text("服务商未设置到期时间").font(.system(size: 12)).foregroundStyle(Color.primary) }
            } else {
                Text(model.loading ? "正在读取订阅流量…" : "等待可用的订阅数据")
                    .font(.system(size: 12)).foregroundStyle(Color.primary)
            }
            if let error = model.error {
                Text(error).font(.system(size: 11)).foregroundStyle(.orange).lineLimit(2)
            }
        }.padding(13).background(ServiceSurface())
    }
}

struct ServiceBadge: View {
    let symbol: String
    let tint: Color
    var service: UsageService? = nil
    var body: some View {
        Group {
            if let service { ServiceGlyph(service: service, size: 15) }
            else { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)) }
        }.foregroundStyle(tint)
            .frame(width: 30, height: 30).background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
    }
}

struct ServiceSurface: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        RoundedRectangle(cornerRadius: 15)
            .fill(Color.primary.opacity(scheme == .dark ? 0.035 : 0.025))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Color.primary.opacity(0.055)))
    }
}

struct AllowanceBar: View {
    let remaining: Double?
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                if let remaining {
                    Capsule().fill(remaining <= 10 ? Color.red : remaining <= 25 ? Color.orange : tint)
                        .frame(width: geometry.size.width * min(100, max(0, remaining)) / 100)
                }
            }
        }.frame(height: 6)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.42), value: remaining)
            .accessibilityHidden(true)
    }
}

/// Shared timestamp placement; stale source dates remain visible across days.
struct UsageUpdatedLabel: View {
    let date: Date
    var cached = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let time = Calendar.current.isDate(date, inSameDayAs: context.date)
                ? date.formatted(.dateTime.hour().minute())
                : date.formatted(.dateTime.month().day().hour().minute())
            Text(time + (cached ? " 缓存" : " 更新"))
                .font(.system(size: 11)).fontWeight(.regular).foregroundStyle(Color.primary)
                .monospacedDigit().lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .help("数据时间：" + date.formatted(.dateTime.year().month().day().hour().minute()))
        }
    }
}
