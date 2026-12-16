import Foundation

public enum VPNSubscriptionError: Error, LocalizedError {
    case missingClient, noActiveSubscription, invalidUsage, unavailable, missingUsageHeader
    case network(Int)
    case http(Int, retryAfter: TimeInterval?)

    public var errorDescription: String? {
        switch self {
        case .missingClient: "未找到 Clash Verge 订阅"
        case .noActiveSubscription: "当前配置没有可读取的远程订阅"
        case .invalidUsage: "订阅服务返回的额度格式异常"
        case .missingUsageHeader: "订阅服务未提供流量额度"
        case .unavailable: "暂时无法读取订阅信息"
        case .network(let code):
            switch code {
            case NSURLErrorTimedOut: "连接超时"
            case NSURLErrorNotConnectedToInternet: "网络尚未连接"
            case NSURLErrorNetworkConnectionLost: "网络连接中断"
            case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: "订阅域名解析失败"
            case NSURLErrorCannotConnectToHost: "无法连接订阅服务器"
            case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted,
                 NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateHasUnknownRoot:
                "订阅服务器安全连接失败"
            default: "订阅网络连接失败（\(code)）"
            }
        case .http(let code, _):
            switch code {
            case 401, 403: "订阅访问被拒绝，请检查订阅是否有效"
            case 404, 410: "订阅地址已失效或变更"
            case 429: "请求过于频繁，请稍后再试"
            case 500...599: "订阅服务商暂时繁忙（\(code)）"
            default: "订阅请求失败（HTTP \(code)）"
            }
        }
    }

    /// Retry only temporary failures, once. Authentication, rate limits and bad payloads are not retried.
    public var transientRetryDelay: TimeInterval? {
        switch self {
        case .network(let code) where [NSURLErrorTimedOut, NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed,
             NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost, NSURLErrorNotConnectedToInternet].contains(code):
            return 1
        case .http(let code, let after) where [408, 500, 502, 503, 504].contains(code):
            guard (after ?? 1) <= 3 else { return nil }
            return max(1, after ?? 1)
        default: return nil
        }
    }

    public var retryCooldown: TimeInterval? {
        if case .http(429, let after) = self { return max(60, after ?? 60) }
        if case .http(_, let after?) = self { return max(1, after) }
        return nil
    }
}

public struct VPNAllowance: Equatable, Sendable {
    public let upload: UInt64
    public let download: UInt64
    public let total: UInt64
    public let expiresAt: Date?
    public var used: UInt64 { upload + download }
    public var remaining: UInt64 { total > used ? total - used : 0 }
    public var remainingPercent: Double { min(100, max(0, Double(remaining) / Double(total) * 100)) }

    public static func parse(_ fields: [String: String]) throws -> Self {
        guard let upload = fields["upload"].flatMap(UInt64.init),
              let download = fields["download"].flatMap(UInt64.init),
              let total = fields["total"].flatMap(UInt64.init), total > 0,
              !upload.addingReportingOverflow(download).overflow else { throw VPNSubscriptionError.invalidUsage }
        let expires: Date?
        if let text = fields["expire"] {
            guard let seconds = UInt64(text), seconds <= 253402300799 else { throw VPNSubscriptionError.invalidUsage }
            expires = seconds == 0 ? nil : Date(timeIntervalSince1970: Double(seconds))
        } else { expires = nil }
        return Self(upload: upload, download: download, total: total, expiresAt: expires)
    }

    public static func parse(header: String) throws -> Self {
        var fields: [String: String] = [:]
        for part in header.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1)
            if pair.count == 2 {
                fields[pair[0].trimmingCharacters(in: .whitespaces).lowercased()] = pair[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return try parse(fields)
    }

    /// Match Clash's binary traffic units. All values are byte counts, never tokens.
    public static func compactGB(_ bytes: UInt64) -> String {
        let gb = bytes / (1 << 30)
        if gb == 0 && bytes > 0 { return "<1" }
        if gb >= 10000 { return String(bytes / (1 << 40)) + "T" }
        return String(gb)
    }

    public static func bytes(_ value: UInt64) -> String {
        let number = Double(value)
        for (unit, size) in [("TB", pow(1024.0, 4)), ("GB", pow(1024.0, 3)), ("MB", pow(1024.0, 2)), ("KB", 1024.0)] {
            if number >= size { return String(format: "%.2f %@", locale: Locale(identifier: "en_US_POSIX"), number / size, unit) }
        }
        return "\(value) B"
    }
}

public struct VPNSubscriptionProfile: Sendable {
    public let id: String
    public let name: String
    public let allowance: VPNAllowance?
    public let updatedAt: Date?
    // This URL may contain a subscription credential. Never log, persist, or display it.
    public let subscriptionURL: URL?

    /// Narrow reader for Clash Verge profiles.yaml metadata, not the node/config YAML.
    /// Only the selected remote item is returned. Nested selected-node lists are ignored.
    public static func current(from text: String) throws -> Self {
        guard text.utf8.count <= 2 * 1024 * 1024 else { throw VPNSubscriptionError.noActiveSubscription }
        func scalar(_ raw: String) -> String {
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.hasPrefix("\""), let data = ("[" + s + "]").data(using: .utf8),
               let values = try? JSONSerialization.jsonObject(with: data) as? [String], let value = values.first { return value }
            if s.hasPrefix("'"), s.hasSuffix("'"), s.count >= 2 { return String(s.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'") }
            return s
        }
        var current: String?
        var items: [[String: String]] = []
        var item: [String: String]?
        var baseIndent: Int?
        var inExtra = false
        for line in text.components(separatedBy: .newlines) {
            let indent = line.prefix(while: { $0 == " " }).count
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if indent == 0, trimmed.hasPrefix("current:") { current = scalar(String(trimmed.dropFirst(8))) }
            if trimmed.hasPrefix("- uid:"), baseIndent == nil || indent == baseIndent {
                if let item { items.append(item) }
                baseIndent = indent
                item = ["uid": scalar(String(trimmed.dropFirst(6)))]
                inExtra = false
                continue
            }
            guard item != nil, let baseIndent, let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = String(trimmed[..<colon])
            let value = scalar(String(trimmed[trimmed.index(after: colon)...]))
            if indent == baseIndent + 2 {
                inExtra = key == "extra"
                if ["type", "name", "url", "updated"].contains(key) { item?[key] = value }
            } else if inExtra, indent == baseIndent + 4, ["upload", "download", "total", "expire"].contains(key) {
                item?["extra." + key] = value
            }
        }
        if let item { items.append(item) }
        guard let current, let selected = items.first(where: { $0["uid"] == current && $0["type"] == "remote" }) else {
            throw VPNSubscriptionError.noActiveSubscription
        }
        let fields = Dictionary(uniqueKeysWithValues: selected.filter { $0.key.hasPrefix("extra.") }.map { (String($0.key.dropFirst(6)), $0.value) })
        let url = selected["url"].flatMap(URL.init(string:)).flatMap { $0.scheme == "https" && $0.host != nil ? $0 : nil }
        return Self(id: current, name: selected["name"].flatMap { $0 == "null" ? nil : $0 } ?? "VPN 订阅",
                    allowance: try? VPNAllowance.parse(fields),
                    updatedAt: selected["updated"].flatMap(Double.init).flatMap { $0.isFinite && $0 > 0 ? Date(timeIntervalSince1970: $0) : nil },
                    subscriptionURL: url)
    }

    public static func local() throws -> Self {
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/profiles.yaml")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { throw VPNSubscriptionError.missingClient }
        return try current(from: text)
    }
}

/// Stops the subscription request after its HTTP headers, so node credentials are not downloaded.
public final class VPNHeaderProbe: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<VPNAllowance, Error>?
    private var session: URLSession?
    public static func read(_ url: URL, configuration: URLSessionConfiguration? = nil,
                            fallbackConfiguration: URLSessionConfiguration? = nil) async throws -> VPNAllowance {
        do { return try await readOnce(url, configuration: configuration) }
        catch let error as VPNSubscriptionError {
            let proxyAuthentication: Bool
            switch error {
            case .http(407, _), .network(NSURLErrorUserAuthenticationRequired), .network(NSURLErrorUserCancelledAuthentication):
                proxyAuthentication = fallbackConfiguration != nil
            default: proxyAuthentication = false
            }
            guard let delay = error.transientRetryDelay ?? (proxyAuthentication ? 0 : nil) else { throw error }
            try await Task.sleep(for: .seconds(delay))
            try Task.checkCancellation()
            return try await readOnce(url, configuration: fallbackConfiguration ?? configuration)
        }
    }

    private static func readOnce(_ url: URL, configuration: URLSessionConfiguration?) async throws -> VPNAllowance {
        try Task.checkCancellation()
        guard url.scheme == "https", url.host != nil else { throw VPNSubscriptionError.unavailable }
        let probe = VPNHeaderProbe()
        return try await withCheckedThrowingContinuation { continuation in
            probe.continuation = continuation
            let configuration = configuration?.copy() as? URLSessionConfiguration ?? .ephemeral
            configuration.timeoutIntervalForRequest = 15
            configuration.timeoutIntervalForResource = 20
            configuration.httpCookieStorage = nil
            configuration.waitsForConnectivity = true
            let session = URLSession(configuration: configuration, delegate: probe, delegateQueue: nil)
            probe.session = session
            var request = URLRequest(url: url)
            request.setValue("clash-verge/v2.0", forHTTPHeaderField: "User-Agent")
            session.dataTask(with: request).resume()
        }
    }
    public func urlSession(_ session: URLSession, task: URLSessionTask,
                           willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                           completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(request.url?.scheme == "https" ? request : nil)
    }
    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                           completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        let result: Result<VPNAllowance, Error> = Result {
            guard let http = response as? HTTPURLResponse else { throw VPNSubscriptionError.unavailable }
            guard (200..<300).contains(http.statusCode) else {
                let retryAfter: TimeInterval?
                if let raw = http.value(forHTTPHeaderField: "Retry-After") {
                    if let seconds = Double(raw), seconds.isFinite, seconds >= 0 { retryAfter = seconds }
                    else {
                        let formatter = DateFormatter()
                        formatter.locale = Locale(identifier: "en_US_POSIX")
                        formatter.timeZone = TimeZone(secondsFromGMT: 0)
                        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
                        retryAfter = formatter.date(from: raw).map { max(0, $0.timeIntervalSinceNow) }
                    }
                } else { retryAfter = nil }
                throw VPNSubscriptionError.http(http.statusCode, retryAfter: retryAfter)
            }
            guard let header = http.value(forHTTPHeaderField: "subscription-userinfo") else { throw VPNSubscriptionError.missingUsageHeader }
            return try VPNAllowance.parse(header: header)
        }
        let pending = continuation; continuation = nil
        pending?.resume(with: result)
        completionHandler(.cancel)
        session.invalidateAndCancel()
        self.session = nil
    }
    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let pending = continuation; continuation = nil
        pending?.resume(throwing: VPNSubscriptionError.network((error as NSError?)?.code ?? 0))
        session.invalidateAndCancel()
        self.session = nil
    }
}
