// Native SwiftUI layout previews with explicit fixtures, never a live account.
import Cocoa
import SwiftUI
import WebKit
import CodexTrafficLightCore

@main struct OverviewRender {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let reset = Int(Date().addingTimeInterval(86400).timeIntervalSince1970)
        let fixture = try MuseUsageSnapshot.parse("1:{\"success\":true,\"subscription\":{\"tier\":{\"name\":\"Maximum\"},\"usage\":{\"percentUsed\":23,\"resetsAt\":\(reset)},\"usageRowValueLabel\":\"23% used (2.3B tokens left)\",\"topupRowValueLabel\":\"0% used (1B tokens left)\"}}")
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for connected in [false, true] {
            let muse = MuseAccount(store: .nonPersistent(), snapshot: connected ? fixture : nil)
            let vpn = VPNUsageModel(load: {
                try VPNSubscriptionProfile.current(from: """
                current: fixture
                items:
                - uid: fixture
                  type: remote
                  name: AI 云边
                  url: https://example.invalid/sub
                """)
            }, probe: { _ in try VPNAllowance.parse(header: "upload=55471411;download=356316762;total=644245094400;expire=1797047232") })
            vpn.refresh()
            while vpn.loading { try await Task.sleep(for: .milliseconds(5)) }
            let model = UsagePanelModel(muse: muse, vpn: vpn)
            model.snapshot = try UsageDisplaySnapshot.parse(Data("{\"rateLimits\":{\"planType\":\"pro\",\"primary\":{\"usedPercent\":35,\"windowDurationMins\":300,\"resetsAt\":\(reset-80000)},\"secondary\":{\"usedPercent\":56,\"windowDurationMins\":10080,\"resetsAt\":\(reset)}}}".utf8))
            for dark in [false, true] {
                let view = UsagePanel(model: model, brandIcon: NSImage(contentsOfFile: "Sources/CodexTrafficLightApp/Resources/AppIcon.icns")!, clear: {}, quit: {})
                    .environment(\.colorScheme, dark ? .dark : .light)
                let host = NSHostingView(rootView: view)
                let window = NSWindow(contentRect: NSRect(x: -2000, y: -2000, width: 390, height: 600),
                    styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = host
                host.frame = NSRect(x: 0, y: 0, width: 390, height: 600)
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(100))
                host.displayIfNeeded()
                guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { fatalError("native render failed") }
                host.cacheDisplay(in: host.bounds, to: bitmap)
                guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("native PNG failed") }
                let name = "overview-\(connected ? "connected" : "signedout")-\(dark ? "dark" : "light").png"
                try png.write(to: directory.appendingPathComponent(name))
                precondition(host.frame.size == NSSize(width: 390, height: 600), "panel dimensions drifted")
                window.contentView = nil
                window.close()
            }
        }
        print("PASS rendered connected/signed-out overview in light/dark; fixtures only")
    }
}
