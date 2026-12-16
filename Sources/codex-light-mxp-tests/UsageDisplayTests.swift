import Foundation
import Darwin
import CodexTrafficLightCore

func testUsageDisplayWindows() throws {
    let data = Data(#"{"rateLimits":{"limitId":"other","primary":{"usedPercent":99,"windowDurationMins":300}},"rateLimitsByLimitId":{"codex":{"planType":"plus","primary":{"usedPercent":28.5,"windowDurationMins":10080,"resetsAt":1800000000},"secondary":{"usedPercent":22,"windowDurationMins":300,"resetsAt":1799000000}}}}"#.utf8)
    let result = try UsageDisplaySnapshot.parse(data)
    try expectEqual(result.fiveHour?.remaining, 78, "five-hour selected by duration")
    try expectEqual(result.weekly?.remaining, 71.5, "weekly preserves fractional quota")
    try expectEqual(result.weekly?.resetsAt, Date(timeIntervalSince1970: 1800000000), "reset preserved")
    try expectEqual(result.plan, "plus", "plan retained")
    let partial = try UsageDisplaySnapshot.parse(Data(#"{"rateLimits":{"limitId":"codex","primary":{"usedPercent":110,"windowDurationMins":10080}}}"#.utf8))
    try expectEqual(partial.fiveHour, nil, "absent quota stays absent")
    try expectEqual(partial.weekly?.remaining, 0, "clamp server quota")
    do {
        _ = try UsageDisplaySnapshot.parse(Data(#"{"rateLimits":{"limitId":"other","primary":{"usedPercent":1,"windowDurationMins":300}}}"#.utf8))
        throw TestFailure(description: "alternate bucket accepted")
    } catch is CodexAppServerQuotaError {}

    // Regression checks for invalid resetsAt, NaN/extreme percents, and noisy JSONL prefix lines.
    let badReset = try UsageDisplaySnapshot.parse(Data(#"{"rateLimits":{"limitId":"codex","primary":{"usedPercent":10,"windowDurationMins":300,"resetsAt":0},"secondary":{"usedPercent":20,"windowDurationMins":10080,"resetsAt":9e15}}}"#.utf8))
    try expectEqual(badReset.fiveHour?.resetsAt, nil, "zero resetsAt must be ignored")
    try expectEqual(badReset.weekly?.resetsAt, nil, "out-of-range resetsAt must be ignored")
    let invalidExtract = QuotaExtractor.extract(from: Data(#"{"five_hour_remaining_percent":"NaN","weekly_remaining_percent":"inf"}"#.utf8))
    try expectEqual(invalidExtract == nil, true, "non-finite string percents must be rejected without crashing")
    let hugeMapped = try CodexAppServerQuotaMapper.quotaValues(from: Data(#"{"rateLimits":{"limitId":"codex","primary":{"usedPercent":1e100,"windowDurationMins":300},"secondary":{"usedPercent":-1e100,"windowDurationMins":10080}}}"#.utf8))
    try expectEqual(hugeMapped.fiveHourRemainingPercent, 0, "extreme positive usedPercent clamps safely to 0")
    try expectEqual(hugeMapped.weeklyRemainingPercent, 100, "extreme negative usedPercent clamps safely to 100")
    let noisy = Data("warning: stray stdout log\n{\"id\":2,\"result\":{\"ok\":true}}\n".utf8)
    let msgs = try CodexAppServerJSONRPCLineCodec.decodeMessages(from: noisy)
    let okResult = try CodexAppServerJSONRPCLineCodec.resultData(forID: 2, in: msgs)
    try expectEqual(String(data: okResult, encoding: .utf8), "{\"ok\":true}", "non-JSON noise line must not hide valid JSON-RPC response")
}

func testQuotaTransportReapsChild() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("pulse-transport-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let script = root.appendingPathComponent("server")
    let pidFile = root.appendingPathComponent("pid")
    let scriptText = """
    #!/usr/bin/python3
    import sys,json,os,signal,time
    open(\(String(reflecting: pidFile.path)),'w').write(str(os.getpid()))
    signal.signal(signal.SIGTERM,signal.SIG_IGN)
    for line in sys.stdin:
        q=json.loads(line)
        if 'id' in q:
            sys.stderr.write('x'*100000);sys.stderr.flush()
            print(json.dumps({'id':q['id'],'result':{}}),flush=True)
    time.sleep(10)
    """
    try scriptText.write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    _ = try ProcessCodexAppServerTransport(codexBinary: script.path, initializeTimeout: 2, rateLimitsTimeout: 2).readRateLimits()
    let pid = Int32(try String(contentsOf: pidFile, encoding: .utf8))!
    try expectEqual(kill(pid, 0), -1, "child should be reaped even when SIGTERM ignored")
    try expectEqual(errno, ESRCH, "child must no longer exist")
    try "#!/usr/bin/python3\nimport time\ntime.sleep(10)\n".write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    let start = Date()
    do {
        _ = try ProcessCodexAppServerTransport(codexBinary: script.path, initializeTimeout: 0.2, rateLimitsTimeout: 0.2).readRateLimits()
        throw TestFailure(description: "timeout was not propagated")
    } catch is CodexAppServerQuotaError {}
    try expect(Date().timeIntervalSince(start) < 2, "timeout must be bounded")
    // Explicit server errors should fail immediately instead of looking like a hanging request.
    for failedID in [1, 2] {
        try """
        #!/usr/bin/python3
        import sys,json
        for line in sys.stdin:
            q=json.loads(line)
            if 'id' not in q:continue
            if q['id']==\(failedID):
                print(json.dumps({'id':q['id'],'error':{'code':-32000,'message':'not authenticated'}}),flush=True)
            else:print(json.dumps({'id':q['id'],'result':{}}),flush=True)
        """.write(to: script, atomically: true, encoding: .utf8)
        let errorStart = Date()
        do {
            _ = try ProcessCodexAppServerTransport(codexBinary: script.path, initializeTimeout: 4, rateLimitsTimeout: 4).readRateLimits()
            throw TestFailure(description: "server error was not propagated")
        } catch let error as CodexAppServerQuotaError {
            guard case .appServerReturnedError = error else {
                throw TestFailure(description: "explicit server error became timeout")
            }
        }
        try expect(Date().timeIntervalSince(errorStart) < 2, "server error must not wait for timeout")
    }
}

func probeUsage() throws {
    let binary = ProcessInfo.processInfo.environment["CODEX_TRAFFIC_LIGHT_CODEX_BIN"] ?? "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
    let start = Date()
    let result = try UsageDisplaySnapshot.parse(ProcessCodexAppServerTransport(codexBinary: binary, initializeTimeout: 8, rateLimitsTimeout: 12).readRateLimits())
    print(String(data: try JSONEncoder().encode(result), encoding: .utf8)!)
    print("fetch_ms=\(Int(Date().timeIntervalSince(start) * 1000))")
}

func testResetCountdown() throws {
    let now = Date(timeIntervalSince1970: 1_000)
    func label(_ seconds: Double) -> String? {
        QuotaResetCountdown.label(until: now.addingTimeInterval(seconds), now: now)
    }
    try expectEqual(label(-1), nil, "expired reset is not a countdown")
    try expectEqual(label(0), nil, "boundary does not show zero minutes")
    try expectEqual(label(1), "1分钟后", "round up subminute countdown")
    try expectEqual(label(60), "1分钟后", "one minute")
    try expectEqual(label(3599), "1小时后", "minute rounding at hour boundary")
    try expectEqual(label(3600), "1小时后", "one hour")
    try expectEqual(label(5940), "1小时39分后", "short window keeps minute detail")
    try expectEqual(label(86400), "1天后", "one day")
    try expectEqual(label(6 * 86400 + 21 * 3600), "6天21小时后", "weekly window keeps days and hours")
    try expectEqual(label(7 * 86400), "7天后", "whole week")
}
