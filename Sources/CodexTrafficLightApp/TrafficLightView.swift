import Cocoa
import CodexTrafficLightCore

final class TrafficLightView: NSView {
    private let layout = TrafficLightLayout.default
    var state: LightState = .idle { didSet { needsDisplay = true } }
    var quota: QuotaSnapshot? { didSet { needsDisplay = true } }
    var latestReset: ResetUpdate? { didSet { needsDisplay = true } }
    var blinkOn = true { didSet { needsDisplay = true } }
    var waitingAlertActive = false { didSet { needsDisplay = true } }
    var onDrag: ((NSPoint) -> Void)?
    var onToggleVisibility: (() -> Void)?
    private var dragStart: NSPoint?
    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill(); dirtyRect.fill()
        drawRoundedGradient(layout.bodyRect.nsRect, radius: 24, top: NSColor(hex: "#363b41"), bottom: NSColor(hex: "#171a1e"), stroke: NSColor.white.withAlphaComponent(0.18), width: 1)
        drawHeader()
        drawLights()
        drawQuota()
        drawLatestReset()
    }

    private func drawHeader() {
        let title: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 19, weight: .semibold), .foregroundColor: NSColor.white.withAlphaComponent(0.92)]
        let name = "Codex Pulse"
        let titleSize = name.size(withAttributes: title)
        name.draw(at: NSPoint(x: bounds.midX - titleSize.width / 2, y: bounds.height - 48), withAttributes: title)
        let quote = aiQuotes[0]
        let quoteAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor(hex: "#f2c46d")]
        let quoteSize = quote.size(withAttributes: quoteAttrs)
        quote.draw(at: NSPoint(x: bounds.midX - quoteSize.width / 2, y: bounds.height - 80), withAttributes: quoteAttrs)
        let line = NSBezierPath(); line.move(to: NSPoint(x: 28, y: bounds.height - 96)); line.line(to: NSPoint(x: bounds.width - 28, y: bounds.height - 96)); NSColor.white.withAlphaComponent(0.10).setStroke(); line.stroke()
    }

    private let aiQuotes = ["AI 改变的不是答案，而是获得答案的方式。"]

    private func drawLights() {
        let signalPanel = NSRect(x: 28, y: 425, width: bounds.width - 56, height: 160)
        drawPanel(signalPanel, fill: NSColor(hex: "#12161b").withAlphaComponent(0.82), stroke: NSColor.white.withAlphaComponent(0.13))
        let inner = signalPanel.insetBy(dx: 10, dy: 10)
        drawPanel(inner, fill: NSColor.white.withAlphaComponent(0.025), stroke: NSColor.white.withAlphaComponent(0.06))
        for light in TrafficLightSlot.allCases { drawLens(center: layout.center(for: light).nsPoint, light: light, active: isVisible(light)) }
    }

    private func drawQuota() {
        let panel = NSRect(x: 28, y: 255, width: bounds.width - 56, height: 135)
        drawPanel(panel, fill: NSColor.white.withAlphaComponent(0.055), stroke: NSColor.white.withAlphaComponent(0.11))
        let label: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.56)]
        "本周余额".draw(at: NSPoint(x: 48, y: 365), withAttributes: label)
        let center = NSPoint(x: 104, y: 310); let radius: CGFloat = 35
        let track = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)); track.lineWidth = 7; NSColor.white.withAlphaComponent(0.14).setStroke(); track.stroke()
        if let percent = quota?.weeklyRemainingPercent { let progress = NSBezierPath(); progress.lineWidth = 7; progress.lineCapStyle = .round; progress.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - CGFloat(percent) * 3.6, clockwise: true); NSColor(hex: "#8bd96b").setStroke(); progress.stroke() }
        let value = quota.map { "\($0.weeklyRemainingPercent)%" } ?? "--"; let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .bold), .foregroundColor: NSColor.white.withAlphaComponent(quota == nil ? 0.45 : 0.92)]; let size = value.size(withAttributes: attrs); value.draw(at: NSPoint(x: center.x - size.width / 2, y: center.y - size.height / 2 + 1), withAttributes: attrs)
        let reset = resetText(for: quota?.weeklyResetAt); reset.draw(at: NSPoint(x: 164, y: 325), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.72)])
        "Codex 实时额度".draw(at: NSPoint(x: 164, y: 300), withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.white.withAlphaComponent(0.38)])
    }

    private func drawLatestReset() {
        let panel = NSRect(x: 28, y: 32, width: bounds.width - 56, height: 205)
        drawPanel(panel, fill: NSColor.white.withAlphaComponent(0.045), stroke: NSColor.white.withAlphaComponent(0.11))
        "Tibo 最新动态".draw(at: NSPoint(x: 48, y: 218), withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white.withAlphaComponent(0.74)])
        guard let update = latestReset else { "正在获取最新动态…".draw(at: NSPoint(x: 48, y: 165), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.white.withAlphaComponent(0.45)]); return }
        let time = "\(update.relativeTime) · \(dateText(update.date))"; time.draw(at: NSPoint(x: 48, y: 194), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor(hex: "#ffd441")])
        let english = NSRect(x: 48, y: 126, width: bounds.width - 96, height: 50); update.text.draw(in: english, withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.white.withAlphaComponent(0.80)])
        let chinese = NSRect(x: 48, y: 68, width: bounds.width - 96, height: 46); update.chineseText.draw(in: chinese, withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor(hex: "#f2c46d")])
    }

    private func activeLight() -> TrafficLightSlot? { switch state { case .waiting: return .red; case .working: return .yellow; case .done: return .green; case .idle, .quit: return nil } }
    private func isVisible(_ light: TrafficLightSlot) -> Bool { guard activeLight() == light else { return false }; return state == .waiting && waitingAlertActive ? blinkOn : true }
    private func color(for light: TrafficLightSlot) -> NSColor { switch light { case .red: return NSColor(hex: "#f3423b"); case .yellow: return NSColor(hex: "#ffd441"); case .green: return NSColor(hex: "#55d34d") } }
    private func drawLens(center: NSPoint, light: TrafficLightSlot, active: Bool) {
        let base = color(for: light)
        let well = NSBezierPath(ovalIn: NSRect(x: center.x - 43, y: center.y - 43, width: 86, height: 86))
        NSColor.black.withAlphaComponent(0.38).setFill(); well.fill()
        base.withAlphaComponent(active ? 0.22 : 0.035).setFill(); NSBezierPath(ovalIn: NSRect(x: center.x - 46, y: center.y - 46, width: 92, height: 92)).fill()
        let bulb = NSBezierPath(ovalIn: NSRect(x: center.x - 31, y: center.y - 31, width: 62, height: 62))
        base.withAlphaComponent(active ? 0.96 : 0.14).setFill(); bulb.fill()
        base.withAlphaComponent(active ? 0.72 : 0.12).setStroke(); bulb.lineWidth = 3; bulb.stroke()
        NSColor.white.withAlphaComponent(active ? 0.20 : 0.05).setStroke(); let inner = NSBezierPath(ovalIn: NSRect(x: center.x - 24, y: center.y - 24, width: 48, height: 48)); inner.lineWidth = 1; inner.stroke()
        NSColor.white.withAlphaComponent(active ? 0.20 : 0.05).setFill(); NSBezierPath(ovalIn: NSRect(x: center.x - 14, y: center.y + 16, width: 28, height: 7)).fill()
    }
    private func drawPanel(_ rect: NSRect, fill: NSColor, stroke: NSColor) { let path = NSBezierPath(roundedRect: rect, xRadius: 15, yRadius: 15); fill.setFill(); path.fill(); stroke.setStroke(); path.lineWidth = 1; path.stroke() }
    private func drawRoundedGradient(_ rect: NSRect, radius: CGFloat, top: NSColor, bottom: NSColor, stroke: NSColor, width: CGFloat) { let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius); NSGraphicsContext.saveGraphicsState(); path.addClip(); NSGradient(starting: bottom, ending: top)?.draw(in: rect, angle: 90); NSGraphicsContext.restoreGraphicsState(); stroke.setStroke(); path.lineWidth = width; path.stroke() }
    private func resetText(for date: Date?) -> String { guard let date else { return "下次重置 --" }; let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = Calendar.current.isDateInToday(date) ? "下次重置 HH:mm" : "下次重置 MM-dd HH:mm"; return f.string(from: date) }
    private func dateText(_ date: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MMM d, HH:mm"; return f.string(from: date) }
    override func mouseDown(with event: NSEvent) { if event.clickCount == 2 { onToggleVisibility?(); return }; dragStart = event.locationInWindow; let p = convert(event.locationInWindow, from: nil); if p.y >= 32 && p.y <= 214, let link = latestReset?.link { NSWorkspace.shared.open(link) } }
    override func mouseDragged(with event: NSEvent) { guard let dragStart else { return }; let current = event.locationInWindow; onDrag?(NSPoint(x: current.x - dragStart.x, y: current.y - dragStart.y)) }
}
private extension TrafficLightPoint { var nsPoint: NSPoint { NSPoint(x: x, y: y) } }
private extension TrafficLightRect { var nsRect: NSRect { NSRect(x: x, y: y, width: width, height: height) } }
extension NSColor { convenience init(hex: String) { let raw = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")); var value: UInt64 = 0; Scanner(string: raw).scanHexInt64(&value); self.init(calibratedRed: CGFloat((value >> 16) & 0xff) / 255, green: CGFloat((value >> 8) & 0xff) / 255, blue: CGFloat(value & 0xff) / 255, alpha: 1) } }
