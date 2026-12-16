import Foundation

public struct LocalCodexQuota: Equatable, Sendable {
    public let fiveHourRemainingPercent: Int?
    public let weeklyRemainingPercent: Int?
    public let weeklyResetAt: Date?
    public let updatedAt: Date

    public init(fiveHourRemainingPercent: Int?, weeklyRemainingPercent: Int?, weeklyResetAt: Date?, updatedAt: Date) {
        self.fiveHourRemainingPercent = fiveHourRemainingPercent
        self.weeklyRemainingPercent = weeklyRemainingPercent
        self.weeklyResetAt = weeklyResetAt
        self.updatedAt = updatedAt
    }
}

public enum CodexLocalLogQuotaReader {
    public static func read() -> LocalCodexQuota? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = [
            home.appendingPathComponent(".codex/sessions"),
            home.appendingPathComponent(".codex/archived_sessions")
        ]
        let files = roots.flatMap(files(in:)).sorted {
            let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return left > right
        }.prefix(8)

        var lines: [Data] = []
        for file in files {
            guard let data = tailData(for: file) else { continue }
            for line in data.split(separator: 10) {
                lines.append(Data(line))
            }
        }
        return read(fromJSONLines: lines)
    }

    public static func read(fromJSONLines lines: [Data], now: Date = Date()) -> LocalCodexQuota? {
        var fiveHourCandidates: [Candidate] = []
        var weeklyCandidates: [Candidate] = []

        for line in lines {
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  object["type"] as? String == "event_msg",
                  let payload = object["payload"] as? [String: Any],
                  payload["type"] as? String == "token_count",
                  let limits = payload["rate_limits"] as? [String: Any] else { continue }

            let limitID = limits["limit_id"] as? String
            let primary = window(limits["primary"])
            let secondary = window(limits["secondary"])
            let date = parseDate(object["timestamp"] as? String) ?? .distantPast
            let fiveHourWindow = [primary, secondary].compactMap { $0 }.first { $0.duration == 300 }
            let weeklyWindow = [primary, secondary].compactMap { $0 }.first { $0.duration == 10_080 }

            if let fiveHourWindow,
               fiveHourWindow.resetAt == nil || (fiveHourWindow.resetAt ?? .distantPast) > now {
                fiveHourCandidates.append(
                    Candidate(
                        limitID: limitID,
                        remaining: fiveHourWindow.remaining,
                        date: date,
                        resetAt: fiveHourWindow.resetAt
                    )
                )
            }
            if let weeklyWindow,
               weeklyWindow.resetAt == nil || (weeklyWindow.resetAt ?? .distantPast) > now {
                weeklyCandidates.append(
                    Candidate(
                        limitID: limitID,
                        remaining: weeklyWindow.remaining,
                        date: date,
                        resetAt: weeklyWindow.resetAt
                    )
                )
            }
        }

        let fiveHour = latestCodexCandidate(in: fiveHourCandidates)
        let weekly = latestCodexCandidate(in: weeklyCandidates)
        guard !fiveHourCandidates.isEmpty || !weeklyCandidates.isEmpty else { return nil }
        guard fiveHour != nil || weekly != nil else { return nil }

        return LocalCodexQuota(
            fiveHourRemainingPercent: fiveHour?.remaining,
            weeklyRemainingPercent: weekly?.remaining,
            weeklyResetAt: weekly?.resetAt,
            updatedAt: max(fiveHour?.date ?? .distantPast, weekly?.date ?? .distantPast)
        )
    }

    private struct Candidate {
        let limitID: String?
        let remaining: Int
        let date: Date
        let resetAt: Date?
    }

    private struct Window {
        let duration: Int?
        let remaining: Int
        let resetAt: Date?
    }

    private static func latestCodexCandidate(in candidates: [Candidate]) -> Candidate? {
        let exactCodex = candidates.filter { $0.limitID == "codex" }
        let compatible = exactCodex.isEmpty
            ? candidates.filter { $0.limitID == nil }
            : exactCodex
        return compatible.max { $0.date < $1.date }
    }

    private static func window(_ value: Any?) -> Window? {
        guard let object = value as? [String: Any],
              let used = object["used_percent"] as? NSNumber,
              used.doubleValue.isFinite else { return nil }
        let duration = (object["window_minutes"] as? NSNumber)?.intValue
        let resetAt = (object["resets_at"] as? NSNumber).flatMap {
            let ts = $0.doubleValue
            return ts.isFinite && ts > 0 && ts <= 253_402_300_799 ? Date(timeIntervalSince1970: ts) : nil
        }
        let remaining = Int(min(100.0, max(0.0, (100 - used.doubleValue).rounded())))
        return Window(duration: duration, remaining: remaining, resetAt: resetAt)
    }

    private static func files(in root: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else { return [] }
        return enumerator.compactMap { item in
            guard let url = item as? URL, url.pathExtension == "jsonl" else { return nil }
            return url
        }
    }

    private static func tailData(for file: URL) -> Data? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", #"tail -n 40 -- "$1" | /opt/homebrew/bin/rg '"type":"token_count"'"#, "codex-local-quota", file.path]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return data
        } catch {
            return nil
        }
    }

    private static func parseDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }
}
