// Modified in this fork on 2026-10-29; see README.md for the customization summary.
import Foundation
import Darwin

public enum StateStoreError: Error, CustomStringConvertible {
    case invalidState(String)
    case lockFailed(Int32)
    public var description: String {
        switch self {
        case .invalidState(let value): return "Unknown state: \(value)"
        case .lockFailed(let code): return "Unable to lock state file (errno \(code))"
        }
    }
}

public final class StateStore: @unchecked Sendable {
    public let stateURL: URL
    public init(stateURL: URL = StateStore.defaultStateURL()) { self.stateURL = stateURL }
    public static func defaultSupportDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/CodexTrafficLight", isDirectory: true)
    }
    public static func defaultStateURL() -> URL {
        if let override = ProcessInfo.processInfo.environment["CODEX_TRAFFIC_LIGHT_STATE_PATH"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return defaultSupportDirectory().appendingPathComponent("state.json")
    }

    public func read(now: Date = Date()) -> StateSnapshot {
        let snapshot = readRaw()
        return snapshot.aggregateState == .quit ? snapshot : snapshot.pruningExpiredDone(now: now)
    }

    private func readRaw() -> StateSnapshot {
        guard let data = try? Data(contentsOf: stateURL) else { return .empty() }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode(StateSnapshot.self, from: data)) ?? .empty()
    }

    /// All read-modify-write operations share an advisory lock across the App, CLI and hooks.
    private func transaction(now: Date, _ update: (inout StateSnapshot) -> Void) throws -> StateSnapshot {
        try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(stateURL.appendingPathExtension("lock").path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw StateStoreError.lockFailed(errno) }
        defer { close(fd) }
        while flock(fd, LOCK_EX) != 0 {
            if errno != EINTR { throw StateStoreError.lockFailed(errno) }
        }
        defer { flock(fd, LOCK_UN) }
        let original = readRaw()
        var snapshot = original.aggregateState == .quit ? original : original.pruningExpiredDone(now: now)
        update(&snapshot)
        if snapshot.aggregateState != .quit { snapshot.aggregateState = snapshot.computedAggregate(now: now) }
        if snapshot != original {
            guard try encoded(snapshot) != encoded(original) else { return original }
            snapshot.updatedAt = Date(timeIntervalSince1970: now.timeIntervalSince1970)
            try writeUnlocked(snapshot)
        }
        return snapshot
    }

    @discardableResult
    public func updateTask(taskID: String, state: LightState, workspace: String?, source: String,
        hookEventName: String?, message: String?, now: Date = Date()) throws -> StateSnapshot {
        try transaction(now: now) { snapshot in
            if state == .idle { snapshot.tasks.removeValue(forKey: taskID) }
            else if state == .quit { snapshot.aggregateState = .quit }
            else {
                snapshot.aggregateState = .idle
                snapshot.tasks[taskID] = TaskState(state: state, workspace: workspace, source: source,
                    hookEventName: hookEventName, message: message, updatedAt: now)
            }
        }
    }

    /// Replaces the desktop-derived subset as one transaction; preserves independently written hook/CLI tasks.
    @discardableResult
    public func reconcileSessions(_ activities: [CodexSessionActivity], now: Date = Date()) throws -> StateSnapshot {
        try transaction(now: now) { snapshot in
            guard snapshot.aggregateState != .quit else { return }
            snapshot.tasks = snapshot.tasks.filter { $0.value.source != "desktop-session-log" }
            for activity in activities {
                guard now.timeIntervalSince(activity.timestamp) <= Defaults.expirationSeconds(for: activity.state) else { continue }
                let hookID = "session:\(activity.sessionID)"
                if let hook = snapshot.tasks[hookID], hook.source == "codex-hook", hook.updatedAt <= activity.timestamp {
                    snapshot.tasks.removeValue(forKey: hookID)
                }
                snapshot.tasks[activity.taskID] = TaskState(state: activity.state, workspace: activity.workspace,
                    source: "desktop-session-log", hookEventName: nil, message: "Codex desktop session: \(activity.state.rawValue)",
                    updatedAt: activity.timestamp)
            }
        }
    }

    @discardableResult
    public func pruneStaleTasks(now: Date = Date(), resetQuit: Bool = false) throws -> StateSnapshot {
        try transaction(now: now) { snapshot in
            if resetQuit || snapshot.aggregateState != .quit { snapshot = snapshot.pruningExpiredDone(now: now) }
        }
    }

    /// Explicit CLI clear remains available; the menu uses pruneStaleTasks instead.
    @discardableResult
    public func clear(now: Date = Date()) throws -> StateSnapshot {
        try transaction(now: now) { snapshot in snapshot.tasks.removeAll(); snapshot.aggregateState = .idle }
    }

    @discardableResult
    public func updateQuota(fiveHourPercent: Int, weeklyPercent: Int, source: String, now: Date = Date(), weeklyResetAt: Date? = nil) throws -> StateSnapshot {
        try transaction(now: now) { snapshot in
            snapshot.quota = QuotaSnapshot(fiveHourRemainingPercent: fiveHourPercent, weeklyRemainingPercent: weeklyPercent,
                source: source, updatedAt: now, weeklyResetAt: weeklyResetAt)
        }
    }

    public func write(_ snapshot: StateSnapshot) throws {
        _ = try transaction(now: snapshot.updatedAt) { $0 = snapshot }
    }
    private func encoded(_ snapshot: StateSnapshot) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(snapshot)
    }
    private func writeUnlocked(_ snapshot: StateSnapshot) throws {
        try encoded(snapshot).write(to: stateURL, options: [.atomic])
    }
}

public enum CommandParser {
    public static func state(from command: String) throws -> LightState {
        guard let state = LightState(rawValue: command), state != .quit else {
            if command == "quit" { return .quit }
            throw StateStoreError.invalidState(command)
        }
        return state
    }
}
