import Cocoa
import SwiftUI
import Combine

/// One system-material surface. Created only on demand and disposed on dismissal.
@MainActor
final class UsagePanelWindow: NSPanel, NSWindowDelegate {
    var onDismiss: (() -> Void)?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var anchorRect = NSRect.zero
    private var dismissed = false
    private var host: NSViewController?
    private let preferences: PanelPreferences
    private let navigation = PanelNavigation()
    private let model: UsagePanelModel
    private let refreshOwner = UUID()
    private var appearanceSubscription: AnyCancellable?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(model: UsagePanelModel, preferences: PanelPreferences? = nil, clear: @escaping () -> Void, quit: @escaping () -> Void) {
        self.model = model
        let preferences = preferences ?? PanelPreferences()
        self.preferences = preferences
        let controller = NSHostingController(rootView: UsagePanel(model: model, clear: clear, quit: quit,
            preferences: preferences, navigation: navigation))
        let size = controller.view.fittingSize
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        host = controller
        // A nil appearance inherits the system, including changes while open.
        appearance = preferences.appearance.native
        appearanceSubscription = preferences.$appearance.sink { [weak self] mode in
            MainActor.assumeIsolated { self?.appearance = mode.native }
        }
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        // The window server otherwise adds a rectangular shadow behind the glass silhouette.
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary]
        delegate = self
        controller.view.frame = NSRect(origin: .zero, size: size)
        controller.view.autoresizingMask = [.width, .height]
        controller.view.wantsLayer = true
        controller.view.layer?.backgroundColor = NSColor.clear.cgColor
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: size))
            glass.style = .regular
            glass.cornerRadius = 22
            glass.wantsLayer = true
            glass.layer?.cornerRadius = 22
            glass.layer?.cornerCurve = .continuous
            glass.layer?.masksToBounds = true
            glass.contentView = controller.view
            contentView = glass
        } else {
            let material = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
            material.material = .popover
            material.blendingMode = .behindWindow
            material.state = .active
            material.wantsLayer = true
            material.layer?.cornerRadius = 22
            material.layer?.cornerCurve = .continuous
            material.layer?.masksToBounds = true
            material.addSubview(controller.view)
            contentView = material
        }
    }

    func present(from button: NSStatusBarButton) {
        guard let window = button.window else { return }
        anchorRect = window.convertToScreen(button.convert(button.bounds, to: nil))
        let available = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        setFrameOrigin(Self.origin(anchor: anchorRect, size: frame.size, available: available))
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        model.setPanelVisible(true, owner: refreshOwner)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                guard let self else { return false }
                if event.type == .keyDown {
                    if event.keyCode == 53 {
                        if !self.navigation.escape() { self.close() }
                        return true
                    }
                } else if event.window !== self && !self.anchorRect.contains(NSEvent.mouseLocation) {
                    self.close()
                }
                return false
            }
            return handled ? nil : event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.anchorRect.contains(NSEvent.mouseLocation) else { return }
                self.close()
            }
        }
    }

    static func origin(anchor: NSRect, size: NSSize, available: NSRect) -> NSPoint {
        let x = min(max(anchor.midX - size.width / 2, available.minX + 8), available.maxX - size.width - 8)
        let y = max(available.minY + 8, min(anchor.minY - size.height - 7, available.maxY - size.height - 7))
        return NSPoint(x: x, y: y)
    }

    func windowDidResignKey(_ notification: Notification) {
        // Status-item focus changes can arrive after the originating mouse event.
        // The status button owns dismissal while the pointer is on its anchor.
        if anchorRect.contains(NSEvent.mouseLocation) { return }
        close()
    }

    override func close() {
        guard !dismissed else { return }
        dismissed = true
        model.setPanelVisible(false, owner: refreshOwner)
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil; globalMonitor = nil
        delegate = nil
        super.close()
        contentView = nil
        host = nil
        appearanceSubscription = nil
        let completion = onDismiss
        onDismiss = nil
        completion?()
    }
}
