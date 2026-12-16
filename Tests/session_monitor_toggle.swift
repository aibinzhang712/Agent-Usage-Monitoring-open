import Cocoa
import CodexTrafficLightCore

@main struct MonitorToggleChecks {
    @MainActor static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("pulse-monitor-toggle-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        setenv("CODEX_PULSE_SESSION_ROOT", root.path, 1)
        let file = root.appendingPathComponent("toggle.jsonl")
        func emit(_ type: String) throws {
            let object: [String: Any] = ["timestamp": ISO8601DateFormatter().string(from: Date()), "type": "event_msg", "payload": ["type": type]]
            var data = try JSONSerialization.data(withJSONObject: object); data.append(10)
            if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
            let handle = try FileHandle(forWritingTo: file); try handle.seekToEnd(); try handle.write(contentsOf: data); try handle.close()
        }
        var states: [LightState] = []
        let monitor = SessionLogMonitor { activities in if let activity = activities.first { states.append(activity.state) } }
        func wait(for state: LightState) {
            let deadline = Date().addingTimeInterval(3)
            while states.last != state && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            precondition(states.last == state, "monitor did not resume: \(states)")
        }
        monitor.stop() // Default-off startup must still be restartable.
        try emit("task_started")
        monitor.start(); monitor.start()
        wait(for: .working)
        monitor.stop()
        let count = states.count
        try emit("task_complete")
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        precondition(states.count == count, "disabled monitor still published activity")
        monitor.start()
        wait(for: .done)
        for _ in 0..<4 { monitor.stop(); monitor.start() }
        try emit("task_started")
        wait(for: .working)
        monitor.stop()
        // Cancel a queued/in-flight scan and immediately restart it.
        monitor.start(); monitor.rescan(); monitor.stop(); monitor.start()
        try emit("task_complete")
        wait(for: .done)
        monitor.stop()
        print("PASS default-off startup, stop without callbacks, repeat start/stop, resume after in-flight cancellation")
    }
}
