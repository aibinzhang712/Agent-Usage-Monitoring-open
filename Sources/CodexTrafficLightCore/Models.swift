// Modified in this fork on 2026-10-29; see README.md for the customization summary.
import Foundation

public enum LightState: String, Codable, Equatable, CaseIterable, CustomStringConvertible, Sendable {
    case idle
    case working
    case done
    case waiting
    case quit

    public var description: String { rawValue }

    public var label: String {
        switch self {
        case .idle: return "空闲"
        case .working: return "正在干活"
        case .done: return "可以验收"
        case .waiting: return "等你回复"
        case .quit: return "退出"
        }
    }

    public var sortPriority: Int {
        switch self {
        case .waiting: return 3
        case .working: return 2
        case .done: return 1
        case .idle, .quit: return 0
        }
    }
}

public struct TaskState: Codable, Equatable {
    public var state: LightState
    public var workspace: String?
    public var source: String
    public var hookEventName: String?
    public var message: String?
    public var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case state
        case workspace
        case source
        case hookEventName = "hook_event_name"
        case message
        case updatedAt = "updated_at"
    }

    public init(
        state: LightState,
        workspace: String?,
        source: String,
        hookEventName: String?,
        message: String?,
        updatedAt: Date
    ) {
        self.state = state
        self.workspace = workspace
        self.source = source
        self.hookEventName = hookEventName
        self.message = message
        self.updatedAt = updatedAt
    }
}

public struct QuotaSnapshot: Codable, Equatable {
    public var fiveHourRemainingPercent: Int
    public var weeklyRemainingPercent: Int
    public var source: String
    public var updatedAt: Date
    public var weeklyResetAt: Date?

    enum CodingKeys: String, CodingKey {
        case fiveHourRemainingPercent = "five_hour_remaining_percent"
        case weeklyRemainingPercent = "weekly_remaining_percent"
        case source
        case updatedAt = "updated_at"
        case weeklyResetAt = "weekly_reset_at"
    }

    public init(
        fiveHourRemainingPercent: Int,
        weeklyRemainingPercent: Int,
        source: String,
        updatedAt: Date,
        weeklyResetAt: Date? = nil
    ) {
        self.fiveHourRemainingPercent = min(100, max(0, fiveHourRemainingPercent))
        self.weeklyRemainingPercent = min(100, max(0, weeklyRemainingPercent))
        self.source = source
        self.updatedAt = updatedAt
        self.weeklyResetAt = weeklyResetAt
    }
}

public struct StateSnapshot: Codable, Equatable {
    public var aggregateState: LightState
    public var updatedAt: Date
    public var quota: QuotaSnapshot?
    public var tasks: [String: TaskState]

    enum CodingKeys: String, CodingKey {
        case aggregateState = "aggregate_state"
        case updatedAt = "updated_at"
        case quota
        case tasks
    }

    public init(aggregateState: LightState, updatedAt: Date, quota: QuotaSnapshot? = nil, tasks: [String: TaskState]) {
        self.aggregateState = aggregateState
        self.updatedAt = updatedAt
        self.quota = quota
        self.tasks = tasks
    }

    public static func empty(now: Date = Date()) -> StateSnapshot {
        StateSnapshot(aggregateState: .idle, updatedAt: now, tasks: [:])
    }

    public func computedAggregate(now: Date = Date(), doneTTL: TimeInterval = Defaults.doneAutoIdleSeconds) -> LightState {
        if tasks.values.contains(where: { $0.state == .waiting && now.timeIntervalSince($0.updatedAt) <= Defaults.waitingStaleSeconds }) {
            return .waiting
        }
        if tasks.values.contains(where: { $0.state == .working && now.timeIntervalSince($0.updatedAt) <= Defaults.workingStaleSeconds }) {
            return .working
        }
        let hasRecentDone = tasks.values.contains { task in
            task.state == .done && now.timeIntervalSince(task.updatedAt) <= doneTTL
        }
        return hasRecentDone ? .done : .idle
    }

    public func pruningExpiredDone(now: Date = Date(), doneTTL: TimeInterval = Defaults.doneAutoIdleSeconds) -> StateSnapshot {
        let activeTasks = tasks.filter { _, task in
            let ttl = task.state == .done ? doneTTL : Defaults.expirationSeconds(for: task.state)
            return now.timeIntervalSince(task.updatedAt) <= ttl
        }
        return StateSnapshot(
            aggregateState: StateSnapshot(aggregateState: aggregateState, updatedAt: updatedAt, quota: quota, tasks: activeTasks).computedAggregate(now: now, doneTTL: doneTTL),
            updatedAt: updatedAt,
            quota: quota,
            tasks: activeTasks
        )
    }
}

public enum Defaults {
    // Generous liveness windows: long tools remain active; abandoned states cannot last forever.
    public static let workingStaleSeconds: TimeInterval = 6 * 60 * 60
    public static let waitingStaleSeconds: TimeInterval = 24 * 60 * 60

    public static func expirationSeconds(for state: LightState) -> TimeInterval {
        switch state {
        case .done: return doneAutoIdleSeconds
        case .working: return workingStaleSeconds
        case .waiting: return waitingStaleSeconds
        case .idle, .quit: return 0
        }
    }

    public static let doneAutoIdleSeconds: TimeInterval = {
        if let raw = ProcessInfo.processInfo.environment["CODEX_LIGHT_DONE_IDLE_SECONDS"],
           let seconds = TimeInterval(raw),
           seconds > 0 {
            return seconds
        }
        return 10 * 60
    }()

    public static let waitingAlertSeconds: TimeInterval = {
        if let raw = ProcessInfo.processInfo.environment["CODEX_LIGHT_WAITING_ALERT_SECONDS"],
           let seconds = TimeInterval(raw),
           seconds > 0 {
            return seconds
        }
        return 10
    }()

}

public enum CommandContract {
    public static let lightCommandName = "codex-light-mxp"
    public static let hookCommandName = "codex-light-hook-mxp"
    public static let quotaCommandName = "quota"
}
