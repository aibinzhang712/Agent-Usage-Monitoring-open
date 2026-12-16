// swiftc -parse-as-library Sources/CodexTrafficLightApp/HoverPanelTrigger.swift Tests/status_bar_hover.swift -o /tmp/pulse-hover-check
import Foundation

@main
struct HoverPanelChecks {
    @MainActor static func main() {
        var openings = 0
        let trigger = HoverPanelTrigger { openings += 1 }
        func wait(_ seconds: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }
        trigger.pointerChanged(isInside: true)
        wait(0.18)
        precondition(openings == 0, "passing the icon must not open immediately")
        trigger.pointerChanged(isInside: false)
        wait(0.23)
        precondition(openings == 0, "leaving before the delay must cancel")

        trigger.pointerChanged(isInside: true)
        wait(0.4)
        precondition(openings == 1, "settled hover must open once")
        wait(0.4)
        precondition(openings == 1, "hover must not repeat while stationary")

        trigger.pointerChanged(isInside: true)
        trigger.cancel()
        wait(0.4)
        precondition(openings == 1, "click or dismissal must cancel pending hover")

        trigger.pointerChanged(isInside: true)
        wait(0.18)
        trigger.pointerChanged(isInside: false)
        trigger.pointerChanged(isInside: true)
        wait(0.18)
        precondition(openings == 1, "reentry must restart the full delay")
        wait(0.22)
        precondition(openings == 2, "fresh hover after cancellation must still work")
        let interaction = PanelInteraction()
        precondition(interaction.hover() == .open)
        precondition(interaction.click() == .keepOpen, "click must adopt a hover-opened panel")
        precondition(interaction.click() == .close, "the next click must close the adopted panel")
        precondition(interaction.click() == .open, "direct click must open")
        precondition(interaction.hover() == .keepOpen, "hover cannot alter a clicked panel")
        precondition(interaction.click() == .close)
        precondition(interaction.hover() == .open)
        interaction.dismiss()
        precondition(interaction.click() == .open, "outside dismissal must reset the click state")
        interaction.dismiss()
        print("PASS hover-then-click adoption, repeated click toggle, direct click, outside-dismiss reset")
        print("PASS 350ms delay, leave cancellation, one-shot opening, click cancellation, reentry")
    }
}
