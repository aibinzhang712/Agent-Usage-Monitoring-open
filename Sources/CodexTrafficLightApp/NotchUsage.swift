import Cocoa
import SwiftUI
import Combine
import CodexTrafficLightCore

// AppKit exposes Space changes but not the active Space type on a particular display.
// Resolve the read-only WindowServer query optionally and fall back to window bounds.
@MainActor private enum NotchSpace {
    typealias Connection = @convention(c) () -> Int32
    typealias Displays = @convention(c) (Int32) -> Unmanaged<CFArray>?
    static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    static let queries: (Connection, Displays)? = {
        guard let library,
              let connection = dlsym(library, "SLSMainConnectionID"),
              let displays = dlsym(library, "SLSCopyManagedDisplaySpaces") else { return nil }
        return (unsafeBitCast(connection, to: Connection.self), unsafeBitCast(displays, to: Displays.self))
    }()

    static func isFullScreen(display: CGDirectDisplayID) -> Bool? {
        if let (connection, displays) = queries,
           let list = displays(connection())?.takeRetainedValue() as? [[String: Any]],
           let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue() {
            let name = CFUUIDCreateString(nil, uuid) as String
            for entry in list {
                guard let id = entry["Display Identifier"] as? String,
                      id.caseInsensitiveCompare(name) == .orderedSame || (id == "Main" && display == CGMainDisplayID()),
                      let space = entry["Current Space"] as? [String: Any],
                      let type = space["type"] as? Int else { continue }
                return type == 4
            }
        }
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]] else { return nil }
        let bounds = CGDisplayBounds(display)
        return windows.contains { window in
            guard window[kCGWindowLayer as String] as? Int == 0,
                  let rect = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: rect) else { return false }
            return frame.equalTo(bounds)
        }
    }
}

// An ordinary all-Spaces panel is composited into the sliding desktop snapshots.
// A process-owned overlay Space keeps the same live surface above those snapshots.
private final class NotchOverlaySpace {
    typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    typealias Level = @convention(c) (Int32, Int32, Int32) -> Int32
    typealias Show = @convention(c) (Int32, CFArray) -> Void
    typealias Attach = @convention(c) (Int32, Int32, CFArray, Int32) -> Void
    typealias Destroy = @convention(c) (Int32, Int32) -> Void
    private let connection: Int32
    private let space: Int32
    private let destroy: Destroy

    @MainActor init?(panel: NSPanel) {
        guard let library = NotchSpace.library, let (connect, _) = NotchSpace.queries,
              let create = dlsym(library, "SLSSpaceCreate"),
              let level = dlsym(library, "SLSSpaceSetAbsoluteLevel"),
              let show = dlsym(library, "SLSShowSpaces"),
              let attach = dlsym(library, "SLSSpaceAddWindowsAndRemoveFromSpaces"),
              let release = dlsym(library, "SLSSpaceDestroy") else { return nil }
        connection = connect()
        destroy = unsafeBitCast(release, to: Destroy.self)
        space = unsafeBitCast(create, to: Create.self)(connection, 1, 0)
        guard space > 0 else { return nil }
        guard unsafeBitCast(level, to: Level.self)(connection, space, Int32(panel.level.rawValue)) == 0 else { return nil }
        unsafeBitCast(show, to: Show.self)(connection, [space] as CFArray)
        unsafeBitCast(attach, to: Attach.self)(connection, space, [panel.windowNumber] as CFArray, 7)
    }

    deinit {
        if space > 0 { destroy(connection, space) }
    }
}

/// A fixed hardware exclusion area; only the surrounding screen pixels carry UI.
struct NotchGeometry: Equatable {
    let rect: NSRect
    static func detect(frame: NSRect, topInset: CGFloat, left: NSRect?, right: NSRect?) -> Self? {
        guard topInset > 0, let left, let right, right.minX > left.maxX else { return nil }
        return Self(rect: NSRect(x: left.maxX, y: frame.maxY - topInset,
                                 width: right.minX - left.maxX, height: topInset))
    }
}

/// Hover never opens the full dashboard. Dismissal holds until the pointer leaves.
struct NotchInteraction {
    enum Phase { case compact, peek, expanded }
    private(set) var phase: Phase = .compact
    static let hoverDelay: TimeInterval = 0.16
    static let leaveDelay: TimeInterval = 0.22
    private var enteredAt: TimeInterval?
    private var leftAt: TimeInterval?
    private var heldClosed = false

    mutating func update(inside: Bool, now: TimeInterval) {
        if !inside { heldClosed = false }
        guard phase != .expanded else { return }
        if inside {
            leftAt = nil
            guard !heldClosed else { return }
            if enteredAt == nil { enteredAt = now }
            if now - (enteredAt ?? now) >= Self.hoverDelay { phase = .peek }
        } else {
            enteredAt = nil
            if leftAt == nil { leftAt = now }
            if now - (leftAt ?? now) >= Self.leaveDelay { phase = .compact }
        }
    }
    mutating func expand() { phase = .expanded }
    mutating func dismiss() {
        phase = .compact; enteredAt = nil; leftAt = nil; heldClosed = true
    }
}

/// Keep shell size, content travel and tests on the same two-wing geometry.
enum NotchGlanceLayout {
    static let residentWing: CGFloat = 50
    static let wingWidth: CGFloat = 144
    static let combinedWingWidth = wingWidth * 2
}

@MainActor
final class NotchPresentation: ObservableObject {
    @Published var phase: NotchInteraction.Phase = .compact
    @Published var notchSize = NSSize(width: 220, height: 38)
    @Published var alwaysVisible = true
    @Published var residentIndex = 0
    @Published var onScreen = false
    @Published var showingSettings = false
    var width: CGFloat {
        if showingSettings { return 390 }
        switch phase {
        case .compact: return notchSize.width + (alwaysVisible ? 2 * NotchGlanceLayout.residentWing : 0)
        case .peek: return notchSize.width + NotchGlanceLayout.combinedWingWidth
        case .expanded: return max(660, notchSize.width + 120)
        }
    }
    var height: CGFloat {
        notchSize.height + (showingSettings ? 600 : phase == .expanded ? 286 : 0)
    }
}

/// All transparency outside the visible island passes through to other apps.
@MainActor
private final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class NotchUsageController {
    var availabilityChanged: ((Bool) -> Void)?
    private let usage: UsagePanelModel
    private let preferences: PanelPreferences
    private let presentation: NotchPresentation
    private let pointerLocation: () -> NSPoint
    private let navigation = PanelNavigation()
    private let panel: NotchPanel
    private var overlaySpace: NotchOverlaySpace?
    private var geometry: NotchGeometry?
    private var interaction = NotchInteraction()
    private var hoverTimer: Timer?
    private var pointerInside: Bool?
    private let refreshOwner = UUID()
    private var screenObserver: NSObjectProtocol?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var enabled = false
    private var sleeping = false
    private var notchDisplay: CGDirectDisplayID?
    private var spaceCheck: Task<Void, Never>?
    private var visibilityPreference: AnyCancellable?
    var isVisible: Bool { panel.isVisible }

    init(usage: UsagePanelModel, preferences: PanelPreferences, clear: @escaping () -> Void, quit: @escaping () -> Void,
         presentation: NotchPresentation? = nil, pointerLocation: (() -> NSPoint)? = nil) {
        self.usage = usage; self.preferences = preferences
        self.presentation = presentation ?? NotchPresentation()
        self.pointerLocation = pointerLocation ?? { NSEvent.mouseLocation }
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.acceptsMouseMovedEvents = true
        let host = NSHostingView(rootView: NotchUsageView(usage: usage, muse: usage.muse, vpn: usage.vpn,
            presentation: self.presentation, preferences: preferences, navigation: navigation,
            expand: { [weak self] in self?.expand() }, dismiss: { [weak self] in self?.dismiss() }, clear: clear, quit: quit))
        // The panel owns a fixed canvas; intrinsic measurement otherwise feeds layout
        // changes back into SwiftUI and can keep the display cycle alive while hidden.
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        visibilityPreference = preferences.$notchAlwaysVisible.combineLatest(preferences.$notchFullScreenOnly)
            .sink { [weak self] always, onlyFull in
                self?.applyVisibility(always: always, onlyFull: onlyFull)
            }
        workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.spaceChanged() } })
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.layout() } }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let willSleep = note.name == NSWorkspace.willSleepNotification
                MainActor.assumeIsolated {
                    self?.sleeping = willSleep
                    self?.layout()
                }
            })
        }
    }

    private func applyVisibility(always: Bool, onlyFull: Bool) {
        let show: Bool
        if always && onlyFull {
            guard let notchDisplay,
                  let full = NotchSpace.isFullScreen(display: notchDisplay) else { return }
            show = full
        } else {
            show = always
        }
        if presentation.alwaysVisible != show {
            presentation.alwaysVisible = show
            pointerChanged()
        }
    }

    private func spaceChanged() {
        spaceCheck?.cancel()
        guard enabled, !sleeping, preferences.notchFullScreenOnly, preferences.notchAlwaysVisible else { return }
        applyVisibility(always: true, onlyFull: true)
        // The Space notification can precede the compositor's final display assignment.
        spaceCheck = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self, self.enabled, !self.sleeping else { return }
            self.applyVisibility(always: self.preferences.notchAlwaysVisible, onlyFull: self.preferences.notchFullScreenOnly)
        }
    }

    func setEnabled(_ value: Bool) {
        guard enabled != value else { return }
        enabled = value
        dismiss()
        layout()
    }

    private func layout() {
        let match = NSScreen.screens.compactMap { screen -> (NSScreen, NotchGeometry)? in
            guard let g = NotchGeometry.detect(frame: screen.frame, topInset: screen.safeAreaInsets.top,
                left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea) else { return nil }
            return (screen, g)
        }.first
        guard enabled, !sleeping, let (screen, g) = match else {
            guard presentation.onScreen else { return }
            removeMonitors()
            usage.setBackgroundRefreshEnabled(false)
            usage.setPanelVisible(false, owner: refreshOwner)
            spaceCheck?.cancel()
            notchDisplay = nil
            presentation.onScreen = false
            geometry = nil
            panel.orderOut(nil)
            overlaySpace = nil
            reportAvailability()
            return
        }
        notchDisplay = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        applyVisibility(always: preferences.notchAlwaysVisible, onlyFull: preferences.notchFullScreenOnly)
        let width = min(screen.frame.width, max(740, g.rect.width + 300))
        let height = min(screen.frame.height, g.rect.height + 620)
        let frame = NSRect(x: g.rect.midX - width / 2, y: screen.frame.maxY - height,
                           width: width, height: height)
        if presentation.onScreen && geometry == g && panel.frame == frame { return }
        geometry = g
        if presentation.notchSize != g.rect.size { presentation.notchSize = g.rect.size }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if presentation.onScreen {
            pointerChanged()
            return
        }
        interaction.dismiss()
        presentation.phase = .compact
        presentation.showingSettings = false
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        overlaySpace = NotchOverlaySpace(panel: panel)
        presentation.onScreen = true
        reportAvailability()
        installMonitors()
        usage.setBackgroundRefreshEnabled(true)

        pointerChanged()
    }

    private func reportAvailability() {
        availabilityChanged?(panel.isVisible)
    }

    private var visibleRect: NSRect {
        guard let geometry else { return .zero }
        return NSRect(x: geometry.rect.midX - presentation.width / 2,
                      y: geometry.rect.maxY - presentation.height,
                      width: presentation.width, height: presentation.height)
    }

    func pointerChanged() {
        guard panel.isVisible else { return }
        let location = pointerLocation()
        // A few invisible pixels below the housing make it easy to discover without
        // drawing an extension or intercepting clicks outside the visible surface.
        let hoverRect = presentation.phase == .compact ? visibleRect.insetBy(dx: -4, dy: -4) : visibleRect
        let inside = hoverRect.contains(location)
        interaction.update(inside: inside, now: ProcessInfo.processInfo.systemUptime)
        if interaction.phase != presentation.phase {
            presentation.phase = interaction.phase
            usage.setPanelVisible(interaction.phase != .compact, owner: refreshOwner)

        }
        setMousePassthrough(!visibleRect.contains(location))
        // Movement events only arm a timer when crossing the region boundary.
        // The one-shot delay handles a stationary pointer; idle has no pointer timer.
        if pointerInside != inside {
            pointerInside = inside
            hoverTimer?.invalidate(); hoverTimer = nil
            if presentation.phase != .expanded {
                let delay = (inside ? NotchInteraction.hoverDelay : NotchInteraction.leaveDelay) + 0.01
                let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.hoverTimer = nil
                        self?.pointerChanged()
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
                hoverTimer = timer
            }
        }
    }

    private func setMousePassthrough(_ value: Bool) {
        if panel.ignoresMouseEvents != value { panel.ignoresMouseEvents = value }
    }

    func expand() {
        hoverTimer?.invalidate(); hoverTimer = nil
        interaction.expand()
        presentation.phase = .expanded
        usage.setPanelVisible(true, owner: refreshOwner)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        pointerChanged()
    }

    func dismiss() {
        hoverTimer?.invalidate(); hoverTimer = nil
        pointerInside = nil
        interaction.dismiss()
        presentation.phase = .compact
        usage.setPanelVisible(false, owner: refreshOwner)
        presentation.showingSettings = false
        setMousePassthrough(true)
    }

    private func installMonitors() {
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] event in
            let motion = event.type == .mouseMoved || event.type == .leftMouseDragged || event.type == .rightMouseDragged
            let consumed = MainActor.assumeIsolated {
                guard let self else { return false }
                if motion { self.pointerChanged(); return false }
                if event.type == .keyDown, event.keyCode == 53, self.presentation.phase == .expanded {
                    if self.presentation.showingSettings {
                        self.presentation.showingSettings = false
                    } else { self.dismiss() }
                    return true
                }
                if event.type != .keyDown, !self.visibleRect.contains(NSEvent.mouseLocation) { self.dismiss() }
                return false
            }
            return consumed ? nil : event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] event in
            let motion = event.type == .mouseMoved || event.type == .leftMouseDragged || event.type == .rightMouseDragged
            MainActor.assumeIsolated {
                guard let self else { return }
                if motion { self.pointerChanged(); return }
                if !self.visibleRect.contains(NSEvent.mouseLocation) { self.dismiss() }
            }
        }
    }
    private func removeMonitors() {
        hoverTimer?.invalidate(); hoverTimer = nil
        pointerInside = nil
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil; globalMonitor = nil
    }
}

/// Semantic readouts are shared by the compact rings and detail columns.
struct NotchReadout {
    let remaining: Double?
    let value: String
    let caption: String
    let detail: String
    let stale: Bool

    static func quota(remaining: Double?, reset: Date?, updated: Date?, loading: Bool,
                      unavailable: String, error: Bool, now: Date) -> Self {
        let expired = reset.map { $0 <= now } ?? false
        let valid = expired ? nil : remaining
        let old = error || updated.map { now.timeIntervalSince($0) > 900 } == true
        return Self(remaining: valid,
            value: valid.map { "\(Int($0.rounded()))%" } ?? (expired ? "待刷新" : loading ? "获取中" : "—"),
            caption: expired ? "已到重置时间" : valid == nil ? unavailable : "剩余额度",
            detail: expired ? "已到重置时间，请刷新" : reset.flatMap { QuotaResetCountdown.label(until: $0, now: now) }.map { $0 + "重置" } ?? "重置时间未知",
            stale: old)
    }
}

struct NotchQuotaRing: View {
    let service: UsageService
    let remaining: Double?
    let tint: Color
    var stale = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var color: Color {
        guard let remaining else { return .gray }
        return remaining <= 10 ? .red : remaining <= 25 ? .orange : tint
    }
    var body: some View {
        ZStack {
            Circle().strokeBorder(Color(white: 0.36), lineWidth: 2.5)
            if let remaining {
                Circle().inset(by: 1.25).trim(from: 0, to: min(1, max(0, remaining / 100)))
                    .stroke(color.opacity(stale ? 0.72 : 1), style: StrokeStyle(lineWidth: 2.5, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
            ServiceGlyph(service: service, size: 13, compact: true)
                .foregroundStyle(.white.opacity(remaining == nil || stale ? 0.6 : 1))
        }.frame(width: 24, height: 24)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.42), value: remaining)
    }
}

struct NotchUsageView: View {
    @ObservedObject var usage: UsagePanelModel
    @ObservedObject var muse: MuseAccount
    @ObservedObject var vpn: VPNUsageModel
    @ObservedObject var presentation: NotchPresentation
    @ObservedObject var preferences: PanelPreferences
    @ObservedObject var navigation: PanelNavigation
    var expand: () -> Void
    var dismiss: () -> Void
    var clear: () -> Void
    var quit: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var residentIndex: Int { presentation.residentIndex }
    private let jade = Color(red: 0.65, green: 0.88, blue: 0.78)
    private let lavender = Color(red: 0.75, green: 0.65, blue: 0.93)
    private let cyan = Color(red: 0.57, green: 0.75, blue: 0.88)

    private var morph: Animation? {
        guard !reduceMotion else { return nil }
        // Both directions remain persistent springs, so interrupted motion can
        // carry its velocity forward. Opening breathes; closing is more damped.
        switch presentation.phase {
        case .peek:
            return .spring(response: 0.44, dampingFraction: 0.75, blendDuration: 0.08)
        case .compact:
            return .spring(response: 0.36, dampingFraction: 0.91, blendDuration: 0.08)
        case .expanded:
            return .spring(response: 0.5, dampingFraction: 0.86, blendDuration: 0.08)
        }
    }

    private var reveal: AnyTransition {
        reduceMotion ? .identity : .modifier(
            active: NotchWingProgress(progress: 0),
            identity: NotchWingProgress(progress: 1))
    }

    var body: some View {
        // Mirrored content follows the shell's spring, with a small geometric lag.
        // No delayed jobs or independent opacity timing are involved.
        ZStack(alignment: .top) {
            // Cover the complete active silhouette, including the hardware's rounded
            // corner recesses. Only content, not the black background, avoids the camera.
            NotchBackdrop(cameraSize: presentation.notchSize).fill(.black)
            if presentation.phase == .compact {
                if presentation.alwaysVisible { resident.transition(.opacity) }
            } else {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    surface(now: context.date)
                }
                .transition(reveal)
            }
        }
        .frame(width: presentation.width, height: presentation.height, alignment: .top)
        .clipShape(NotchSilhouette(bottomRadius: presentation.phase == .expanded ? 26 : 10))
        .contentShape(Rectangle())
        .onTapGesture { if presentation.phase != .expanded { expand() } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(presentation.phase == .compact ? "用量助手，悬停展开，点击查看完整用量" : "用量助手")
        .accessibilityAction(named: Text("展开用量总览")) { expand() }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .animation(morph, value: presentation.phase)
        .animation(morph, value: presentation.showingSettings)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task(id: presentation.onScreen && presentation.alwaysVisible && presentation.phase == .compact) {
            guard presentation.onScreen, presentation.alwaysVisible, presentation.phase == .compact else { return }
            do {
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(8))
                    try Task.checkCancellation()
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        presentation.residentIndex = (residentIndex + 1) % 3
                    }
                }
            } catch { return }
        }
    }

    private var activityCaption: String? {
        guard preferences.trackCodexActivity else { return nil }
        switch usage.state {
        case .working: return "工作中"
        case .waiting: return "待回复"
        case .done: return "可验收"
        case .idle, .quit: return nil
        }
    }

    private var resident: some View {
        let names = ["Codex", "Muse", "VPN"]
        let tint = [jade, lavender, cyan][residentIndex]
        let now = Date()
        let window = usage.snapshot?.fiveHour ?? usage.snapshot?.weekly
        let values = [
            NotchReadout.quota(remaining: window?.remaining, reset: window?.resetsAt,
                               updated: usage.snapshot?.fetchedAt, loading: usage.loading,
                               unavailable: "", error: usage.error != nil, now: now).value,
            NotchReadout.quota(remaining: muse.snapshot?.remaining, reset: muse.snapshot?.resetsAt,
                               updated: muse.snapshot?.fetchedAt, loading: muse.loading,
                               unavailable: "", error: muse.error != nil, now: now).value,
            vpn.allowance.map { allowance in
                if let expiry = allowance.expiresAt, expiry <= now { return "已到期" }
                return VPNAllowance.compactGB(allowance.remaining)
            } ?? "—"
        ]
        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                Text(names[residentIndex]).foregroundStyle(tint)
                if let activityCaption {
                    Text(activityCaption).font(.system(size: 10, weight: .medium))
                        .foregroundStyle(usage.state == .waiting ? Color.orange : jade)
                }
            }.frame(width: NotchGlanceLayout.residentWing)
            Color.clear.frame(width: presentation.notchSize.width)
            Text(values[residentIndex]).fontWeight(.semibold).monospacedDigit()
                .frame(width: NotchGlanceLayout.residentWing)
        }
        .font(.system(size: 12, weight: .medium)).lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .frame(height: presentation.notchSize.height)
        .id(residentIndex)
        .transition(reduceMotion ? .identity : .opacity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(names[residentIndex] + "，" + values[residentIndex] +
            (residentIndex == 2 && vpn.allowance != nil && values[2] != "已到期" && !values[2].hasSuffix("T") ? " GB" : "") + (activityCaption.map { "，Codex 任务" + $0 } ?? ""))
    }

    private func surface(now: Date) -> some View {
        let window = usage.snapshot?.fiveHour ?? usage.snapshot?.weekly
        let codex = NotchReadout.quota(remaining: window?.remaining, reset: window?.resetsAt,
            updated: usage.snapshot?.fetchedAt, loading: usage.loading, unavailable: "等待额度数据", error: usage.error != nil, now: now)
        let museValue = NotchReadout.quota(remaining: muse.snapshot?.remaining, reset: muse.snapshot?.resetsAt,
            updated: muse.snapshot?.fetchedAt, loading: muse.loading, unavailable: muse.needsSignIn ? "连接 Muse 账号" : "等待额度数据", error: muse.error != nil, now: now)
        let codexFreshness = usage.freshness(for: .codex, at: now)
        let museFreshness = usage.freshness(for: .muse, at: now)
        let vpnFreshness = usage.freshness(for: .vpn, at: now)
        let expiredVPN = vpn.allowance?.expiresAt.map { $0 <= now } ?? false
        let vpnValue = NotchReadout(remaining: expiredVPN ? nil : vpn.allowance?.remainingPercent,
            value: expiredVPN ? "已到期" : vpn.allowance.map { VPNAllowance.bytes($0.remaining) } ?? "—",
            caption: "流量剩余", detail: vpn.allowance?.expiresAt.map { $0.formatted(.dateTime.month().day()) + "到期" } ?? "到期时间未知",
            stale: vpn.cached || vpn.error != nil)
        return ZStack(alignment: .top) {
            if presentation.phase == .expanded {
                VStack(spacing: 0) {
                    // The entire detail layer starts below the camera, even mid-morph.
                    Color.clear.frame(height: presentation.notchSize.height)
                    ZStack(alignment: .top) {
                        if presentation.showingSettings {
                            UsagePanel(model: usage, clear: clear, quit: quit, preferences: preferences,
                                       navigation: navigation, onReturnFromNotchSettings: { presentation.showingSettings = false })
                                .transition(.identity)
                        } else {
                            dashboard(codex: codex, museValue: museValue, vpnValue: vpnValue, now: now)
                                .frame(width: max(660, presentation.notchSize.width + 120))
                                .transition(.identity)
                        }
                    }.clipped()
                    .animation(nil, value: presentation.showingSettings)
                }
                .transition(reduceMotion ? .identity : .offset(y: 18))
            } else {
                HStack(spacing: 0) {
                    NotchWing(towardCenter: 1) {
                        HStack(spacing: 4) {
                            glance(service: .codex, readout: codex, freshness: codexFreshness, tint: jade, name: "Codex")
                            glance(service: .muse, readout: museValue, freshness: museFreshness, tint: lavender, name: "Muse")
                        }
                    }
                    // Each wing clips before this fixed exclusion. During the animation,
                    // text moves toward the camera but can never draw across its edge.
                    Color.clear.frame(width: presentation.notchSize.width)
                    NotchWing(towardCenter: -1) {
                        glance(service: .vpn, readout: vpnValue, freshness: vpnFreshness, tint: cyan, name: "VPN")
                    }
                }
                .frame(width: presentation.notchSize.width + NotchGlanceLayout.combinedWingWidth, height: presentation.notchSize.height)
                .transition(.identity)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("用量助手，点击查看完整用量")
                .accessibilityValue("Codex " + codex.value + "，" + codexFreshness.label + "；Muse " + museValue.value + "，" + museFreshness.label + "；VPN " + vpnValue.value + "，" + vpnFreshness.label)
            }
        }
    }

    private func glance(service: UsageService, readout: NotchReadout, freshness: UsageFreshness, tint: Color, name: String) -> some View {
        HStack(spacing: 4) {
            NotchQuotaRing(service: service, remaining: readout.remaining, tint: tint, stale: readout.stale)
            // 15 + 13 = 28 pt: in a 38 pt strip the text starts at 5 pt,
            // rather than centering fractional intrinsic font metrics on Retina pixels.
            VStack(alignment: .leading, spacing: 0) {
                Text(readout.value)
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(readout.stale ? .white.opacity(0.65) : .white)
                    .lineLimit(1)
                    .frame(height: 15)
                Text(service == .codex ? activityCaption ?? freshness.label : freshness.label).font(.system(size: 10, weight: .medium)).monospacedDigit()
                    .foregroundStyle(freshness.isWarning ? Color.orange : .white.opacity(0.7))
                    .lineLimit(1).minimumScaleFactor(0.9)
                    .frame(height: 13)
            }.frame(width: service == .codex ? 38 : nil, alignment: .leading)
        }
        .help(freshness.help)
        .accessibilityLabel(name + " " + readout.value + "，" + freshness.label + (service == .codex ? activityCaption.map { "，" + $0 } ?? "" : ""))
    }

    private func dashboard(codex: NotchReadout, museValue: NotchReadout, vpnValue: NotchReadout, now: Date) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("用量总览").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { usage.refresh(force: true) } label: {
                    UsageRefreshLabel(busy: busy).padding(.horizontal, 8).frame(height: 27)
                }.disabled(busy)
                Button { presentation.showingSettings = true } label: {
                    Image(systemName: "gearshape").frame(width: 30, height: 27)
                }.help("设置").accessibilityLabel("设置")
                Button(action: dismiss) {
                    Image(systemName: "chevron.up").frame(width: 30, height: 27)
                }.help("收起（Esc）").accessibilityLabel("收起")
            }.font(.system(size: 12)).buttonStyle(NotchToolbarButtonStyle()).padding(.bottom, 12)

            VStack(spacing: 0) {
                usageRow(.codex, name: "Codex", caption: usage.snapshot?.fiveHour != nil ? "5 小时额度剩余" : "每周额度剩余",
                         readout: codex, tint: jade, updated: usage.snapshot?.fetchedAt, error: usage.error) {
                    usage.refreshCodex(force: true)
                }
                Divider().padding(.horizontal, 12)
                usageRow(.muse, name: "Muse", caption: "订阅额度剩余", readout: museValue, tint: lavender,
                         updated: muse.snapshot?.fetchedAt, error: muse.error) { muse.refresh(force: true) }
                Divider().padding(.horizontal, 12)
                usageRow(.vpn, name: "VPN", caption: vpn.allowance.map { "流量剩余 / 共 " + VPNAllowance.bytes($0.total).replacingOccurrences(of: ".00 ", with: " ") } ?? "流量剩余",
                         readout: vpnValue, tint: cyan, updated: vpn.updatedAt, error: vpn.error) { vpn.refresh(force: true) }
            }.background(Color(white: 0.057), in: RoundedRectangle(cornerRadius: 13))
            HStack {
                if let weekly = usage.snapshot?.weekly, usage.snapshot?.fiveHour != nil {
                    Text(weekly.resetsAt.map { $0 <= now } == true ? "Codex 每周额度待刷新" : "Codex 每周剩余 \(Int(weekly.remaining.rounded()))%")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(muse.needsSignIn ? "连接 Muse 账号 ↗" : "切换 Muse 账号 ↗") { muse.connect() }
                    .foregroundStyle(lavender)
            }.font(.system(size: 11)).padding(.top, 11)
        }.padding(.horizontal, 20).padding(.top, 6).buttonStyle(.plain)
    }

    private var busy: Bool { usage.loading || muse.loading || vpn.loading }

    private func usageRow(_ service: UsageService, name: String, caption: String, readout: NotchReadout,
                          tint: Color, updated: Date?, error: String?, retry: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            ServiceGlyph(service: service, size: 20).foregroundStyle(tint)
                .frame(width: 34, height: 34).background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(name).font(.system(size: 15, weight: .semibold))
                    if service == .codex, let activityCaption {
                        Text(activityCaption).font(.system(size: 10)).foregroundStyle(usage.state == .waiting ? Color.orange : jade)
                    }
                }
                Text(caption).font(.system(size: 11)).foregroundStyle(.secondary)
            }.frame(width: 127, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                let number = readout.value.prefix { $0.isNumber || $0 == "." }
                let unit = readout.value.dropFirst(number.count).trimmingCharacters(in: .whitespaces)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(number.isEmpty ? readout.value : String(number)).font(.system(size: 22, weight: .semibold))
                    if !number.isEmpty && !unit.isEmpty { Text(unit).font(.system(size: 12)).foregroundStyle(.secondary) }
                }.monospacedDigit()
                AllowanceBar(remaining: readout.remaining, tint: tint)
            }.frame(width: 164, alignment: .leading)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 4) {
                Text(readout.detail).font(.system(size: 12, weight: .medium))
                if let updated {
                    HStack(spacing: 3) {
                        if error != nil { Text("上次成功") }
                        UsageUpdatedLabel(date: updated, cached: service == .vpn && vpn.cached && error == nil)
                    }.font(.system(size: 11)).opacity(0.68)
                }
                if let error {
                    Button("刷新失败 · 重试", action: retry).font(.system(size: 11)).foregroundStyle(.orange).help(error)
                }
            }
        }.padding(.horizontal, 12).frame(height: 65)
    }
}

/// The sensor's bounding rectangle includes visible pixels at its rounded corners.
/// Fill a continuous island while moving; a rectangular hole would expose wallpaper.
/// The resting geometry draws nothing, preserving the fully hidden state.
struct NotchBackdrop: Shape {
    let cameraSize: NSSize
    func path(in rect: CGRect) -> Path {
        guard rect.width > cameraSize.width + 0.001 || rect.height > cameraSize.height + 0.001 else {
            return Path()
        }
        return Path(rect)
    }
}

// The transition interpolates one travel value for both wings, not two timed fades.
private struct NotchWingProgressKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

private extension EnvironmentValues {
    var notchWingProgress: CGFloat {
        get { self[NotchWingProgressKey.self] }
        set { self[NotchWingProgressKey.self] = newValue }
    }
}

private struct NotchWingProgress: AnimatableModifier {
    nonisolated var progress: CGFloat
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    func body(content: Content) -> some View {
        content.environment(\.notchWingProgress, progress)
    }
}

/// The full-size glyphs ride the advancing outer edges. Clip each half separately
/// so that retracting content disappears into the camera housing, never over it.
private struct NotchWing<Content: View>: View {
    let towardCenter: CGFloat
    let content: Content
    @Environment(\.notchWingProgress) private var progress

    init(towardCenter: CGFloat, @ViewBuilder content: () -> Content) {
        self.towardCenter = towardCenter
        self.content = content()
    }

    var body: some View {
        // Trail the shell by at most 5.6 pt. Keep the curve continuous through
        // overshoot, so text does not abruptly freeze when the shell first reaches 1.
        let travel = max(0, progress)
        let contentTravel = travel - 0.035 * sin(.pi * travel)
        content.padding(towardCenter > 0 ? .trailing : .leading, 8)
            .frame(width: NotchGlanceLayout.wingWidth, alignment: towardCenter > 0 ? .trailing : .leading)
            .offset(x: towardCenter * NotchGlanceLayout.wingWidth * (1 - contentTravel))
            .clipShape(NotchWingClip(towardCenter: towardCenter))
    }
}

/// Keep the camera boundary strict while allowing the outer edge to breathe.
/// The enclosing silhouette still clips the complete island to its current size.
private struct NotchWingClip: Shape {
    let towardCenter: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX - (towardCenter > 0 ? 16 : 0), y: rect.minY,
                    width: rect.width + 16, height: rect.height))
    }
}

/// Connect the screen bezel to each side with a short concave shoulder.
struct NotchSilhouette: Shape {
    static let shoulder: CGFloat = 3
    var bottomRadius: CGFloat
    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let shoulder = min(Self.shoulder, rect.height / 2, rect.width / 4)
        let left = rect.minX + shoulder
        let right = rect.maxX - shoulder
        let radius = min(bottomRadius, rect.height - shoulder, (right - left) / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: left, y: rect.minY + shoulder),
                          control: CGPoint(x: left, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: left, y: rect.maxY),
                    tangent2End: CGPoint(x: right, y: rect.maxY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: right, y: rect.maxY),
                    tangent2End: CGPoint(x: right, y: rect.minY + shoulder), radius: radius)
        path.addLine(to: CGPoint(x: right, y: rect.minY + shoulder))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                          control: CGPoint(x: right, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// Explicit hit areas and hover feedback keep window actions discoverable on black.
private struct NotchToolbarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        NotchToolbarButtonBody(configuration: configuration)
    }
}

@MainActor
private final class NotchToolbarInteraction: ObservableObject {
    @Published var hovering = false
}

private struct NotchToolbarButtonBody: View {
    let configuration: ButtonStyle.Configuration
    @StateObject private var interaction = NotchToolbarInteraction()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        configuration.label
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.55 : 0.85))
            .background(.white.opacity(configuration.isPressed ? 0.14 : interaction.hovering ? 0.1 : 0.045), in: RoundedRectangle(cornerRadius: 8))
            .scaleEffect(reduceMotion ? 1 : configuration.isPressed ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: interaction.hovering)
            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.9), value: configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .onHover { interaction.hovering = $0 }
    }
}
