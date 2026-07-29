import Foundation

public struct CodexSessionActivity: Equatable, Sendable {
    public let fileURL: URL
    public let timestamp: Date
    public let state: LightState

    public init(fileURL: URL, timestamp: Date, state: LightState) {
        self.fileURL = fileURL
        self.timestamp = timestamp
        self.state = state
    }
}

/// Derives activity from the desktop app's JSONL session transcript when hooks are unavailable.
public enum CodexSessionActivityReader {
    private static let directories = [
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/archived_sessions")
    ]

    public static func read(now: Date = Date()) -> CodexSessionActivity? {
        let iso8601 = ISO8601DateFormatter()
        iso8601.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let files = directories.flatMap { sessionFiles(in: $0) }
        .filter { $0.pathExtension == "jsonl" }
        .sorted {
            let lhs = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rhs = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lhs > rhs
        }
        .prefix(12)

        var latest: CodexSessionActivity?
        for file in files {
            guard let lines = tailLines(file, count: 40) else { continue }
            for line in lines {
                guard let data = line.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let timestampText = object["timestamp"] as? String,
                      let timestamp = iso8601.date(from: timestampText),
                      now.timeIntervalSince(timestamp) < 900 else { continue }

                guard let state = state(for: object) else { continue }
                let activity = CodexSessionActivity(fileURL: file, timestamp: timestamp, state: state)
                if latest == nil || activity.timestamp > latest!.timestamp {
                    latest = activity
                }
            }
        }
        return latest
    }

    private static func sessionFiles(in directory: URL, depth: Int = 0) -> [URL] {
        guard depth <= 4,
              let children = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else { return [] }
        return children.flatMap { child in
            if child.pathExtension == "jsonl" { return [child] }
            guard (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return [] }
            return sessionFiles(in: child, depth: depth + 1)
        }
    }

    private static func state(for object: [String: Any]) -> LightState? {
        if object["type"] as? String == "event_msg",
           let payload = object["payload"] as? [String: Any],
           payload["type"] as? String == "user_message" {
            return .waiting
        }

        guard object["type"] as? String == "response_item",
              let payload = object["payload"] as? [String: Any] else { return nil }

        if let payloadType = payload["type"] as? String,
           ["custom_tool_call", "function_call", "custom_tool_call_output"].contains(payloadType) {
            return .working
        }
        if payload["type"] as? String == "message",
           payload["role"] as? String == "assistant" {
            return .done
        }
        return nil
    }

    private static func tailLines(_ file: URL, count: Int) -> [String]? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tail")
        process.arguments = ["-n", String(count), file.path]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try? process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }
}
