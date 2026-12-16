import Cocoa
import WebKit
import CodexTrafficLightCore

@main struct DisplayModeRuntime {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let suite = "pulse-display-mode-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = PanelPreferences(defaults: defaults)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let script = root.appendingPathComponent("codex")
        try """
        #!/usr/bin/python3
        import sys,json
        for line in sys.stdin:
            q=json.loads(line)
            if q.get('id')==1: print(json.dumps({'id':1,'result':{}}),flush=True)
            if q.get('id')==2: print(json.dumps({'id':2,'result':{'rateLimits':{'primary':{'usedPercent':32,'windowDurationMins':300}}}}),flush=True)
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        setenv("CODEX_TRAFFIC_LIGHT_CODEX_BIN", script.path, 1)
        let model = UsagePanelModel(muse: MuseAccount(store: .nonPersistent()), vpn: VPNUsageModel(load: { throw VPNSubscriptionError.missingClient }))
        let controller = StatusBarController(preferences: prefs, usage: model)
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
        func visible() -> [NSWindow] { app.windows.filter { $0.isVisible && $0 is NSPanel } }
        precondition(visible().isEmpty)
        controller.presentEntry(); settle()
        precondition(visible().count == 1 && visible()[0].frame.size == NSSize(width: 390, height: 600))
        for _ in 0..<4 {
            prefs.displayMode = .notch; settle()
            let hasNotch = NSScreen.screens.contains { $0.safeAreaInsets.top > 0 }
            precondition(visible().count == (hasNotch ? 1 : 0), "duplicate or missing entry after switching to notch")
            controller.presentEntry(); settle()
            precondition(visible().count == 1)
            prefs.displayMode = .menuBar; settle()
            precondition(visible().isEmpty, "notch window remained after switching to menu bar")
            controller.presentEntry(); settle()
            precondition(visible().count == 1 && visible()[0].frame.size == NSSize(width: 390, height: 600))
        }
        precondition(model.snapshot?.fiveHour?.remaining == 68)
        print("PASS actual menu/notch window switching 4x, single entry, conventional panel restoration, shared fixture quota cache; no live queries")
        for window in visible() { window.close() }
        let phase = NotchPresentation()
        var pointer = NSPoint(x: -10000, y: -10000)
        let notch = NotchUsageController(usage: model, preferences: prefs, clear: {}, quit: {},
            presentation: phase, pointerLocation: { pointer })
        notch.setEnabled(true)
        if let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }),
           let geometry = NotchGeometry.detect(frame: screen.frame, topInset: screen.safeAreaInsets.top,
                left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea) {
            for expected in [1, 2, 0] {
                let deadline = Date().addingTimeInterval(9)
                while phase.residentIndex != expected && Date() < deadline {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                }
                precondition(phase.residentIndex == expected, "resident carousel missed a service")
            }
            print("PASS resident Codex → Muse → VPN → Codex on the actual 8-second timer")
            prefs.notchAlwaysVisible = false
            precondition(!PanelPreferences(defaults: defaults).notchAlwaysVisible)
            precondition(phase.width == geometry.rect.width && !phase.alwaysVisible)
            notch.expand()
            phase.showingSettings = true
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
            precondition(phase.showingSettings && phase.phase == .expanded, "display notification reset the notch")
            notch.dismiss()
            notch.pointerChanged()
            pointer = NSPoint(x: geometry.rect.midX, y: geometry.rect.midY)
            notch.pointerChanged()
            RunLoop.main.run(until: Date().addingTimeInterval(0.12))
            precondition(phase.phase == .compact)
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            precondition(phase.phase == .peek, "stationary pointer must expand without polling")
            pointer.y -= 200; notch.pointerChanged()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            precondition(phase.phase == .peek)
            pointer.y += 200; notch.pointerChanged()
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
            precondition(phase.phase == .peek, "reentry must cancel pending collapse")
            pointer.y -= 200; notch.pointerChanged()
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
            precondition(phase.phase == .compact, "stationary outside pointer must collapse")
            pointer.y += 200; notch.pointerChanged()
            notch.setEnabled(false)
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
            precondition(!notch.isVisible && phase.phase == .compact, "disabled mode kept a pending hover")
            print("PASS event-driven stationary hover, boundary hysteresis, reentry cancellation and disabling pending delay; no polling")
        }
        notch.setEnabled(false)
    }
}
