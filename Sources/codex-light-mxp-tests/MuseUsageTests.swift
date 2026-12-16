import Foundation
import CodexTrafficLightCore

func testMuseUsageParsing() throws {
    let now = Date(timeIntervalSince1970: 100)
    let paid = #"""
0:{"a":"$@1"}
1:{"success":true,"subscription":{"tier":{"name":"Maximum"},"usage":{"percentUsed":3,"resetsAt":200},"usageRowValueLabel":"3% used (2.8B tokens left)","topupBalance":40000000,"topupRowValueLabel":"0% used (1B tokens left)"}}
"""#
    let snapshot = try MuseUsageSnapshot.parse(paid, now: now)
    try expectEqual(snapshot.remaining, 97, "Muse percent conversion")
    try expectEqual(snapshot.resetsAt, Date(timeIntervalSince1970: 200), "Muse reset seconds")
    try expectEqual(snapshot.plan, "Maximum", "Muse plan")
    try expectEqual(snapshot.tokenLabel, "2.8B tokens left", "preserve rounded token label")
    try expectEqual(snapshot.topupLabel, "0% used (1B tokens left)", "never treat credit balance as tokens")
    try expectEqual(snapshot.fetchedAt, now, "Muse fetch time")
    let free = try MuseUsageSnapshot.parse(#"{"success":true,"subscription":{"usage":{"percentUsed":28},"usageRowLabel":"Free plan","usageRowValueLabel":"28% used"}}"#)
    try expectEqual(free.remaining, 72, "free plan supported")
    try expectEqual(free.tokenLabel, nil, "free percent must not invent token count")
    try expectEqual(free.resetsAt, nil, "missing reset stays missing")
    for (used, expected) in [(-5, 100.0), (120, 0.0), (0, 100.0)] {
        let value = try MuseUsageSnapshot.parse("{\"success\":true,\"subscription\":{\"usage\":{\"percentUsed\":\(used)}}}")
        try expectEqual(value.remaining, expected, "clamp Muse percent")
    }
    for invalid in ["", "<html>login</html>", #"1:{"success":false,"subscription":{"usage":{"percentUsed":1}}}"#, #"1:{"success":true,"subscription":{"usage":{}}}"#] {
        do { _ = try MuseUsageSnapshot.parse(invalid); throw TestFailure(description: "invalid Muse payload accepted") }
        catch is MuseUsageError {} // Expected, including null/changed server contracts.
    }
}
