import Cocoa
import Combine
import SwiftUI
import ServiceManagement
import CodexTrafficLightCore

enum PanelAppearance: String, CaseIterable {
    case system, light, dark
    var title: String {
        switch self { case .system: "跟随系统"; case .light: "浅色"; case .dark: "深色" }
    }
    var native: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum UsageDisplayMode: String, CaseIterable {
    case menuBar, notch
    var title: String { self == .menuBar ? "菜单栏" : "刘海屏" }
}

@MainActor
final class PanelPreferences: ObservableObject {
    @Published var appearance: PanelAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: "panelAppearance") }
    }
    @Published var displayMode: UsageDisplayMode {
        didSet { defaults.set(displayMode.rawValue, forKey: "usageDisplayMode") }
    }
    @Published var notchFullScreenOnly: Bool {
        didSet { defaults.set(notchFullScreenOnly, forKey: "notchFullScreenOnly") }
    }
    @Published var notchAlwaysVisible: Bool {
        didSet { defaults.set(notchAlwaysVisible, forKey: "notchAlwaysVisible") }
    }
    @Published var trackCodexActivity: Bool {
        didSet { defaults.set(trackCodexActivity, forKey: "trackCodexActivity") }
    }
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        displayMode = UsageDisplayMode(rawValue: defaults.string(forKey: "usageDisplayMode") ?? "") ?? .menuBar
        notchFullScreenOnly = defaults.bool(forKey: "notchFullScreenOnly")
        notchAlwaysVisible = defaults.object(forKey: "notchAlwaysVisible") as? Bool ?? true
        trackCodexActivity = defaults.bool(forKey: "trackCodexActivity")
        appearance = PanelAppearance(rawValue: defaults.string(forKey: "panelAppearance") ?? "") ?? .system
    }
}

@MainActor
final class PanelNavigation: ObservableObject {
    @Published var showingSettings = false
    @Published var cleaned = false
    func escape() -> Bool {
        guard showingSettings else { return false }
        showingSettings = false
        return true
    }
}

@MainActor
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

/// The switch expresses registration intent; the caption distinguishes approval.
@MainActor
final class LaunchAtLoginModel: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var requiresApproval = false
    @Published private(set) var updating = false
    @Published private(set) var error: String?
    @Published private(set) var message = "已关闭"
    private let service: any LoginItemService
    private let legacyURL: URL
    let isPackaged: Bool

    init(service: any LoginItemService = SMAppService.mainApp, legacyURL: URL? = nil,
         isPackaged: Bool = Bundle.main.bundleURL.pathExtension == "app") {
        self.service = service
        self.legacyURL = legacyURL ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.codex.traffic-light-mxp.plist")
        self.isPackaged = isPackaged
        refresh()
    }

    private var hasLegacyItem: Bool { FileManager.default.fileExists(atPath: legacyURL.path) }

    func refresh() {
        let status = service.status
        requiresApproval = status == .requiresApproval
        enabled = status == .enabled || requiresApproval || hasLegacyItem
        message = !isPackaged ? "请安装 App 后设置自启动"
            : requiresApproval ? "待系统允许，尚未生效"
            : hasLegacyItem ? "已启用旧版启动项"
            : status == .enabled ? "已开启，下次登录自动启动" : "已关闭"
    }

    func setEnabled(_ value: Bool) {
        guard isPackaged, !updating else { return }
        updating = true
        error = nil
        Task { @MainActor in
            await Task.yield()
            defer { updating = false }
            do {
                if value {
                    if service.status != .enabled && service.status != .requiresApproval { try service.register() }
                } else if service.status == .enabled || service.status == .requiresApproval {
                    try service.unregister()
                }
                // Do not unload the running legacy process during migration.
                if hasLegacyItem { try FileManager.default.removeItem(at: legacyURL) }
                refresh()
            } catch {
                refresh()
                self.error = "未能完成设置，请检查系统登录项"
                NSLog("用量助手: login item update failed: %@", String(describing: error))
            }
        }
    }

    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

@MainActor
final class UsagePanelModel: ObservableObject {
    let muse: MuseAccount
    let vpn: VPNUsageModel
    init(muse: MuseAccount? = nil, vpn: VPNUsageModel? = nil,
         now: @escaping @Sendable () -> Date = { Date() },
         readCodex: (@Sendable () throws -> UsageDisplaySnapshot)? = nil) {
        self.muse = muse ?? MuseAccount()
        self.vpn = vpn ?? VPNUsageModel()
        self.now = now
        self.readCodex = readCodex ?? { try Self.readCodexQuota() }
        Publishers.Merge3(self.$snapshot.map { _ in () }, self.$loading.map { _ in () }, self.$error.map { _ in () })
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.scheduleAutomaticRefresh() }.store(in: &refreshSubscriptions)
        self.muse.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.scheduleAutomaticRefresh() }.store(in: &refreshSubscriptions)
        self.vpn.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.scheduleAutomaticRefresh() }.store(in: &refreshSubscriptions)
    }
    @Published var snapshot: UsageDisplaySnapshot?
    @Published var loading = false
    @Published var error: String?
    @Published var state: LightState = .idle
    private let worker = DispatchQueue(label: "com.codex.pulse.quota", qos: .utility)
    private var lastSuccess: Date?
    private var refreshPolicy = UsageRefreshPolicy()
    private let now: @Sendable () -> Date
    private let readCodex: @Sendable () throws -> UsageDisplaySnapshot
    private var refreshSubscriptions = Set<AnyCancellable>()
    private var automaticTimer: Timer?
    private var backgroundRefresh = false
    private var visiblePanels = Set<UUID>()
    private var resetChecks = QuotaResetRefreshTracker()

    func refresh(force: Bool = false) {
        muse.refresh(force: force)
        vpn.refresh(force: force)
        refreshCodex(force: force)
    }

    func refreshCodex(force: Bool = false, bypassCache: Bool = false) {
        guard !loading, refreshPolicy.permits(now: now(), lastSuccess: lastSuccess, force: force, bypassCache: bypassCache) else { return }
        loading = true
        error = nil
        let readCodex = readCodex
        worker.async { [weak self] in
            let result = Result { try readCodex() }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.loading = false
                switch result {
                case .success(let snapshot):
                    self.snapshot = snapshot
                    self.lastSuccess = self.now()
                    self.refreshPolicy.succeeded()
                case .failure(let error):
                    self.refreshPolicy.failed(now: self.now())
                    switch error as? CodexAppServerQuotaError {
                    case .initializeTimedOut, .rateLimitsTimedOut:
                        self.error = "额度查询超时，点击重试"
                    case .launchFailed:
                        self.error = "无法启动本机 Codex，请检查安装后重试"
                    case .appServerReturnedError:
                        self.error = "Codex 未能返回额度，请确认登录后重试"
                    default:
                        self.error = "暂时无法获取额度，点击重试"
                    }
                }
            }
        }
    }

    nonisolated private static func readCodexQuota() throws -> UsageDisplaySnapshot {
        let candidates = [ProcessInfo.processInfo.environment["CODEX_TRAFFIC_LIGHT_CODEX_BIN"],
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "/Applications/Codex.app/Contents/Resources/codex", "/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
        guard let binary = candidates.compactMap({ $0 }).first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw CodexAppServerQuotaError.launchFailed("Codex unavailable")
        }
        let transport = ProcessCodexAppServerTransport(codexBinary: binary, initializeTimeout: 8, rateLimitsTimeout: 12)
        return try UsageDisplaySnapshot.parse(transport.readRateLimits())
    }

    func setBackgroundRefreshEnabled(_ enabled: Bool) {
        guard backgroundRefresh != enabled else { return }
        backgroundRefresh = enabled
        scheduleAutomaticRefresh()
    }
    func setPanelVisible(_ visible: Bool, owner: UUID) {
        guard visiblePanels.contains(owner) != visible else { return }
        if visible { visiblePanels.insert(owner) } else { visiblePanels.remove(owner) }
        scheduleAutomaticRefresh()
    }
    private var automaticActive: Bool { backgroundRefresh || !visiblePanels.isEmpty }
    private var refreshInterval: TimeInterval { visiblePanels.isEmpty ? 300 : 60 }

    private func resetWindows() -> [(key: String, date: Date?)] {
        [("codex-5h", snapshot?.fiveHour?.resetsAt), ("codex-weekly", snapshot?.weekly?.resetsAt), ("muse-weekly", muse.snapshot?.resetsAt)]
    }
    private func resetDeadline(forCodex: Bool) -> Date? {
        var tracker = resetChecks
        let deadlines = resetWindows().filter { $0.key.hasPrefix("codex") == forCodex }
            .compactMap { tracker.deadline(key: $0.key, reset: $0.date) }
        return deadlines.min()
    }
    private func nextCodexRefresh(at date: Date) -> Date? {
        guard !loading else { return nil }
        let regular = refreshPolicy.nextDate(now: date, lastSuccess: lastSuccess, interval: refreshInterval)
        let reset = resetDeadline(forCodex: true).map { refreshPolicy.allowingAutomaticDate($0) }
        return min(regular, reset ?? .distantFuture)
    }
    private func nextMuseRefresh(at date: Date) -> Date? {
        guard let regular = muse.nextAutomaticRefresh(at: date, interval: refreshInterval) else { return nil }
        let reset = resetDeadline(forCodex: false).map { muse.allowingAutomaticDate($0) }
        return min(regular, reset ?? .distantFuture)
    }
    func freshness(for service: UsageService, at date: Date) -> UsageFreshness {
        switch service {
        case .codex:
            let window = snapshot?.fiveHour ?? snapshot?.weekly
            return .describe(title: "Codex · " + (snapshot?.fiveHour != nil ? "5 小时额度" : "每周额度"),
                updatedAt: snapshot?.fetchedAt, hasData: snapshot != nil, loading: loading, error: error,
                expired: window?.resetsAt.map { $0 <= date } ?? false,
                nextCheck: automaticActive ? nextCodexRefresh(at: date) : nil, now: date)
        case .muse:
            return .describe(title: "Muse · 套餐额度", updatedAt: muse.snapshot?.fetchedAt,
                hasData: muse.snapshot != nil, loading: muse.loading, error: muse.error,
                expired: muse.snapshot?.resetsAt.map { $0 <= date } ?? false,
                unavailable: muse.needsSignIn ? "未连接" : "更新失败",
                nextCheck: automaticActive ? nextMuseRefresh(at: date) : nil, now: date)
        case .vpn:
            return .describe(title: "VPN · 剩余流量", updatedAt: vpn.updatedAt,
                hasData: vpn.allowance != nil, loading: vpn.loading, error: vpn.error, cached: vpn.cached,
                unavailable: vpn.error == nil ? "待更新" : "更新失败",
                nextCheck: automaticActive ? vpn.nextAutomaticRefresh(at: date, interval: 300) : nil, now: date)
        }
    }

    private func scheduleAutomaticRefresh() {
        automaticTimer?.invalidate(); automaticTimer = nil
        guard automaticActive else { return }
        let date = now()
        let due = [nextCodexRefresh(at: date), nextMuseRefresh(at: date), vpn.nextAutomaticRefresh(at: date, interval: 300)].compactMap { $0 }.min()
        guard let due else { return }
        let delay = max(0.1, due.timeIntervalSince(date))
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.runAutomaticRefresh() }
        }
        timer.tolerance = min(15, delay * 0.05)
        RunLoop.main.add(timer, forMode: .common)
        automaticTimer = timer
    }
    private func consumeDueResets(forCodex: Bool, at date: Date) -> Bool {
        var due = false
        for window in resetWindows() where window.key.hasPrefix("codex") == forCodex {
            if let reset = window.date, let deadline = resetChecks.deadline(key: window.key, reset: reset), deadline <= date {
                resetChecks.attempted(key: window.key, reset: reset, now: date)
                due = true
            }
        }
        return due
    }
    /// Also used by clock-controlled integration checks; the timer never bypasses backoff.
    func runAutomaticRefresh() {
        automaticTimer?.invalidate(); automaticTimer = nil
        guard automaticActive else { return }
        let date = now()
        if let due = nextCodexRefresh(at: date), due <= date {
            refreshCodex(bypassCache: consumeDueResets(forCodex: true, at: date))
        }
        if let due = nextMuseRefresh(at: date), due <= date {
            muse.refresh(bypassCache: consumeDueResets(forCodex: false, at: date))
        }
        if let due = vpn.nextAutomaticRefresh(at: date, interval: 300), due <= date { vpn.refresh() }
        scheduleAutomaticRefresh()
    }

}

private struct PanelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

private struct ShortcutButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ShortcutButtonBody(configuration: configuration)
    }
}

@MainActor
private final class ShortcutInteraction: ObservableObject {
    @Published var hovering = false
}

private struct ShortcutButtonBody: View {
    let configuration: ButtonStyle.Configuration
    @StateObject private var interaction = ShortcutInteraction()
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.65 : 1)
            .background((colorScheme == .dark ? Color.white : Color.black).opacity(interaction.hovering ? 0.065 : 0), in: RoundedRectangle(cornerRadius: 8))
            .onHover { interaction.hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: interaction.hovering)
    }
}

@MainActor
private enum PanelBranding {
    static var appIcon: NSImage {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) { return image }
        return NSImage(named: NSImage.applicationIconName) ?? NSImage()
    }
}

struct UsagePanel: View {
    @ObservedObject var model: UsagePanelModel
    var brandIcon: NSImage = PanelBranding.appIcon
    @StateObject private var launchAtLogin = LaunchAtLoginModel()
    var clear: () -> Void
    var quit: () -> Void
    @ObservedObject var preferences: PanelPreferences = PanelPreferences()
    @ObservedObject var navigation: PanelNavigation = PanelNavigation()
    var onReturnFromNotchSettings: (() -> Void)?
    @Environment(\.colorScheme) private var colorScheme
    private var purple: Color { colorScheme == .dark ? Color(red: 0.68, green: 0.56, blue: 1) : Color(red: 0.40, green: 0.27, blue: 0.78) }
    private var muted: Color { Color.primary }
    private var timingTextColor: Color { colorScheme == .light ? .black : muted }
    private let usageURL = URL(string: "https://chatgpt.com/codex/settings/usage")!

    var body: some View {
        ZStack(alignment: .top) {
            if onReturnFromNotchSettings != nil || navigation.showingSettings {
                settings.transition(.identity)
            } else {
                dashboard.transition(.identity)
            }
        }
        .buttonStyle(PanelButtonStyle())
        .onAppear { launchAtLogin.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launchAtLogin.refresh()
        }
        .padding(14).frame(width: 390, height: 600, alignment: .top)
        .foregroundStyle(Color.primary)
        .background((colorScheme == .dark
            ? Color(red: 0.105, green: 0.11, blue: 0.125)
            : Color(red: 0.97, green: 0.97, blue: 0.985)).opacity(colorScheme == .dark ? 0.82 : 0.72))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.primary.opacity(0.09)))
    }

    private var dashboard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("用量助手").font(.system(size: 20, weight: .semibold))
                    Text("AI 额度与网络流量").font(.system(size: 12)).foregroundStyle(muted)
                }
                Spacer()
                Image(nsImage: brandIcon)
                    .resizable().interpolation(.high).scaledToFit()
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
            }.padding(.horizontal, 4).padding(.top, 2).padding(.bottom, 10)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 8) {
                    codexSection
                    MuseUsageSection(account: model.muse)
                    VPNUsageSection(model: model.vpn)
                }.padding(.bottom, 4)
            }

            HStack(spacing: 4) {
                Button { navigation.showingSettings = true } label: {
                    Image(systemName: "gearshape").frame(width: 30, height: 30).contentShape(Rectangle())
                }
                .help("设置").accessibilityLabel("设置")
                Spacer(minLength: 0)
                RefreshAllButton(model: model, muse: model.muse, vpn: model.vpn)
                Spacer(minLength: 0)
                Button(action: quit) {
                    Image(systemName: "power").frame(width: 30, height: 30).contentShape(Rectangle())
                }.help("退出 用量助手").accessibilityLabel("退出 用量助手")
            }
            .font(.system(size: 14))
            .buttonStyle(ShortcutButtonStyle())
            .padding(.top, 8)
            .overlay(alignment: .top) { Divider().opacity(0.5) }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button {
                    if let onReturnFromNotchSettings { onReturnFromNotchSettings() }
                    else { navigation.showingSettings = false }
                } label: {
                    Label("返回", systemImage: "chevron.left")
                        .font(.system(size: 12)).frame(height: 30).padding(.horizontal, 6)
                }.buttonStyle(ShortcutButtonStyle()).help("返回额度面板（Esc）")
                Spacer()
                Text("设置").font(.system(size: 16, weight: .semibold))
            }
            .padding(.top, 4)

            Text("显示方式").font(.system(size: 13, weight: .semibold)).padding(.top, 18)
            Picker("显示方式", selection: $preferences.displayMode) {
                ForEach(UsageDisplayMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
            }.pickerStyle(.segmented).labelsHidden().padding(.top, 8)
            Text("刘海屏模式：悬停看余量，点击看详情；无刘海屏时自动使用菜单栏")
                .font(.system(size: 11)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true).padding(.top, 6)

            if preferences.displayMode == .notch {
                Toggle("刘海常显", isOn: $preferences.notchAlwaysVisible)
                    .toggleStyle(.switch).controlSize(.small).padding(.top, 10)
                if preferences.notchAlwaysVisible {
                    Toggle("仅在全屏时常显", isOn: $preferences.notchFullScreenOnly)
                        .toggleStyle(.switch).controlSize(.small).padding(.top, 4)
                }
                Text(!preferences.notchAlwaysVisible ? "平时隐藏，悬停查看用量" :
                     preferences.notchFullScreenOnly ? "桌面隐藏，全屏时轮播用量" : "常显时轮播三项用量")
                    .font(.system(size: 11)).foregroundStyle(muted)
            }

            Text("常规面板外观").font(.system(size: 13, weight: .semibold)).padding(.top, 16)
            Picker("外观", selection: $preferences.appearance) {
                ForEach(PanelAppearance.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }.pickerStyle(.segmented).labelsHidden().padding(.top, 10)
            Text("立即生效，并记住你的选择")
                .font(.system(size: 12)).foregroundStyle(muted).padding(.top, 8)

            Divider().padding(.vertical, 14)
            HStack {
                Text("登录时自动启动").font(.system(size: 13, weight: .medium))
                Spacer()
                if launchAtLogin.updating { ProgressView().controlSize(.mini) }
                Toggle("登录时自动启动", isOn: Binding(
                    get: { launchAtLogin.enabled }, set: { launchAtLogin.setEnabled($0) }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    .disabled(!launchAtLogin.isPackaged || launchAtLogin.updating)
            }
            Text(launchAtLogin.updating ? "正在更新…" : launchAtLogin.error ?? launchAtLogin.message)
                .font(.system(size: 12)).foregroundStyle(launchAtLogin.error != nil || launchAtLogin.requiresApproval ? Color.orange : muted)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 7)
            if launchAtLogin.requiresApproval || launchAtLogin.error != nil {
                Button("前往系统设置 ↗") { launchAtLogin.openSettings() }
                    .font(.system(size: 12)).foregroundStyle(purple).padding(.top, 6)
            }

            Divider().padding(.vertical, 14)
            Toggle("显示 Codex 工作状态", isOn: $preferences.trackCodexActivity)
                .font(.system(size: 13, weight: .medium)).toggleStyle(.switch).controlSize(.small)
            Text("关闭后停止任务日志监听，Codex 额度监测仍然可用")
                .font(.system(size: 11)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            if preferences.trackCodexActivity {
            Button {
                clear()
                navigation.cleaned = true
            } label: {
                HStack {
                    Image(systemName: navigation.cleaned ? "checkmark.circle" : "arrow.triangle.2.circlepath")
                    Text(navigation.cleaned ? "已完成核查" : "清理 Codex 失联任务")
                    Spacer()
                }.font(.system(size: 13)).padding(.vertical, 6).contentShape(Rectangle())
            }.buttonStyle(ShortcutButtonStyle())
            Text("仅清理 Codex 失联状态，保留正常任务")
                .font(.system(size: 11)).foregroundStyle(muted).padding(.top, 3)
            }
            Spacer(minLength: 8)
            HStack {
                if onReturnFromNotchSettings != nil {
                    Button("退出用量助手", action: quit).buttonStyle(ShortcutButtonStyle())
                } else { Text("用量助手") }
                Spacer()
                Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版")
            }.font(.system(size: 12)).foregroundStyle(muted).padding(.bottom, 5)
        }.frame(width: 350, alignment: .leading).padding(.horizontal, 6)
    }

    private var codexSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                ServiceBadge(symbol: "terminal", tint: purple, service: .codex)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Codex").font(.system(size: 14, weight: .semibold))
                    if preferences.trackCodexActivity {
                        Text("任务 · " + model.state.label).font(.system(size: 11)).foregroundStyle(muted)
                    } else {
                        Text("订阅额度").font(.system(size: 11)).foregroundStyle(muted)
                    }
                }
                Spacer()
                if model.loading { ProgressView().controlSize(.mini) }
                VStack(alignment: .trailing, spacing: 3) {
                    Button { NSWorkspace.shared.open(usageURL) } label: {
                        Text(model.snapshot?.plan?.uppercased() ?? "账号用量 ↗")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(purple)
                    }.help("打开 Codex 账号用量")
                    if let snapshot = model.snapshot { UsageUpdatedLabel(date: snapshot.fetchedAt) }
                }
            }
            TimelineView(.periodic(from: .now, by: 60)) { context in
                HStack(alignment: .top, spacing: 14) {
                    quotaColumn(title: "5 小时额度", window: model.snapshot?.fiveHour, tint: .green, now: context.date)
                    Divider().frame(height: 76)
                    quotaColumn(title: "每周额度", window: model.snapshot?.weekly, tint: purple, now: context.date)
                }
            }
            if let error = model.error {
                Text(error + (model.snapshot == nil ? "" : " · 显示上次数据"))
                    .font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(13).background(ServiceSurface())
    }

    private func quotaColumn(title: String, window: UsageDisplaySnapshot.Window?, tint: Color, now: Date) -> some View {
        let expired = window?.resetsAt.map { $0 <= now } ?? false
        let remaining = expired ? nil : window?.remaining
        return VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12)).foregroundStyle(muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(remaining.map { "\(Int($0.rounded()))%" } ?? (expired ? "待刷新" : model.loading ? "获取中" : "—"))
                    .font(.system(size: 21, weight: .semibold)).monospacedDigit()
                if remaining != nil { Text("剩余").font(.system(size: 11)).foregroundStyle(muted) }
            }
            AllowanceBar(remaining: remaining, tint: tint)
            if expired { Text("已到重置时间") }
            else if let reset = window?.resetsAt, let countdown = QuotaResetCountdown.label(until: reset, now: now) {
                emphasizedCountdown(countdown + "重置").lineLimit(1).minimumScaleFactor(0.8)
            } else { Text(window == nil ? "等待额度数据" : "重置时间未知") }
        }.font(.system(size: 11)).foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

}

private struct RefreshAllButton: View {
    @ObservedObject var model: UsagePanelModel
    @ObservedObject var muse: MuseAccount
    @ObservedObject var vpn: VPNUsageModel
    private var busy: Bool { model.loading || muse.loading || vpn.loading }
    var body: some View {
        Button { model.refresh(force: true) } label: {
            UsageRefreshLabel(busy: busy).font(.system(size: 12.5)).padding(.horizontal, 8).frame(height: 30).contentShape(Rectangle())
        }.disabled(busy).accessibilityLabel("刷新全部用量")
            .help("刷新 Codex、Muse 和当前 VPN 订阅")
    }
}


/// Numeric transitions are driven by successful values, never by a display timer.
struct UsageValueTransition: ViewModifier {
    let value: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 14.0, *), !reduceMotion {
            content.contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.32), value: value)
        } else { content }
    }
}

/// The spinner exists only during a request; idle/hidden UI has no animation clock.
struct UsageRefreshLabel: View {
    let busy: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 5) {
            ZStack {
                if busy && !reduceMotion {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }.frame(width: 14, height: 14)
            Text(busy ? "正在更新" : "刷新全部")
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: busy)
    }
}
