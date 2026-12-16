// Compile with UsagePanel.swift and the built core library. No live account is queried.
import Cocoa
import WebKit
import CodexTrafficLightCore

@main
struct UsagePanelModelChecks {
    @MainActor static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("pulse-panel-check-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let script = root.appendingPathComponent("codex")
        let count = root.appendingPathComponent("count")
        let fail = root.appendingPathComponent("fail")
        try """
        #!/usr/bin/python3
        import sys,json,os
        count=\(String(reflecting: count.path))
        open(count,'a').write('1\\n')
        if os.path.exists(\(String(reflecting: fail.path))):sys.exit(1)
        for line in sys.stdin:
            q=json.loads(line)
            if q.get('id')==1:print(json.dumps({'id':1,'result':{}}),flush=True)
            if q.get('id')==2:
                print(json.dumps({'id':2,'result':{'rateLimits':{'limitId':'codex','primary':{'usedPercent':23,'windowDurationMins':300},'secondary':{'usedPercent':41,'windowDurationMins':10080}}}}),flush=True)
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        setenv("CODEX_TRAFFIC_LIGHT_CODEX_BIN", script.path, 1)
        let model = UsagePanelModel(muse: MuseAccount(store: .nonPersistent()), vpn: VPNUsageModel(load: { throw VPNSubscriptionError.missingClient }))
        func wait() {
            let deadline = Date().addingTimeInterval(5)
            while model.loading && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
            precondition(!model.loading, "refresh did not finish")
        }
        func attempts() -> Int { (try! String(contentsOf: count, encoding: .utf8)).split(separator: "\n").count }
        model.refresh()
        model.refresh(force: true)
        wait()
        precondition(model.snapshot?.fiveHour?.remaining == 77)
        precondition(attempts() == 1, "concurrent request was not suppressed")
        model.refresh()
        precondition(!model.loading)
        precondition(attempts() == 1, "cache did not suppress query")
        model.refresh(force: true)
        wait()
        precondition(attempts() == 2, "manual refresh did not bypass cache")
        let saved = model.snapshot
        try Data().write(to: fail)
        model.refresh(force: true)
        wait()
        precondition(model.error != nil && model.snapshot == saved, "failed refresh destroyed last snapshot")
        precondition(attempts() == 3)
        try FileManager.default.removeItem(at: fail)
        model.refresh()
        precondition(attempts() == 3, "reopening during backoff must not retry")
        model.refresh(force: true)
        wait()
        precondition(attempts() == 4 && model.error == nil, "manual refresh must bypass ordinary backoff")
        print("PASS in-flight deduplication, 60s cache, manual refresh, failure retention")
        _ = NSApplication.shared
        var dismissals = 0
        var window: UsagePanelWindow? = UsagePanelWindow(model: model, clear: {}, quit: {})
        window?.onDismiss = { dismissals += 1 }
        precondition(window?.isVisible == false, "construction must not show a window")
        precondition(window?.backgroundColor.alphaComponent == 0, "window must use a clear backing")
        if #available(macOS 26.0, *) {
            precondition(window?.contentView is NSGlassEffectView, "must use native single-layer glass")
        }
        window?.close()
        precondition(window?.contentView == nil, "closed panel must release its view tree")
        window?.close()
        precondition(dismissals == 1, "dismissal must be idempotent")
        window = nil
        let screen = NSRect(x: -1440, y: 0, width: 1440, height: 875)
        let size = NSSize(width: 320, height: 320)
        for x in [-1438.0, -700.0, -20.0] {
            let origin = UsagePanelWindow.origin(anchor: NSRect(x: x, y: 875, width: 28, height: 25), size: size, available: screen)
            precondition(screen.insetBy(dx: 7, dy: 7).contains(NSRect(origin: origin, size: size)), "panel must stay on its anchor display")
        }
        print("PASS native glass backing, offscreen teardown, idempotent dismissal, display edge placement")
    }
}
