// Modified in this fork on 2026-10-29; see README.md for the customization summary.
import Cocoa
import Combine
import CodexTrafficLightCore

@MainActor
protocol StatusBarControllerDelegate: AnyObject {
    func statusBarDidRequestClear()
    func statusBarDidRequestQuit()
}

@MainActor
final class StatusBarController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: 24)
    private let mark = CloudStatusMark()
    private let usage: UsagePanelModel
    private let preferences: PanelPreferences
    private var subscriptions = Set<AnyCancellable>()
    private var notch: NotchUsageController?
    private var panel: UsagePanelWindow?
    private let interaction = PanelInteraction()
    private lazy var hoverTrigger = HoverPanelTrigger { [weak self] in
        guard let self, let button = self.item.button, let window = button.window else { return }
        let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
        guard rect.contains(NSEvent.mouseLocation), NSEvent.pressedMouseButtons & 1 == 0 else { return }
        if self.interaction.hover() == .open { self.showPanel() }
    }
    weak var delegate: StatusBarControllerDelegate?
    private var state: LightState = .idle
    private var appearanceState: LightState?
    private var completedSinceLastRun = false

    init(preferences: PanelPreferences, usage: UsagePanelModel? = nil) {
        self.preferences = preferences
        self.usage = usage ?? UsagePanelModel()
        super.init()
        if let button = item.button {
            button.title = ""
            button.image = nil
            button.wantsLayer = true
            button.setAccessibilityLabel("用量助手")
            mark.frame = button.bounds
            mark.autoresizingMask = [.width, .height]
            button.addSubview(mark)
        }
        updateStatusAppearance()
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        // Handle the press before a hover timer can fire during a held click.
        item.button?.sendAction(on: .leftMouseDown)
        mark.onHoverChanged = { [weak self] inside in
            guard let self else { return }
            if self.panel == nil { self.hoverTrigger.pointerChanged(isInside: inside) }
            else { self.hoverTrigger.cancel() }
        }

        notch = NotchUsageController(usage: self.usage, preferences: preferences,
            clear: { [weak self] in self?.clear() }, quit: { [weak self] in self?.quit() })
        notch?.availabilityChanged = { [weak self] visible in
            self?.item.isVisible = !visible
        }
        preferences.$displayMode.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.updateDisplayMode()
        }.store(in: &subscriptions)
        preferences.$trackCodexActivity.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.updateStatusAppearance()
        }.store(in: &subscriptions)
        updateDisplayMode()
    }

    private func updateDisplayMode() {
        hoverTrigger.cancel()
        panel?.close()
        interaction.dismiss()
        notch?.setEnabled(preferences.displayMode == .notch)
        item.isVisible = !(notch?.isVisible ?? false)
    }

    func apply(state: LightState) {
        let changed = self.state != state
        self.state = state
        if state == .done { completedSinceLastRun = true }
        if state == .working || state == .waiting { completedSinceLastRun = false }
        if changed || appearanceState == nil { updateStatusAppearance() }
        updateAccessibility()
    }

    func presentEntry() {
        if notch?.isVisible == true { notch?.expand(); return }
        if let panel {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        } else {
            _ = interaction.click()
            showPanel()
        }
    }

    @objc private func togglePanel() {
        hoverTrigger.cancel()
        switch interaction.click() {
        case .open: showPanel()
        case .keepOpen: break
        case .close: panel?.close()
        }
    }

    private func showPanel() {
        guard panel == nil, let button = item.button else { return }
        let panel = UsagePanelWindow(model: usage, preferences: preferences,
            clear: { [weak self] in self?.clear() }, quit: { [weak self] in self?.quit() })
        panel.onDismiss = { [weak self] in
            self?.hoverTrigger.cancel()
            self?.panel = nil
            self?.interaction.dismiss()
        }
        self.panel = panel
        panel.present(from: button)
        usage.refresh()
    }

    @objc private func clear() { delegate?.statusBarDidRequestClear() }
    @objc private func quit() { delegate?.statusBarDidRequestQuit() }

    private func updateStatusAppearance() {
        appearanceState = state
        let displayState: LightState = preferences.trackCodexActivity
            ? (state == .idle && completedSinceLastRun ? .done : state) : .idle
        mark.apply(state: displayState)
        usage.state = displayState
        updateAccessibility()
    }

    private func updateAccessibility() {
        item.button?.toolTip = preferences.trackCodexActivity
            ? "用量助手 · Codex 任务：\(state.label)" : "用量助手 · Codex、Muse 与 VPN 用量"
        item.button?.setAccessibilityValue(preferences.trackCodexActivity ? state.label : "用量监测")
    }
}

/// Neutral usage bars. Only the Codex task badge animates.
@MainActor
private final class CloudStatusMark: NSView {
    var onHoverChanged: ((Bool) -> Void)?
    private var hoverTrackingArea: NSTrackingArea?
    private let badge = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setAccessibilityElement(false)
        layer?.addSublayer(badge)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { onHoverChanged?(true) }
    override func mouseExited(with event: NSEvent) { onHoverChanged?(false) }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        badge.frame = bounds
        badge.path = CGPath(ellipseIn: CGRect(x: 20.0, y: bounds.midY + 5.0, width: 3.5, height: 3.5), transform: nil)
        CATransaction.commit()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.setFill()
        let base = bounds.midY - 7
        for (x, height) in [(4.0, 7.5), (9.5, 14.0), (15.0, 10.5)] {
            NSBezierPath(roundedRect: NSRect(x: x, y: base, width: 3, height: height), xRadius: 1, yRadius: 1).fill()
        }
    }

    func apply(state: LightState) {
        let color: NSColor
        switch state {
        case .working: color = NSColor(calibratedRed: 82/255, green: 210/255, blue: 115/255, alpha: 1)
        case .waiting: color = NSColor(calibratedRed: 243/255, green: 66/255, blue: 59/255, alpha: 1)
        case .done: color = NSColor(calibratedRed: 180/255, green: 108/255, blue: 255/255, alpha: 1)
        case .idle, .quit: color = .clear
        }
        badge.removeAnimation(forKey: "breathing")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        badge.fillColor = color.cgColor
        badge.opacity = 1
        badge.isHidden = state == .idle || state == .quit
        CATransaction.commit()
        if state == .working || state == .waiting {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1.0
            pulse.toValue = 0.4
            pulse.duration = 1.65
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            badge.add(pulse, forKey: "breathing")
        }
        needsLayout = true
    }
}
