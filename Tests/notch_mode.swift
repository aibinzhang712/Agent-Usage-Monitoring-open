import Cocoa
import SwiftUI
import WebKit
import CodexTrafficLightCore

@main struct NotchModeChecks {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let frame = NSRect(x: 1800, y: -200, width: 1800, height: 1169)
        let g = NotchGeometry.detect(frame: frame, topInset: 38,
            left: NSRect(x: 1800, y: 931, width: 790, height: 38),
            right: NSRect(x: 2810, y: 931, width: 790, height: 38))!
        precondition(g.rect == NSRect(x: 2590, y: 931, width: 220, height: 38), "external display origin was lost")
        precondition(NotchGeometry.detect(frame: frame, topInset: 0, left: nil, right: nil) == nil)
        precondition(NotchGeometry.detect(frame: frame, topInset: 38, left: nil, right: nil) == nil)
        let capsuleRect = CGRect(x: 0, y: 0, width: 540, height: 38)
        let silhouette = NotchSilhouette(bottomRadius: 10).path(in: capsuleRect)
        for x: CGFloat in [2, 538] {
            precondition(silhouette.contains(CGPoint(x: x, y: 0.2)))
            precondition(!silhouette.contains(CGPoint(x: x, y: 19)))
        }
        precondition(silhouette.contains(CGPoint(x: 4, y: 19)))
        precondition(!silhouette.contains(CGPoint(x: 4, y: 37)))
        let backdrop = NotchBackdrop(cameraSize: NSSize(width: 220, height: 38))
        let activeBackdrop = backdrop.path(in: capsuleRect)
        // The bounding box's bottom corners are visible screen pixels on rounded hardware.
        for point in [CGPoint(x: 162, y: 35), CGPoint(x: 378, y: 35)] {
            precondition(activeBackdrop.contains(point), "camera seam background must be opaque")
        }
        precondition(backdrop.path(in: CGRect(x: 0, y: 0, width: 220, height: 38)).isEmpty,
                     "resting camera area must not paint over the desktop")
        let hidden = NotchPresentation()
        precondition(hidden.width == hidden.notchSize.width + 100 && hidden.height == hidden.notchSize.height,
                     "resident wings must stay compact")
        precondition(VPNAllowance.compactGB(595 * (1 << 30) + (1 << 29)) == "595")
        precondition(VPNAllowance.compactGB(128) == "<1")
        hidden.phase = .peek
        precondition(hidden.width > hidden.notchSize.width && hidden.height == hidden.notchSize.height)
        hidden.phase = .expanded
        precondition(hidden.width > hidden.notchSize.width && hidden.height > hidden.notchSize.height)
        var interaction = NotchInteraction()
        interaction.update(inside: true, now: 0)
        interaction.update(inside: true, now: 0.1)
        precondition(interaction.phase == .compact, "crossing the menu must not open the island")
        interaction.update(inside: false, now: 0.12)
        interaction.update(inside: true, now: 0.15)
        interaction.update(inside: true, now: 0.41)
        precondition(interaction.phase == .peek)
        interaction.update(inside: false, now: 0.5)
        interaction.update(inside: true, now: 0.6)
        precondition(interaction.phase == .peek, "small pointer excursions must not flicker")
        interaction.expand()
        interaction.update(inside: false, now: 1)
        precondition(interaction.phase == .expanded, "clicked detail must remain open")
        interaction.dismiss()
        interaction.update(inside: true, now: 2)
        interaction.update(inside: true, now: 3)
        precondition(interaction.phase == .compact, "dismissal must not instantly reopen")
        interaction.update(inside: false, now: 4)
        interaction.update(inside: true, now: 5)
        interaction.update(inside: true, now: 5.3)
        precondition(interaction.phase == .peek)
        interaction.update(inside: false, now: 6)
        interaction.update(inside: false, now: 6.4)
        precondition(interaction.phase == .compact)
        let now = Date()
        let old = NotchReadout.quota(remaining: 68, reset: now.addingTimeInterval(-1), updated: now,
            loading: false, unavailable: "missing", error: false, now: now)
        precondition(old.remaining == nil && old.value == "待刷新" && old.detail.contains("已到重置时间"), "expired quota must never look current")
        let failed = NotchReadout.quota(remaining: 68, reset: nil, updated: now,
            loading: false, unavailable: "missing", error: true, now: now)
        precondition(failed.remaining == 68 && failed.stale)
        let stale = NotchReadout.quota(remaining: 68, reset: nil, updated: now.addingTimeInterval(-901),
            loading: false, unavailable: "missing", error: false, now: now)
        precondition(stale.stale)
        let missing = NotchReadout.quota(remaining: nil, reset: nil, updated: nil,
            loading: false, unavailable: "连接账号", error: false, now: now)
        precondition(missing.value == "—" && missing.remaining == nil)
        print("PASS notch geometry / no-notch fallback, hover hysteresis, click persistence, dismiss/reentry, expired/missing/stale quotas")

        let suite = "notch-preview-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = PanelPreferences(defaults: defaults)
        let reset = Int(now.addingTimeInterval(8280).timeIntervalSince1970)
        let museFixture = try MuseUsageSnapshot.parse("{\"success\":true,\"subscription\":{\"tier\":{\"name\":\"Maximum\"},\"usage\":{\"percentUsed\":58,\"resetsAt\":\(reset)},\"usageRowValueLabel\":\"58% used (1B tokens left)\"}}", now: now.addingTimeInterval(-120))
        let muse = MuseAccount(store: .nonPersistent(), snapshot: museFixture)
        func fixtureVPN() -> VPNUsageModel { VPNUsageModel(load: {
            try VPNSubscriptionProfile.current(from: """
            current: fixture
            items:
            - uid: fixture
              type: remote
              name: Fixture
              url: https://example.invalid/sub
            """)
        }, probe: { _ in try VPNAllowance.parse(header: "upload=0;download=79456894976;total=214748364800;expire=1800000000") }, now: { Date().addingTimeInterval(-240) }) }
        let vpn = fixtureVPN()
        vpn.refresh()
        while vpn.loading { try await Task.sleep(for: .milliseconds(5)) }
        let model = UsagePanelModel(muse: muse, vpn: vpn)
        model.snapshot = try UsageDisplaySnapshot.parse(Data("{\"rateLimits\":{\"primary\":{\"usedPercent\":32,\"windowDurationMins\":300,\"resetsAt\":\(reset)},\"secondary\":{\"usedPercent\":58,\"windowDurationMins\":10080,\"resetsAt\":\(reset+259200)}}}".utf8))
        let directory = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "work/notch-preview")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let selected = CommandLine.arguments.firstIndex(of: "--only").flatMap { index in
            index + 1 < CommandLine.arguments.count ? CommandLine.arguments[index + 1] : nil
        }
        for name in ["compact", "peek", "peek-old", "peek-refreshing", "expanded", "settings", "settings-activity"] where selected == nil || selected == name {
            let p = NotchPresentation()
            let navigation = PanelNavigation()
            let renderMuse = MuseAccount(store: .nonPersistent(), snapshot: museFixture)
            let renderVPN = fixtureVPN()
            renderVPN.refresh()
            while renderVPN.loading { try await Task.sleep(for: .milliseconds(5)) }
            let renderModel = UsagePanelModel(muse: renderMuse, vpn: renderVPN)
            renderModel.snapshot = model.snapshot
            renderModel.error = name == "peek-old" ? "查询失败，保留上次成功数据" : nil
            renderModel.loading = name == "peek-refreshing"
            let renderPreferences = PanelPreferences(defaults: defaults)
            p.phase = name == "compact" ? .compact : name.hasPrefix("peek") ? .peek : .expanded
            p.showingSettings = name.hasPrefix("settings")
            navigation.showingSettings = p.showingSettings
            renderPreferences.trackCodexActivity = name == "settings-activity" || name == "compact"
            if name == "compact" { renderModel.state = .working }
            let view = NotchUsageView(usage: renderModel, muse: renderMuse, vpn: renderVPN, presentation: p,
                preferences: renderPreferences, navigation: navigation, expand: {}, dismiss: {}, clear: {}, quit: {})
                .transaction { $0.disablesAnimations = true }
                .background(Color(red: 0.16, green: 0.17, blue: 0.22))
            let size = NSSize(width: p.width, height: p.height)
            if name.hasPrefix("peek") {
                let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
                renderer.scale = 2
                guard let image = renderer.cgImage else { fatalError("strip render failed") }
                let complete = NSBitmapImageRep(cgImage: image)
                try complete.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name + ".png"))
                continue
            }
            let host = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -2000, y: -2000), size: size),
                styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.frame = NSRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            host.displayIfNeeded()
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { fatalError("render failed") }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            if name == "compact" {
                let y = bitmap.pixelsHigh / 2
                let center = bitmap.colorAt(x: bitmap.pixelsWide / 2, y: y)!.usingColorSpace(.deviceRGB)!
                precondition(center.redComponent < 0.02, "camera area must remain black")

            }
            try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name + ".png"))
            precondition(host.frame.size == size)
            window.contentView = nil; window.close()
        }
        // Render the conventional settings page with both values of the activity switch.
        for enabled in [false, true] {
            preferences.trackCodexActivity = enabled
            let navigation = PanelNavigation()
            navigation.showingSettings = true
            let host = NSHostingView(rootView: UsagePanel(model: model, clear: {}, quit: {}, preferences: preferences, navigation: navigation))
            host.frame = NSRect(x: 0, y: 0, width: 390, height: 600)
            host.layoutSubtreeIfNeeded()
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent("menu-settings-\(enabled).png"))
        }
        print("PASS rendered native compact/peek/detail/settings and both activity switch states; fixtures only")
    }
}
