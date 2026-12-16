import Foundation

/// A single cancellable delay; passing across the icon never starts a query.
@MainActor
final class HoverPanelTrigger {
    private var timer: Timer?
    private let delay: TimeInterval
    private let open: () -> Void

    init(delay: TimeInterval = 0.35, open: @escaping () -> Void) {
        self.delay = delay
        self.open = open
    }

    func pointerChanged(isInside: Bool) {
        cancel()
        guard isInside else { return }
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.cancel()
                self.open()
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
    }
}

/// A click adopts a hover-opened panel before it can toggle it closed.
@MainActor
final class PanelInteraction {
    enum Action: Equatable { case open, keepOpen, close }
    private enum Presentation { case hover, click }
    private var presentation: Presentation?

    func hover() -> Action {
        guard presentation == nil else { return .keepOpen }
        presentation = .hover
        return .open
    }

    func click() -> Action {
        switch presentation {
        case nil: presentation = .click; return .open
        case .hover: presentation = .click; return .keepOpen
        case .click: presentation = nil; return .close
        }
    }

    func dismiss() { presentation = nil }
}
