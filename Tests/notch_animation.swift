// Sample real SwiftUI/AppKit transitions with isolated data, including reversals.
import Cocoa
import SwiftUI
import WebKit
import CodexTrafficLightCore

@main struct NotchAnimationChecks {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suite = "notch-animation-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = PanelPreferences(defaults: defaults)
        let model = UsagePanelModel(muse: MuseAccount(store: .nonPersistent()),
            vpn: VPNUsageModel(load: { throw VPNSubscriptionError.missingClient }))
        let reset = Int(Date().addingTimeInterval(18000).timeIntervalSince1970)
        model.snapshot = try UsageDisplaySnapshot.parse(Data("{\"rateLimits\":{\"primary\":{\"usedPercent\":0,\"windowDurationMins\":300,\"resetsAt\":\(reset)},\"secondary\":{\"usedPercent\":76,\"windowDurationMins\":10080,\"resetsAt\":\(reset+500000)}}}".utf8))
        let presentation = NotchPresentation()
        let navigation = PanelNavigation()
        let view = NotchUsageView(usage: model, muse: model.muse, vpn: model.vpn,
            presentation: presentation, preferences: preferences, navigation: navigation,
            expand: {}, dismiss: {}, clear: {}, quit: {})
            .background(Color(red: 0.16, green: 0.17, blue: 0.22))
        let size = NSSize(width: 740, height: 658)
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -3000, y: -3000), size: size),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        window.orderFront(nil)
        defer { window.contentView = nil; window.close() }
        try await Task.sleep(for: .milliseconds(150))
        var index = 0
        var widths: [Int] = []
        var checkingHoverHeight = true
        func capture() throws {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let y = Int(CGFloat(bitmap.pixelsHigh) / size.height * 19)
            let background = bitmap.colorAt(x: 0, y: y)!.usingColorSpace(.deviceRGB)!
            let shellPixels = (0..<bitmap.pixelsWide).filter { x in
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
                return abs(c.redComponent - background.redComponent) > 0.006
            }
            let scale = CGFloat(bitmap.pixelsWide) / size.width
            if checkingHoverHeight {
                let firstRowBelow = Int(presentation.notchSize.height * scale)
                for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                    let pixel = bitmap.colorAt(x: x, y: firstRowBelow)!.usingColorSpace(.deviceRGB)!
                    precondition(abs(pixel.redComponent - background.redComponent) < 0.006,
                                 "hover drew below the menu bar")
                }
            }
            let cameraLeft = Int((size.width - presentation.notchSize.width) / 2 * scale)
            let cameraRight = Int((size.width + presentation.notchSize.width) / 2 * scale)
            let leftPixels = shellPixels.first.map { max(0, cameraLeft - $0) } ?? 0
            let rightPixels = shellPixels.last.map { max(0, $0 - cameraRight + 1) } ?? 0
            let width = leftPixels + rightPixels
            if abs(leftPixels * 2 - width) > 2 {
                try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent("asymmetry.png"))
            }
            precondition(abs(leftPixels * 2 - width) <= 2,
                         "asymmetric wings at frame \(index): left=\(leftPixels), right=\(width-leftPixels), first=\(shellPixels.first ?? -1), last=\(shellPixels.last ?? -1)")
            if let first = shellPixels.first, let last = shellPixels.last {
                precondition(abs(first + last + 1 - bitmap.pixelsWide) <= 2,
                             "the shell center drifted during the animation")
            }
            // Bright wallpapers must not show through the camera's rounded recesses.
            // Sample inside the sensor bounding box, just above both bottom corners.
            if presentation.phase == .peek, width > Int(NotchGlanceLayout.combinedWingWidth * scale * 0.5) {
                for logicalX in [size.width / 2 - 108, size.width / 2 + 108] {
                    let c = bitmap.colorAt(x: Int(logicalX * scale), y: Int(35 * scale))!
                        .usingColorSpace(.deviceRGB)!
                    precondition(max(c.redComponent, c.greenComponent, c.blueComponent) < 0.02,
                                 "wallpaper leaked at a physical camera corner")
                }
            }
            for screenY in stride(from: 2, to: 36, by: 4) {
                for screenX in stride(from: 262, to: 478, by: 4) {
                    let c = bitmap.colorAt(x: Int(CGFloat(screenX) * scale),
                        y: Int(CGFloat(screenY) * scale))!.usingColorSpace(.deviceRGB)!
                    precondition(max(c.redComponent, c.greenComponent, c.blueComponent) < 0.3,
                                 "content crossed the physical camera exclusion during morph")
                }
            }
            if presentation.phase == .peek, width > Int(NotchGlanceLayout.combinedWingWidth * scale * 0.65) {
                var opaqueGlyph = false
                for py in stride(from: Int(8 * scale), to: Int(35 * scale), by: 2) {
                    for px in stride(from: max(0, shellPixels.first ?? cameraLeft), to: cameraLeft, by: 2) {
                        let c = bitmap.colorAt(x: px, y: py)!.usingColorSpace(.deviceRGB)!
                        if min(c.redComponent, c.greenComponent, c.blueComponent) > 0.95 {
                            opaqueGlyph = true; break
                        }
                    }
                    if opaqueGlyph { break }
                }
                precondition(opaqueGlyph, "moving glyphs faded instead of remaining opaque")
            }
            widths.append(width)
            let name = String(format: "frame-%03d.png", index)
            try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
            index += 1
            precondition(host.frame.size == size, "morph resized the backing canvas")
        }
        func sample(_ change: () -> Void, duration: Double = 0.65) async throws {
            change()
            let start = ProcessInfo.processInfo.systemUptime
            repeat {
                try capture()
                try await Task.sleep(for: .milliseconds(33))
            } while ProcessInfo.processInfo.systemUptime - start < duration
        }
        try capture()
        try await sample({ presentation.phase = .peek }, duration: 1.55)
        let peekEnd = widths.last!
        // The camera exclusion remains transparent; count only the two opaque wings.
        let expectedWings = Int((NotchGlanceLayout.combinedWingWidth - 2 * NotchSilhouette.shoulder) * window.backingScaleFactor)
        precondition(abs(peekEnd - expectedWings) <= 4, "peek did not reach target wing width: \(peekEnd)")
        precondition(widths.max()! <= Int(Double(expectedWings) * 1.12), "opening bounce was excessive")
        precondition(Set(widths.filter { $0 > 20 && $0 < peekEnd - 1 }).count >= 2,
                     "opening snapped instead of producing intermediate silhouette widths: \(widths)")
        checkingHoverHeight = false
        try await sample { presentation.phase = .expanded }
        try await sample { presentation.showingSettings = true }
        try await sample { presentation.showingSettings = false }
        // Reverse a collapse before its spring settles.
        try await sample({ presentation.phase = .peek }, duration: 0.1)
        try await sample { presentation.phase = .expanded }
        try await sample({ presentation.phase = .compact }, duration: 1.6)
        precondition(widths.last == widths.first, "did not return to resident width")
        checkingHoverHeight = true
        // Leave while the wings are still extending: both must retract without flashing back.
        try await sample({ presentation.phase = .peek }, duration: 0.1)
        try await sample({ presentation.phase = .compact }, duration: 1.6)
        precondition(widths.last == widths.first, "cancelled hover left retracting content visible")
        print("PASS \(index) native frames: continuous intermediate widths, settings roundtrip, interrupted reversal, fixed canvas, camera exclusion throughout, symmetric wings and fixed center, cancelled hover entrance, opaque moving glyphs, opaque camera seams, stable resident endpoint")
        print("Opening widths: \(Array(widths.prefix(14)))")
    }
}
