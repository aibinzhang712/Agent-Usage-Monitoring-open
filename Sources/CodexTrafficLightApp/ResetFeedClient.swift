import Foundation

struct ResetUpdate: Equatable, Sendable {
    let date: Date
    let relativeTime: String
    let text: String
    let link: URL?

    var chineseText: String {
        let lower = text.lowercased()
        if lower.contains("hello people of sol") && lower.contains("reset usage limits") {
            return "大家好，我已为所有 ChatGPT Work 和 Codex 用户重置使用限制。同时，GPT-5.6 Sol 的使用限制也有更新。"
        }
        if lower.contains("back at the laptop") && lower.contains("reset") {
            return "我回到电脑前了，已经为所有付费 Codex 和 ChatGPT Work 用户重置使用限制。今天是个好日子！"
        }
        if lower.contains("almost global outage") || lower.contains("we learn. we reset") {
            return "我们已经为所有 Codex 和 ChatGPT Work 用户重置使用限制。此前发生了接近全球范围的故障，目前已经恢复。"
        }
        if lower.contains("reset usage limits") || lower.contains("usage limits") {
            return "已为 Codex 和 ChatGPT Work 用户重置使用限制。"
        }
        return "Tibo 发布了新的 Codex 使用限制动态。"
    }
}

final class ResetFeedClient {
    private let endpoint = URL(string: "https://codex-resets.com/")!
    private var task: URLSessionDataTask?

    func fetch(completion: @escaping @Sendable ([ResetUpdate]) -> Void) {
        task?.cancel()
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 20
        request.setValue("CodexTrafficLightMXP/1.0", forHTTPHeaderField: "User-Agent")
        task = URLSession.shared.dataTask(with: request) { data, _, _ in
            let updates = data.flatMap { Self.parse(html: $0) } ?? []
            DispatchQueue.main.async { completion(updates) }
        }
        task?.resume()
    }

    nonisolated private static func parse(html data: Data) -> [ResetUpdate] {
        guard let html = String(data: data, encoding: .utf8) else { return [] }
        let itemPattern = #"<li class="log-item">(.*?)</li>"#
        guard let itemRegex = try? NSRegularExpression(pattern: itemPattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let itemMatches = itemRegex.matches(in: html, range: NSRange(html.startIndex..., in: html))

        let dateRegex = try? NSRegularExpression(pattern: #"data-datetime="([^"]+)""#)
        let textRegex = try? NSRegularExpression(pattern: #"<p class="log-item-text">(.*?)</p>"#, options: [.dotMatchesLineSeparators])
        let linkRegex = try? NSRegularExpression(pattern: #"<a class="log-item-link" href="([^"]+)""#)

        return itemMatches.prefix(5).compactMap { match in
            guard let range = Range(match.range(at: 1), in: html) else { return nil }
            let item = String(html[range])
            guard let dateString = firstCapture(dateRegex, in: item),
                  let date = Self.parseDate(dateString),
                  let rawText = firstCapture(textRegex, in: item) else { return nil }
            let text = decodeHTML(rawText).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
            let link = firstCapture(linkRegex, in: item).flatMap(URL.init(string:))
            return ResetUpdate(date: date, relativeTime: relativeTime(from: date), text: text, link: link)
        }
    }

    nonisolated private static func parseDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    nonisolated private static func firstCapture(_ regex: NSRegularExpression?, in string: String) -> String? {
        guard let regex else { return nil }
        let range = NSRange(string.startIndex..., in: string)
        guard let match = regex.firstMatch(in: string, range: range), let capture = Range(match.range(at: 1), in: string) else { return nil }
        return String(string[capture])
    }

    nonisolated private static func decodeHTML(_ string: String) -> String {
        string.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    nonisolated private static func relativeTime(from date: Date) -> String {
        let seconds = max(0, Date().timeIntervalSince(date))
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟前" }
        if seconds < 86400 { return "\(Int(seconds / 3600)) 小时前" }
        return "\(Int(seconds / 86400)) 天前"
    }
}
