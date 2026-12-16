import Foundation
import CodexTrafficLightCore

func testVPNSubscriptionMetadata() throws {
    let yaml = #"""
    current: active
    items:
    - uid: inactive
      type: remote
      name: Other
      url: https://example.invalid/other
      extra:
        upload: 1000
        download: 1000
        total: 100000
    - uid: active
      type: remote
      name: 'AI 云边'
      url: "https://example.invalid/sub?token=fixture"
      selected:
      - name: VPN
        now: ignored
      extra:
        upload: 100
        download: 200
        total: 644245094400
        expire: 1797047232
      updated: 1794460407
      option:
        allow_auto_update: true
    """#
    let profile = try VPNSubscriptionProfile.current(from: yaml)
    try expectEqual(profile.name, "AI 云边", "must choose current remote subscription")
    try expectEqual(profile.id, "active", "nested lists must not become profiles")
    try expectEqual(profile.allowance?.used, 300, "upload plus download")
    try expectEqual(profile.allowance?.remaining, 644245094100, "remaining bytes")
    try expectEqual(profile.updatedAt, Date(timeIntervalSince1970: 1794460407), "cache timestamp is source update, not read time")
    try expectEqual(VPNAllowance.bytes(644245094400), "600.00 GB", "match provider binary unit")
    try expectEqual(VPNAllowance.bytes(0), "0 B", "zero bytes")
    try expectEqual(profile.subscriptionURL?.scheme, "https", "valid remote subscription URL")
    let blocked = try VPNSubscriptionProfile.current(from: yaml.replacingOccurrences(of: "https://example.invalid/sub", with: "http://example.invalid/sub"))
    try expectEqual(blocked.subscriptionURL, nil, "do not transmit subscription credential over plaintext HTTP")
    do { _ = try VPNSubscriptionProfile.current(from: yaml.replacingOccurrences(of: "current: active", with: "current: missing")); throw TestFailure(description: "wrong account fallback") }
    catch VPNSubscriptionError.noActiveSubscription {}
}

func testVPNUsageHeaders() throws {
    let usage = try VPNAllowance.parse(header: "Upload=100; download=200; total=1000; expire=0")
    try expectEqual(usage.used, 300, "parse case-insensitive userinfo fields")
    try expectEqual(usage.remainingPercent, 70, "remaining percent")
    try expectEqual(usage.expiresAt, nil, "zero means no expiry, not 1970")
    let over = try VPNAllowance.parse(header: "upload=900; download=200; total=1000")
    try expectEqual(over.remaining, 0, "over limit cannot become negative or overflow")
    for header in ["upload=0;download=0;total=0", "upload=-1;download=0;total=100", "upload=18446744073709551615;download=1;total=100", "upload=0;download=0;total=100;expire=-1", "upload=0;download=0;total=100;expire=18446744073709551615", ""] {
        do { _ = try VPNAllowance.parse(header: header); throw TestFailure(description: "invalid VPN quota accepted") }
        catch VPNSubscriptionError.invalidUsage {}
    }
}
