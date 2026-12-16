import Foundation

public enum UserInputRequest {
    /// Conservative fallback for plain-text requests. A question mark alone is never a waiting signal.
    public static func isExplicit(in text: String) -> Bool {
        var inCode = false
        return text.components(separatedBy: .newlines).contains { line in
            let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("```") { inCode.toggle(); return false }
            guard !inCode, !line.hasPrefix(">"), !line.isEmpty else { return false }
            let patterns = [
                "(?:^|[。！!；;：:\\n])\\s*(?:[-*]\\s*)?(?:请你?|麻烦你)(?:先|再)?[^。！？!?]{0,24}(?:确认|授权|回复|选择|提供|补充|上传|登录|发我)",
                "(?:^|[。！!；;：:\\n])\\s*(?:我还?|接下来还?)?需要你[^。！？!?]{0,24}(?:确认|授权|回复|选择|提供|补充|登录)",
                "(?:^|[。！!；;：:\\n])\\s*(?:我会?|目前|现在)?(?:等待你|等你)(?:回复|确认|授权|选择|提供|补充)",
                "^(?:\\*\\*)?(?:waiting for (?:your|user)|please (?:confirm|approve|reply|choose|provide)|I need you to)\\b"
            ]
            return patterns.contains { line.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
        }
    }
}
