import Foundation
import Darwin

/// Uses only the configured loopback HTTP/mixed listener. Never changes Clash's nodes, rules or global mode.
public struct ClashProxyEndpoint: Equatable, Sendable {
    public let port: Int
    public init?(port: Int) {
        guard (1...65535).contains(port) else { return nil }
        self.port = port
    }

    public var configuration: URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [
            "HTTPEnable": 1, "HTTPProxy": "127.0.0.1", "HTTPPort": port,
            "HTTPSEnable": 1, "HTTPSProxy": "127.0.0.1", "HTTPSPort": port
        ]
        return config
    }

    /// Read top-level listener metadata only. Nested proxy node ports are never candidates.
    public static func parse(_ text: String) -> Self? {
        var ports: [String: Int] = [:]
        for line in text.components(separatedBy: .newlines) {
            guard line.first?.isWhitespace == false, let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon])
            guard key == "mixed-port" || key == "port" || key == "verge_mixed_port" else { continue }
            let value = line[line.index(after: colon)...].split(separator: "#", maxSplits: 1).first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) ?? ""
            if let port = Int(value), (1...65535).contains(port) { ports[key] = port }
        }
        return (ports["mixed-port"] ?? ports["port"] ?? ports["verge_mixed_port"]).flatMap(Self.init(port:))
    }

    public static func discover(directory: URL? = nil,
                                reachable: @Sendable (Int) -> Bool = { Self.isListening(port: $0) }) -> Self? {
        let directory = directory ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/io.github.clash-verge-rev.clash-verge-rev")
        // Generated runtime configuration first; the other two are fallbacks for client versions.
        for name in ["clash-verge.yaml", "config.yaml", "verge.yaml"] {
            guard let text = try? String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8),
                  let endpoint = parse(text), reachable(endpoint.port) else { continue }
            return endpoint
        }
        return nil
    }

    /// Nonblocking loopback-only check, bounded to 150ms. Runs outside the main actor.
    public static func isListening(port: Int) -> Bool {
        guard (1...65535).contains(port) else { return false }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { return false }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(port).bigEndian
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if connected == 0 { return true }
        guard errno == EINPROGRESS else { return false }
        var descriptor = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        guard poll(&descriptor, 1, 150) > 0 else { return false }
        var error: Int32 = 0
        var length = socklen_t(MemoryLayout<Int32>.size)
        return getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0 && error == 0
    }
}

public enum VPNSubscriptionTransport {
    /// Explicit CONNECT sends the subscription hostname to Clash; it avoids relying on the app's TUN/fake-IP path.
    /// On a temporary failure, the existing single retry switches to the system route instead of repeating the same path.
    public static func read(_ url: URL) async throws -> VPNAllowance {
        let endpoint = await Task.detached(priority: .utility) { ClashProxyEndpoint.discover() }.value
        if let endpoint {
            return try await VPNHeaderProbe.read(url, configuration: endpoint.configuration,
                                                 fallbackConfiguration: .ephemeral)
        }
        return try await VPNHeaderProbe.read(url)
    }
}
