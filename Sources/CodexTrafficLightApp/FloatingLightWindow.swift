import Cocoa
import CodexTrafficLightCore

@MainActor
final class FloatingLightWindow {
    let window: NSWindow
    let view: TrafficLightView
    private let exportButton = NSButton()

    init() {
        let layout = TrafficLightLayout.default
        let size = NSSize(width: layout.windowSize.x, height: layout.windowSize.y)
        view = TrafficLightView(frame: NSRect(origin: .zero, size: size))
        window = NSWindow(
            contentRect: NSRect(x: 1280, y: 450, width: size.width, height: size.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.hasShadow = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = view

        exportButton.frame = NSRect(x: size.width - 62, y: size.height - 58, width: 28, height: 24)
        exportButton.bezelStyle = .texturedRounded
        exportButton.isBordered = false
        exportButton.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: "导出当前界面")
        exportButton.imagePosition = .imageOnly
        exportButton.contentTintColor = NSColor.white.withAlphaComponent(0.72)
        exportButton.toolTip = "导出当前界面为 PNG"
        exportButton.target = self
        exportButton.action = #selector(exportCurrentView)
        view.addSubview(exportButton)

        view.onDrag = { [weak window] delta in
            guard let window else { return }
            var frame = window.frame
            frame.origin.x += delta.x
            frame.origin.y += delta.y
            window.setFrameOrigin(frame.origin)
        }
        view.onToggleVisibility = { [weak window] in
            window?.orderOut(nil)
        }
    }

    func apply(state: LightState, quota: QuotaSnapshot?, show: Bool) {
        view.state = state
        view.quota = quota
        if show {
            window.makeKeyAndOrderFront(nil)
        }
    }

    func hide() {
        window.orderOut(nil)
    }

    func toggle() {
        if window.isVisible {
            hide()
        } else {
            window.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func exportCurrentView() {
        let bounds = view.bounds
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        view.cacheDisplay(in: bounds, to: bitmap)
        guard let pngData = bitmap.representation(using: .png, properties: [:]) else { return }

        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "Codex-Pulse-\(Self.fileTimestamp()).png"
        panel.allowedContentTypes = [.png]
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            try? pngData.write(to: url, options: .atomic)
        }
    }

    private static func fileTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
