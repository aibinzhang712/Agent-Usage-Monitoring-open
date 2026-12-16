import Foundation

public enum MuseUsageError: Error, LocalizedError {
    case signInRequired, accessDenied, interfaceChanged, server(Int)
    public var errorDescription: String? {
        switch self {
        case .signInRequired: "Muse 登录已失效，请重新连接账号"
        case .accessDenied: "Muse 拒绝访问，请在登录窗口完成验证后重试"
        case .interfaceChanged: "Muse 用量接口已变化，请稍后重试"
        case .server(let code): "Muse 查询失败（HTTP \(code)）"
        }
    }
}

/// Muse product allowance, not raw model input/output tokens.
public struct MuseUsageSnapshot: Equatable, Sendable {
    public let remaining: Double
    public let resetsAt: Date?
    public let plan: String
    public let tokenLabel: String?
    public let topupLabel: String?
    public let fetchedAt: Date

    public static func parse(_ text: String, now: Date = Date()) throws -> Self {
        struct Envelope: Decodable {
            struct Subscription: Decodable {
                struct Usage: Decodable { let percentUsed: Double; let resetsAt: Double? }
                struct Tier: Decodable { let name: String? }
                let usage: Usage
                let tier: Tier?
                let usageRowLabel: String?
                let usageRowValueLabel: String?
                let topupRowValueLabel: String?
            }
            let success: Bool?
            let subscription: Subscription?
        }
        // Accept both plain JSON fixtures and React Flight object rows; ignore unrelated rows.
        for line in text.components(separatedBy: .newlines) {
            let json: String
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("{") { json = line }
            else if let colon = line.firstIndex(of: ":"),
                    !line[..<colon].isEmpty,
                    line[..<colon].allSatisfy({ $0.isHexDigit }) { json = String(line[line.index(after: colon)...]) }
            else { continue }
            guard let data = json.data(using: .utf8),
                  let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
                  envelope.success == true, let sub = envelope.subscription,
                  sub.usage.percentUsed.isFinite else { continue }
            let reset = sub.usage.resetsAt.flatMap { $0.isFinite && $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
            // Preserve the server's rounded token wording. Never infer raw counts from percent or credits.
            let label = sub.usageRowValueLabel
            let tokens: String? = label.flatMap { value in
                guard let a = value.firstIndex(of: "("), let b = value.lastIndex(of: ")"), a < b else { return nil }
                return String(value[value.index(after: a)..<b])
            }
            return Self(remaining: min(100, max(0, 100 - sub.usage.percentUsed)), resetsAt: reset,
                        plan: sub.tier?.name ?? sub.usageRowLabel ?? "Muse", tokenLabel: tokens,
                        topupLabel: sub.topupRowValueLabel, fetchedAt: now)
        }
        throw MuseUsageError.interfaceChanged
    }
}

/// Reads the same subscription action as muse.ai Settings. Keeps credentials in memory only.
public actor MuseUsageReader {
    private var actionID: String?
    private let configuration: URLSessionConfiguration
    public init(configuration: URLSessionConfiguration = .ephemeral) { self.configuration = configuration }
    private static let origin = URL(string: "https://muse.ai/")!

    public func read(cookie: String) async throws -> MuseUsageSnapshot {
        guard !cookie.isEmpty else { throw MuseUsageError.signInRequired }
        // A transient connection failure must not turn a valid account into a signed-out account.
        for attempt in 0...1 {
            do { return try await readOnce(cookie: cookie) }
            catch let error as URLError where attempt == 0 && [URLError.timedOut, .networkConnectionLost,
                .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .notConnectedToInternet].contains(error.code) {
                try await Task.sleep(for: .seconds(1))
            }
        }
        throw MuseUsageError.interfaceChanged
    }

    private func readOnce(cookie: String) async throws -> MuseUsageSnapshot {
        let configuration = self.configuration.copy() as! URLSessionConfiguration
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 45
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        @Sendable func request(_ path: String, action: String? = nil) async throws -> (String, Int) {
            try Task.checkCancellation()
            guard let url = URL(string: path, relativeTo: Self.origin)?.absoluteURL,
                  url.scheme == "https", url.host == "muse.ai" else { throw MuseUsageError.interfaceChanged }
            var req = URLRequest(url: url)
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
            if path == "/" { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
            if let action {
                req.httpMethod = "POST"
                req.httpBody = Data("[{\"includeAgreement\":false}]".utf8)
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("text/x-component", forHTTPHeaderField: "Accept")
                req.setValue(action, forHTTPHeaderField: "Next-Action")
                req.setValue("https://muse.ai", forHTTPHeaderField: "Origin")
                req.setValue("same-origin", forHTTPHeaderField: "Sec-Fetch-Site")
                req.setValue("cors", forHTTPHeaderField: "Sec-Fetch-Mode")
                req.setValue("empty", forHTTPHeaderField: "Sec-Fetch-Dest")
            }
            let (data, response) = try await session.data(for: req)
            guard data.count <= 4 * 1024 * 1024, let response = response as? HTTPURLResponse else { throw MuseUsageError.interfaceChanged }
            let status = response.statusCode
            if status == 401 { throw MuseUsageError.signInRequired }
            if status == 403 { throw MuseUsageError.accessDenied }
            if (300..<400).contains(status) {
                let location = response.value(forHTTPHeaderField: "Location") ?? ""
                if location.contains("login") || location.contains("auth") { throw MuseUsageError.signInRequired }
                throw MuseUsageError.interfaceChanged
            }
            return (String(decoding: data, as: UTF8.self), status)
        }
        if let cached = actionID {
            let (body, status) = try await request("/", action: cached)
            if status == 200 {
                do { return try MuseUsageSnapshot.parse(body) }
                catch MuseUsageError.interfaceChanged { /* A deployment can return a new Flight/HTML response. */ }
            } else {
                let staleAction = body.localizedCaseInsensitiveContains("Server action not found")
                    || body.localizedCaseInsensitiveContains("Failed to find Server Action")
                guard status == 404 || ([400, 500].contains(status) && staleAction) else {
                    throw MuseUsageError.server(status)
                }
            }
            // Rediscover only once per read, including a cached action returning an invalid 200 payload.
            actionID = nil
        }
        let (html, status) = try await request("/")
        guard status == 200 else { throw MuseUsageError.server(status) }
        func matches(_ pattern: String, _ body: String, group: Int = 0) -> [String] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
            return regex.matches(in: body, range: NSRange(body.startIndex..., in: body)).compactMap {
                guard let range = Range($0.range(at: group), in: body) else { return nil }
                return String(body[range])
            }
        }
        // Bounded discovery through the public page's JS graph; prioritize Settings-related chunks.
        func paths(_ body: String) -> [String] {
            // Newer Next.js deployments put both entry and lazy chunks under immutable/.
            matches(#"static/(?:immutable/)?chunks/[\w~.\-]+\.js"#, body).map { "/_next/" + $0 }
        }
        var pending = paths(html)
        var seen = Set<String>()
        var combined = ""
        var bytes = 0
        let deadline = Date().addingTimeInterval(40)
        while !pending.isEmpty && seen.count < 128 && Date() < deadline {
            var batch: [String] = []
            while !pending.isEmpty && batch.count < 8 && seen.count < 128 {
                let path = pending.removeFirst()
                if seen.insert(path).inserted { batch.append(path) }
            }
            let results = try await withThrowingTaskGroup(of: (String, Int).self) { group in
                for path in batch { group.addTask { try await request(path) } }
                var values: [(String, Int)] = []
                for try await value in group { values.append(value) }
                return values
            }
            for (js, code) in results {
                guard code == 200 else { continue }
                bytes += js.utf8.count
                guard bytes <= 12 * 1024 * 1024 else { throw MuseUsageError.interfaceChanged }
                if let id = matches(#"["']([0-9a-f]{40,64})["'],[^"']{0,200}["']fetchSubscriptionAction["']"#, js, group: 1).first {
                    let (body, code) = try await request("/", action: id)
                    guard code == 200 else { throw MuseUsageError.server(code) }
                    let snapshot = try MuseUsageSnapshot.parse(body)
                    actionID = id
                    return snapshot
                }
                combined += "\n" + js
                // Turbopack's lazy Settings loader references dependencies outside the initial page.
                if let module = matches(#"\.A\((\d+)\)\.then\(\(\{[^}]*Settings"#, combined, group: 1).first,
                   let dependencies = matches("[,{\\[]" + module + #",\w+=>\{\w+\.v\(\w+=>Promise\.all\(\[([^\]]*)"#, combined, group: 1).first {
                    pending.insert(contentsOf: paths(dependencies).filter { !seen.contains($0) }, at: 0)
                }
                // Follow explicit chunk references as a fallback when the loader shape changes.
                pending.append(contentsOf: paths(js).filter { !seen.contains($0) && !pending.contains($0) }.prefix(128))
            }
        }
        throw MuseUsageError.interfaceChanged
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
