import Foundation
import CodexTrafficLightCore

private final class SessionFixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("pulse-sessions-\(UUID().uuidString)")
    let now = Date()
    let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    lazy var reader = CodexSessionActivityReader(directories: [root])
    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }
    func url(_ name: String) -> URL { root.appendingPathComponent(name + ".jsonl") }
    func record(_ type: String, _ payload: [String: Any], at offset: Double) throws -> Data {
        let object: [String: Any] = ["type": type, "payload": payload, "timestamp": formatter.string(from: now.addingTimeInterval(offset))]
        var data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        data.append(10); return data
    }
    func append(_ name: String, _ data: Data, at offset: Double) throws {
        if !FileManager.default.fileExists(atPath: url(name).path) { FileManager.default.createFile(atPath: url(name).path, contents: nil) }
        let handle = try FileHandle(forWritingTo: url(name)); defer { try? handle.close() }
        try handle.seekToEnd(); try handle.write(contentsOf: data)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(offset)], ofItemAtPath: url(name).path)
    }
    func event(_ name: String, _ event: String, at offset: Double) throws {
        try append(name, record("event_msg", ["type": event], at: offset), at: offset)
    }
    func message(_ name: String, role: String = "assistant", text: String = "完成", phase: String = "final_answer", at offset: Double) throws {
        try append(name, record("response_item", ["type": "message", "role": role, "phase": phase,
            "content": [["type": "output_text", "text": text]]], at: offset), at: offset)
    }
    func tool(_ name: String, tool: String, id: String = "q", at offset: Double) throws {
        try append(name, record("response_item", ["type": "function_call", "name": tool, "call_id": id, "arguments": "{}"], at: offset), at: offset)
    }
    func read(_ offset: Double, changed: [URL]? = nil) -> [CodexSessionActivity] {
        reader.refresh(changedPaths: changed, now: now.addingTimeInterval(offset))
    }
}

private func testAllSessionsAndAtomicCompletion() throws {
    let f = try SessionFixture()
    for i in 0..<7 { try f.event("s\(i)", "task_started", at: Double(i)) }
    let initial = f.read(8)
    try expectEqual(initial.count, 7, "must track more than four sessions")
    let store = StateStore(stateURL: f.root.appendingPathComponent("state.json"))
    _ = try store.reconcileSessions(initial, now: f.now.addingTimeInterval(8))
    for i in 0..<7 { try f.message("s\(i)", at: 10 + Double(i)); try f.event("s\(i)", "task_complete", at: 20 + Double(i)) }
    let final = try store.reconcileSessions(f.read(30), now: f.now.addingTimeInterval(30))
    try expectEqual(final.aggregateState, .done, "simultaneous completions must not leave a working task")
    try expectEqual(final.tasks.count, 7, "completion must be saved for every session")
}

private func testStartupWorkingSessionWins() throws {
    let f = try SessionFixture()
    try f.event("A", "task_started", at: 0)
    try f.message("B", at: 1)
    let store = StateStore(stateURL: f.root.appendingPathComponent("state.json"))
    let snapshot = try store.reconcileSessions(f.read(2), now: f.now.addingTimeInterval(2))
    try expectEqual(snapshot.aggregateState, .working, "newer completed session must not hide another running session")
}

private func testWaitingSignalsAndAnswer() throws {
    let f = try SessionFixture()
    try f.event("A", "task_started", at: 0)
    try f.tool("A", tool: "functions.request_user_input_async", at: 1)
    try f.tool("A", tool: "exec", id: "work", at: 2)
    try f.message("A", text: "整理好了。", at: 3)
    try f.event("A", "task_complete", at: 4)
    try expectEqual(f.read(5).first?.state, .waiting, "async input must survive background work and final answer")
    try f.message("A", role: "user", text: "继续", at: 6)
    try expectEqual(f.read(7, changed: [f.url("A")]).first?.state, .working, "user reply resumes the task")
}

private func testSynchronousInputOutput() throws {
    let f = try SessionFixture()
    try f.tool("A", tool: "request_user_input", at: 0)
    try expectEqual(f.read(1).first?.state, .waiting, "sync input waits")
    try f.append("A", f.record("response_item", ["type": "function_call_output", "call_id": "q", "output": "confirmed"], at: 2), at: 2)
    try expectEqual(f.read(3, changed: [f.url("A")]).first?.state, .working, "sync answer output resumes task")
}

private func testExplicitTextWithoutPunctuationHeuristics() throws {
    try expect(UserInputRequest.isExplicit(in: "请确认后继续。"), "explicit imperative should wait without a question mark")
    try expect(UserInputRequest.isExplicit(in: "需要你确认授权后我才能继续。"), "explicit blocking request should wait")
    try expect(UserInputRequest.isExplicit(in: "Waiting for user approval."), "English waiting request should wait")
    for text in ["常见问题？", "已经完成，不需要你确认。", "> 请确认后继续。", "```\n请确认后继续。\n```", "已删除提示中的“请确认”。"] {
        try expect(!UserInputRequest.isExplicit(in: text), "quoted/completed/question-only text must not wait: \(text)")
    }
    let f = try SessionFixture()
    try f.message("A", text: "请确认后继续。", at: 0); try f.event("A", "task_complete", at: 1)
    try f.message("B", text: "常见问题？", at: 2)
    let states = Dictionary(uniqueKeysWithValues: f.read(3).map { ($0.fileURL.lastPathComponent, $0.state) })
    try expectEqual(states["A.jsonl"], .waiting, "task_complete must preserve an explicit pending request")
    try expectEqual(states["B.jsonl"], .done, "question mark is not a pending request")
}

private func testAbortAndNewTurn() throws {
    let f = try SessionFixture()
    try f.event("A", "task_started", at: 0)
    try expectEqual(f.read(1).first?.state, .working, "started task works")
    try f.event("A", "turn_aborted", at: 2)
    try expectEqual(f.read(3, changed: [f.url("A")]).count, 0, "aborted task must not remain green")
    try f.event("A", "task_started", at: 4)
    try expectEqual(f.read(5, changed: [f.url("A")]).first?.state, .working, "next turn starts clean")
}

private func testIncrementalReadsAndPartialUnicode() throws {
    let f = try SessionFixture()
    try f.event("A", "task_started", at: 0)
    _ = f.read(1)
    let bytes = f.reader.bytesRead, records = f.reader.recordsDecoded
    for _ in 0..<10 { _ = f.read(1) }
    try expectEqual(f.reader.bytesRead, bytes, "unchanged files must not be reread")
    try expectEqual(f.reader.recordsDecoded, records, "unchanged files must not be reparsed")
    let final = try f.record("response_item", ["type": "message", "role": "assistant", "phase": "final_answer",
        "content": [["type": "output_text", "text": "中文完成"]]], at: 2)
    let split = final.range(of: Data("文".utf8))!.lowerBound + 1
    try f.append("A", final.prefix(split), at: 2)
    try expectEqual(f.read(3, changed: [f.url("A")]).first?.state, .working, "partial JSON cannot change state")
    try f.append("A", final.suffix(from: split), at: 4)
    try expectEqual(f.read(5, changed: [f.url("A")]).first?.state, .done, "completed JSON line must be parsed once")
    let appended = f.reader.bytesRead - bytes
    try expectEqual(appended, UInt64(final.count), "append path must read only new bytes")
}

private func testBootstrapWithPartialLine() throws {
    let f = try SessionFixture()
    try f.event("A", "task_started", at: 0)
    let final = try f.record("response_item", ["type": "message", "role": "assistant", "phase": "final_answer", "content": []], at: 1)
    try f.append("A", final.prefix(final.count / 2), at: 1)
    try expectEqual(f.read(2).first?.state, .working, "bootstrap ignores incomplete final record")
    try f.append("A", final.suffix(from: final.count / 2), at: 3)
    try expectEqual(f.read(4, changed: [f.url("A")]).first?.state, .done, "bootstrap partial record is retained for completion")
}

private func testLargeOutputAndLargeFinal() throws {
    let f = try SessionFixture()
    try f.event("A", "task_started", at: 0)
    let giant = String(repeating: "x", count: 2 * 1024 * 1024)
    // Use the native header order for a huge output; it should be skipped without JSON decoding.
    let output = "{\"timestamp\":\"\(f.formatter.string(from: f.now.addingTimeInterval(1)))\",\"type\":\"response_item\",\"payload\":{\"type\":\"custom_tool_call_output\",\"call_id\":\"tool\",\"output\":\"\(giant)\"}}\n"
    try f.append("A", Data(output.utf8), at: 1)
    try expectEqual(f.read(2).first?.state, .working, "start must be found beyond a 2 MB output")
    let before = f.reader.recordsDecoded
    try f.append("A", Data(output.utf8), at: 3)
    _ = f.read(4, changed: [f.url("A")])
    try expectEqual(f.reader.recordsDecoded, before, "huge native tool output must not be JSON-decoded")
    try f.message("A", text: String(repeating: "说明", count: 80_000), at: 5)
    try expectEqual(f.read(6, changed: [f.url("A")]).first?.state, .done, "large final record with changed key order cannot be dropped")
    let fresh = CodexSessionActivityReader(directories: [f.root])
    try expectEqual(fresh.refresh(now: f.now.addingTimeInterval(6)).first?.state, .done, "cold start handles large final records too")
}

private func testRotationTruncationAndDeletion() throws {
    let f = try SessionFixture()
    try f.event("A", "task_started", at: 0)
    _ = f.read(1)
    try f.record("response_item", ["type": "message", "role": "assistant", "phase": "final_answer", "content": []], at: 2).write(to: f.url("A"), options: .atomic)
    try expectEqual(f.read(3, changed: [f.url("A")]).first?.state, .done, "atomic replacement must reset offsets")
    try Data().write(to: f.url("A"))
    try expectEqual(f.read(4, changed: [f.url("A")]).count, 0, "truncation must drop old state")
    try f.event("A", "task_started", at: 5)
    try expectEqual(f.read(6, changed: [f.url("A")]).first?.state, .working, "reused file must start correctly")
    try FileManager.default.removeItem(at: f.url("A"))
    try expectEqual(f.read(7).count, 0, "deleted transcripts must be removed")
}

private func testStableSessionIdentityAndWorkspace() throws {
    let f = try SessionFixture()
    try f.append("A", f.record("session_meta", ["id": "session-1", "cwd": "/project"], at: 0), at: 0)
    try f.event("A", "task_started", at: 1)
    let initial = f.read(2)
    try expectEqual(initial.first?.taskID, "desktop-session:session-1", "use actual session identity")
    try expectEqual(initial.first?.workspace, "/project", "use actual workspace instead of log directory")
    try FileManager.default.moveItem(at: f.url("A"), to: f.url("archived"))
    let moved = f.read(3)
    try expectEqual(moved.count, 1, "archiving must not duplicate a task")
    try expectEqual(moved.first?.taskID, initial.first?.taskID, "task identity survives archive rename")
}

private func testStaleCleanupAndExpiry() throws {
    let f = try SessionFixture()
    let store = StateStore(stateURL: f.root.appendingPathComponent("state.json"))
    for (id, state, age) in [("live", LightState.working, 3600.0), ("lost", .working, Defaults.workingStaleSeconds + 1),
                              ("waiting", .waiting, 3600), ("old-wait", .waiting, Defaults.waitingStaleSeconds + 1),
                              ("old-done", .done, Defaults.doneAutoIdleSeconds + 1)] {
        _ = try store.updateTask(taskID: id, state: state, workspace: nil, source: "fixture", hookEventName: nil, message: nil, now: f.now.addingTimeInterval(-age))
    }
    let cleaned = try store.pruneStaleTasks(now: f.now)
    try expectEqual(Set(cleaned.tasks.keys), Set(["live", "waiting"]), "cleanup must retain healthy work and pending replies")
    try expectEqual(cleaned.aggregateState, .waiting, "waiting task keeps priority")
    try f.event("A", "task_started", at: 0)
    try expectEqual(f.read(Defaults.workingStaleSeconds + 2).count, 0, "silent abandoned session expires")
}

private func testReconcilePreservesExternalTasksAndDoesNotRewrite() throws {
    let f = try SessionFixture()
    let store = StateStore(stateURL: f.root.appendingPathComponent("state.json"))
    _ = try store.updateTask(taskID: "external", state: .working, workspace: nil, source: "cli", hookEventName: nil, message: nil, now: f.now)
    try f.message("A", at: 1)
    let sessions = f.read(2)
    let first = try store.reconcileSessions(sessions, now: f.now.addingTimeInterval(2))
    let originalData = try Data(contentsOf: store.stateURL)
    let repeated = try store.reconcileSessions(sessions, now: f.now.addingTimeInterval(3))
    try expectEqual(first.updatedAt, repeated.updatedAt, "unchanged snapshot must keep updated_at")
    try expectEqual(try Data(contentsOf: store.stateURL), originalData, "unchanged state must not be written")
    let removed = try store.reconcileSessions([], now: f.now.addingTimeInterval(4))
    try expectEqual(Set(removed.tasks.keys), Set(["external"]), "desktop reconciliation cannot remove independent tasks")
    _ = try store.updateTask(taskID: "quit", state: .quit, workspace: nil, source: "cli", hookEventName: nil, message: nil, now: f.now.addingTimeInterval(5))
    let quit = try store.reconcileSessions(sessions, now: f.now.addingTimeInterval(6))
    try expectEqual(quit.aggregateState, .quit, "session updates cannot undo a quit request")
    let resumed = try store.pruneStaleTasks(now: f.now.addingTimeInterval(7), resetQuit: true)
    try expectEqual(resumed.aggregateState, .working, "explicit relaunch resets only the quit marker")
}

private func testConcurrentStateWriters() throws {
    let f = try SessionFixture()
    let store = StateStore(stateURL: f.root.appendingPathComponent("state.json"))
    let executable = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("codex-light-mxp")
    var processes: [Process] = []
    for i in 0..<24 {
        let process = Process(); process.executableURL = executable
        process.arguments = ["--task", "concurrent-\(i)", "working"]
        var environment = ProcessInfo.processInfo.environment; environment["CODEX_TRAFFIC_LIGHT_STATE_PATH"] = store.stateURL.path
        process.environment = environment; process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        try process.run(); processes.append(process)
    }
    for process in processes { process.waitUntilExit(); try expectEqual(process.terminationStatus, 0, "writer must succeed") }
    try expectEqual(store.read().tasks.count, 24, "concurrent processes must not lose task updates")
}

private func testDesktopCompletionSupersedesOlderHookForSameSession() throws {
    let f = try SessionFixture()
    let store = StateStore(stateURL: f.root.appendingPathComponent("state.json"))
    _ = try store.updateTask(taskID: "session:abc", state: .working, workspace: nil, source: "codex-hook", hookEventName: nil, message: nil, now: f.now)
    let done = CodexSessionActivity(fileURL: f.url("A"), timestamp: f.now.addingTimeInterval(1), state: .done, sessionID: "abc")
    let snapshot = try store.reconcileSessions([done], now: f.now.addingTimeInterval(2))
    try expectEqual(snapshot.tasks.count, 1, "desktop and hook for the same session cannot leave duplicate tasks")
    try expectEqual(snapshot.aggregateState, .done, "new completion supersedes old hook working state")
}

func runSessionBenchmark() {
    let reader = CodexSessionActivityReader()
    let start = Date()
    let sessions = reader.refresh()
    print(String(format: "cold_start_ms=%.2f bytes_read=%llu decoded_records=%d sessions=%d", Date().timeIntervalSince(start) * 1000, reader.bytesRead, reader.recordsDecoded, sessions.count))
    let bytes = reader.bytesRead, records = reader.recordsDecoded
    var elapsed = 0.0
    for _ in 0..<20 { let start = Date(); _ = reader.refresh(); elapsed += Date().timeIntervalSince(start) }
    print(String(format: "unchanged_discovery_mean_ms=%.3f added_bytes=%llu added_decodes=%d", elapsed * 1000 / 20, reader.bytesRead - bytes, reader.recordsDecoded - records))
    let noChangeStart = Date()
    for _ in 0..<1000 { _ = reader.refresh(changedPaths: []) }
    print(String(format: "cached_snapshot_mean_ms=%.4f", Date().timeIntervalSince(noChangeStart) * 1000 / 1000))
}

@MainActor
let sessionActivityTests: [(String, () throws -> Void)] = [
    ("all sessions complete atomically", testAllSessionsAndAtomicCompletion),
    ("startup preserves other working session", testStartupWorkingSessionWins),
    ("async waiting survives work until user reply", testWaitingSignalsAndAnswer),
    ("synchronous input response resumes task", testSynchronousInputOutput),
    ("explicit input request ignores question punctuation", testExplicitTextWithoutPunctuationHeuristics),
    ("abort ends work and next turn resumes", testAbortAndNewTurn),
    ("incremental reads retain partial unicode JSON", testIncrementalReadsAndPartialUnicode),
    ("bootstrap retains incomplete trailing record", testBootstrapWithPartialLine),
    ("large output and large final have no tail cutoff", testLargeOutputAndLargeFinal),
    ("file rotation truncation and deletion", testRotationTruncationAndDeletion),
    ("session identity survives archive rename", testStableSessionIdentityAndWorkspace),
    ("stale cleanup preserves live tasks", testStaleCleanupAndExpiry),
    ("reconcile preserves external tasks without rewriting", testReconcilePreservesExternalTasksAndDoesNotRewrite),
    ("concurrent CLI writers retain every task", testConcurrentStateWriters),
    ("desktop completion supersedes matching older hook", testDesktopCompletionSupersedesOlderHookForSameSession)
]
