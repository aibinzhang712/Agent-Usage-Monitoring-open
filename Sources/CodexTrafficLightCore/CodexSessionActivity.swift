// Modified in this fork on 2026-10-29; see README.md for the customization summary.
import Foundation
import Darwin

public struct CodexSessionActivity: Equatable, Sendable {
    public let fileURL: URL
    public let sessionID: String
    public let workspace: String?
    public let timestamp: Date
    public let state: LightState
    public var taskID: String { "desktop-session:\(sessionID)" }

    public init(fileURL: URL, timestamp: Date, state: LightState, sessionID: String? = nil, workspace: String? = nil) {
        self.fileURL = fileURL
        self.sessionID = sessionID ?? fileURL.path
        self.workspace = workspace
        self.timestamp = timestamp
        self.state = state
    }
}

/// Owned by one serial worker queue. Parses only appended, complete JSONL records.
public final class CodexSessionActivityReader: @unchecked Sendable {
    public static var defaultDirectories: [URL] {
        if let override = ProcessInfo.processInfo.environment["CODEX_PULSE_SESSION_ROOT"], !override.isEmpty {
            return [URL(fileURLWithPath: override)]
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent(".codex/sessions"), home.appendingPathComponent(".codex/archived_sessions")]
    }
    private let directories: [URL]
    private var files: [String: Transcript] = [:]
    public private(set) var bytesRead: UInt64 = 0
    public private(set) var recordsDecoded = 0
    /// Watch the most recently modified files first; other files remain covered by metadata checks.
    public var watchTargets: [URL] {
        files.sorted { $0.value.modified > $1.value.modified }.prefix(96).map { URL(fileURLWithPath: $0.key) }
    }
    private let fractionalFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private let formatter = ISO8601DateFormatter()

    public init(directories: [URL] = CodexSessionActivityReader.defaultDirectories) { self.directories = directories.map(Self.canonicalURL) }

    /// nil discovers files; a non-nil list touches only paths reported by the watcher.
    public func refresh(changedPaths: [URL]? = nil, now: Date = Date()) -> [CodexSessionActivity] {
        let paths: [URL]
        if let changedPaths {
            paths = changedPaths.filter { $0.pathExtension == "jsonl" }.map(Self.canonicalURL)
        } else {
            let discovery = discover(now: now)
            paths = discovery.paths
            if discovery.complete {
                let existing = Set(paths.map(\.path))
                files = files.filter { existing.contains($0.key) }
            }
        }
        for url in paths {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let modified = attributes[.modificationDate] as? Date,
                  let size = (attributes[.size] as? NSNumber)?.uint64Value else {
                if !FileManager.default.fileExists(atPath: url.path) { files.removeValue(forKey: url.path) }
                continue
            }
            let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
            if let previous = files[url.path], previous.inode == inode,
               previous.size == size, previous.modified == modified { continue }
            do {
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                var transcript: Transcript
                if let previous = files[url.path], previous.inode == inode, size >= previous.size,
                   !(size == previous.size && modified != previous.modified) {
                    transcript = previous
                } else {
                    transcript = try bootstrap(handle, url: url, size: size)
                }
                try handle.seek(toOffset: transcript.offset)
                while transcript.offset < size {
                    let data = try handle.read(upToCount: Int(min(64 * 1024, size - transcript.offset))) ?? Data()
                    if data.isEmpty { break }
                    bytesRead += UInt64(data.count)
                    transcript.offset += UInt64(data.count)
                    feed(data, into: &transcript)
                }
                transcript.size = size
                transcript.inode = inode
                transcript.modified = modified
                files[url.path] = transcript
            } catch {
                // Keep last known state on transient I/O errors; TTLs still apply.
            }
        }
        var sessions: [String: CodexSessionActivity] = [:]
        for (path, transcript) in files {
            let state = transcript.reducer.state
            guard state != .idle else { continue }
            let timestamp = state == .done ? transcript.reducer.timestamp : max(transcript.reducer.timestamp, transcript.modified)
            guard now.timeIntervalSince(timestamp) <= Defaults.expirationSeconds(for: state) else { continue }
            let activity = CodexSessionActivity(fileURL: URL(fileURLWithPath: path), timestamp: timestamp,
                state: state, sessionID: transcript.sessionID, workspace: transcript.workspace)
            if sessions[activity.taskID].map({ $0.timestamp <= timestamp }) ?? true { sessions[activity.taskID] = activity }
        }
        return sessions.values.sorted { $0.taskID < $1.taskID }
    }

    private static func canonicalURL(_ url: URL) -> URL {
        if let resolved = realpath(url.path, nil) {
            defer { free(resolved) }
            return URL(fileURLWithPath: String(cString: resolved))
        }
        if let parent = realpath(url.deletingLastPathComponent().path, nil) {
            defer { free(parent) }
            return URL(fileURLWithPath: String(cString: parent)).appendingPathComponent(url.lastPathComponent)
        }
        return url.standardizedFileURL
    }

    private func discover(now: Date) -> (paths: [URL], complete: Bool) {
        var paths: [URL] = []
        var complete = true
        for root in directories where FileManager.default.fileExists(atPath: root.path) {
            guard let enumerator = FileManager.default.enumerator(at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles], errorHandler: { _, _ in complete = false; return true }) else {
                complete = false
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "jsonl" {
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? now
                if now.timeIntervalSince(modified) <= Defaults.waitingStaleSeconds { paths.append(url) }
            }
        }
        return (paths, complete)
    }

    /// Scan backwards to the latest turn boundary, inspecting large tool outputs by header only.
    /// Working memory stays bounded even for a turn containing hundreds of MB of output.
    private func bootstrap(_ handle: FileHandle, url: URL, size: UInt64) throws -> Transcript {
        var transcript = Transcript(sessionID: url.path)
        try handle.seek(toOffset: 0)
        let header = try handle.read(upToCount: Int(min(size, 64 * 1024))) ?? Data()
        bytesRead += UInt64(header.count)
        if let newline = header.firstIndex(of: 10),
           let object = try? JSONSerialization.jsonObject(with: header.prefix(upTo: newline)) as? [String: Any],
           object["type"] as? String == "session_meta", let payload = object["payload"] as? [String: Any] {
            transcript.sessionID = payload["id"] as? String ?? url.path
            transcript.workspace = payload["cwd"] as? String
        }
        guard size > 0 else { return transcript }
        try handle.seek(toOffset: size - 1)
        let endsWithNewline = (try handle.read(upToCount: 1))?.first == 10
        var skipPartial = !endsWithNewline
        var position = size
        var lineEnd = size
        var lastCompleteOffset: UInt64? = endsWithNewline ? size : nil
        var events: [TranscriptEvent] = []
        var foundBoundary = false
        while position > 0 && !foundBoundary {
            let start = position > 64 * 1024 ? position - 64 * 1024 : 0
            try handle.seek(toOffset: start)
            let chunk = try handle.read(upToCount: Int(position - start)) ?? Data()
            bytesRead += UInt64(chunk.count)
            for index in chunk.indices.reversed() where chunk[index] == 10 {
                let lineStart = start + UInt64(index) + 1
                if lastCompleteOffset == nil { lastCompleteOffset = lineStart }
                if lineStart < lineEnd {
                    if skipPartial { skipPartial = false }
                    else if let event = try readEvent(handle, start: lineStart, end: lineEnd) {
                        events.append(event)
                        if event.isTurnBoundary { foundBoundary = true; break }
                    }
                }
                lineEnd = start + UInt64(index)
            }
            position = start
        }
        if !foundBoundary && lineEnd > 0 && !skipPartial,
           let event = try readEvent(handle, start: 0, end: lineEnd) { events.append(event) }
        for event in events.reversed() { transcript.reducer.apply(event) }
        transcript.offset = lastCompleteOffset ?? 0
        return transcript
    }

    private func readEvent(_ handle: FileHandle, start: UInt64, end: UInt64) throws -> TranscriptEvent? {
        guard end > start else { return nil }
        try handle.seek(toOffset: start)
        let prefix = try handle.read(upToCount: Int(min(512, end - start))) ?? Data()
        bytesRead += UInt64(prefix.count)
        guard couldMatter(prefix, length: end - start) else { return nil }
        try handle.seek(toOffset: start)
        let data = try handle.read(upToCount: Int(end - start)) ?? Data()
        bytesRead += UInt64(data.count)
        let result = decode(data)
        return result
    }

    private func feed(_ data: Data, into transcript: inout Transcript) {
        var start = data.startIndex
        for index in data.indices where data[index] == 10 {
            append(data[start..<index], into: &transcript)
            if !transcript.discarding, let event = decode(transcript.pending) { transcript.reducer.apply(event) }
            transcript.pending.removeAll(keepingCapacity: transcript.pending.count < 64 * 1024)
            transcript.discarding = false
            start = index + 1
        }
        if start < data.endIndex { append(data[start..<data.endIndex], into: &transcript) }
    }

    private func append(_ segment: Data.SubSequence, into transcript: inout Transcript) {
        guard !transcript.discarding else { return }
        transcript.pending.append(segment)
        if transcript.pending.count >= 512 && !couldMatter(transcript.pending.prefix(512), length: UInt64(transcript.pending.count)) {
            transcript.pending.removeAll(keepingCapacity: false)
            transcript.discarding = true
        }
    }

    private func couldMatter(_ prefix: Data, length: UInt64) -> Bool {
        let text = String(decoding: prefix, as: UTF8.self)
        // Only discard when the record header positively identifies an irrelevant payload.
        // JSON key order may change; an unrecognized prefix must remain parseable.
        let pattern = "\"payload\"\\s*:\\s*\\{\\s*\"type\"\\s*:\\s*\""
        guard let range = text.range(of: pattern, options: .regularExpression),
              let end = text[range.upperBound...].firstIndex(of: "\"") else { return true }
        let type = String(text[range.upperBound..<end])
        if type == "function_call_output" || type == "custom_tool_call_output" { return length <= 64 * 1024 }
        return ["message", "task_started", "task_complete", "turn_aborted", "function_call", "custom_tool_call",
                "user_message", "permission_request", "request_user_input", "error"].contains(type)
    }

    private func decode(_ data: Data) -> TranscriptEvent? {
        autoreleasepool { decodeRecord(data) }
    }

    private func decodeRecord(_ data: Data) -> TranscriptEvent? {
        guard !data.isEmpty, couldMatter(data.prefix(512), length: UInt64(data.count)),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = object["payload"] as? [String: Any],
              let timestampText = object["timestamp"] as? String,
              let timestamp = fractionalFormatter.date(from: timestampText) ?? formatter.date(from: timestampText) else { return nil }
        recordsDecoded += 1
        let type = payload["type"] as? String ?? ""
        if object["type"] as? String == "event_msg" {
            switch type {
            case "task_started", "user_message": return TranscriptEvent(.start, timestamp)
            case "task_complete": return TranscriptEvent(.complete, timestamp)
            case "turn_aborted": return TranscriptEvent(.abort, timestamp)
            case "permission_request", "request_user_input": return TranscriptEvent(.request("event", asynchronous: true), timestamp)
            default: return nil
            }
        }
        guard object["type"] as? String == "response_item" else { return nil }
        switch type {
        case "message":
            if payload["role"] as? String == "user" { return TranscriptEvent(.start, timestamp) }
            guard payload["role"] as? String == "assistant" else { return nil }
            if payload["phase"] as? String == "final_answer" {
                let content = payload["content"] as? [[String: Any]] ?? []
                let text = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
                return TranscriptEvent(.final(UserInputRequest.isExplicit(in: text)), timestamp)
            }
            return TranscriptEvent(.activity, timestamp)
        case "function_call", "custom_tool_call":
            let name = (payload["name"] as? String ?? "").components(separatedBy: ".").last ?? ""
            if name == "request_user_input" || name == "request_user_input_async" {
                return TranscriptEvent(.request(payload["call_id"] as? String ?? name, asynchronous: name.hasSuffix("_async")), timestamp)
            }
            return TranscriptEvent(.activity, timestamp)
        case "function_call_output", "custom_tool_call_output":
            return TranscriptEvent(.output(payload["call_id"] as? String ?? ""), timestamp)
        default: return nil
        }
    }
}

private struct Transcript {
    var sessionID: String
    var workspace: String?
    var inode: UInt64 = 0
    var size: UInt64 = 0
    var offset: UInt64 = 0
    var modified = Date.distantPast
    var pending = Data()
    var discarding = false
    var reducer = TranscriptReducer()
}

private struct TranscriptEvent {
    enum Kind { case start, activity, request(String, asynchronous: Bool), output(String), final(Bool), complete, abort }
    let kind: Kind
    let timestamp: Date
    init(_ kind: Kind, _ timestamp: Date) { self.kind = kind; self.timestamp = timestamp }
    var isTurnBoundary: Bool { if case .start = kind { return true }; return false }
}

private struct TranscriptReducer {
    var state: LightState = .idle
    var timestamp = Date.distantPast
    var asynchronousRequests: Set<String> = []
    var synchronousRequests: Set<String> = []
    mutating func apply(_ event: TranscriptEvent) {
        switch event.kind {
        case .start:
            asynchronousRequests.removeAll(); synchronousRequests.removeAll(); state = .working
        case .activity:
            state = asynchronousRequests.isEmpty && synchronousRequests.isEmpty ? .working : .waiting
        case let .request(id, asynchronous):
            if asynchronous { asynchronousRequests.insert(id) } else { synchronousRequests.insert(id) }
            state = .waiting
        case let .output(id):
            guard synchronousRequests.remove(id) != nil else { return }
            state = asynchronousRequests.isEmpty && synchronousRequests.isEmpty ? .working : .waiting
        case let .final(explicitRequest):
            state = explicitRequest || !asynchronousRequests.isEmpty || !synchronousRequests.isEmpty ? .waiting : .done
        case .complete:
            if state != .waiting { state = .done }
        case .abort:
            asynchronousRequests.removeAll(); synchronousRequests.removeAll(); state = .idle
        }
        timestamp = event.timestamp
    }
}
