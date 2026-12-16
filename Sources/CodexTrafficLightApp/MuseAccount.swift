import Cocoa
import WebKit
import CodexTrafficLightCore

/// A dedicated first-party login. Does not read Muse.app/Chrome cookies or the Keychain.
@MainActor
final class MuseAccount: NSObject, ObservableObject, NSWindowDelegate, WKUIDelegate {
    @Published private(set) var snapshot: MuseUsageSnapshot?
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var needsSignIn = true
    private let reader = MuseUsageReader()
    private let store: WKWebsiteDataStore
    private var loginWindow: NSWindow?
    private var webView: WKWebView?
    private var generation = 0
    private var task: Task<Void, Never>?
    private var refreshPolicy = UsageRefreshPolicy()
    private let now: @Sendable () -> Date
    private let readOverride: (@Sendable (String) async throws -> MuseUsageSnapshot)?

    init(store: WKWebsiteDataStore? = nil, snapshot: MuseUsageSnapshot? = nil,
         now: @escaping @Sendable () -> Date = { Date() },
         readUsage: (@Sendable (String) async throws -> MuseUsageSnapshot)? = nil) {
        self.now = now; self.readOverride = readUsage
        self.store = store ?? .default()
        self.snapshot = snapshot
        self.needsSignIn = snapshot == nil
        super.init()
    }

    func nextAutomaticRefresh(at date: Date, interval: TimeInterval) -> Date? {
        loading || loginWindow != nil ? nil : refreshPolicy.nextDate(now: date, lastSuccess: snapshot?.fetchedAt, interval: interval)
    }
    func allowingAutomaticDate(_ date: Date) -> Date { refreshPolicy.allowingAutomaticDate(date) }

    func refresh(force: Bool = false, bypassCache: Bool = false) {
        guard loginWindow == nil, !loading, refreshPolicy.permits(now: now(), lastSuccess: snapshot?.fetchedAt, force: force, bypassCache: bypassCache) else { return }
        loading = true
        error = nil
        let version = generation
        task = Task { [weak self] in
            guard let self else { return }
            defer { if self.generation == version { self.loading = false; self.task = nil } }
            let cookies = await self.store.httpCookieStore.allCookies()
            guard self.generation == version else { return }
            let valid = cookies.filter {
                let domain = $0.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return (domain == "muse.ai") && $0.path == "/" && ($0.expiresDate.map { $0 > Date() } ?? true)
            }
            let cookie = HTTPCookie.requestHeaderFields(with: valid)["Cookie"] ?? ""
            do {
                let value: MuseUsageSnapshot
                if let readOverride = self.readOverride { value = try await readOverride(cookie) }
                else { value = try await self.reader.read(cookie: cookie) }
                guard self.generation == version else { return }
                self.snapshot = value
                self.refreshPolicy.succeeded()
                self.needsSignIn = false
            } catch {
                guard self.generation == version else { return }
                let cooldown: TimeInterval? = (error as? MuseUsageError).flatMap { if case .server(429) = $0 { return 300 }; return nil }
                self.refreshPolicy.failed(now: self.now(), serverDelay: cooldown)
                if case MuseUsageError.signInRequired = error {
                    self.needsSignIn = true
                    self.snapshot = nil // Never present the old account as the signed-in account.
                }
                self.error = (error as? MuseUsageError)?.errorDescription ?? "Muse 查询超时或网络不可用，点击重试"
            }
        }
    }

    func connect() {
        if let loginWindow { loginWindow.makeKeyAndOrderFront(nil); return }
        generation += 1
        task?.cancel(); task = nil; loading = false
        // A login/account switch invalidates previously fetched identity and usage.
        snapshot = nil; needsSignIn = true; error = nil
        refreshPolicy.succeeded()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.uiDelegate = self
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 720),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "连接 Muse · 登录完成后点击下方按钮"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let content = NSView()
        let button = NSButton(title: "完成登录并刷新用量", target: self, action: #selector(finishLogin))
        button.bezelStyle = .rounded
        for view in [web, button] { view.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(view) }
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: content.topAnchor), web.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: content.trailingAnchor), web.bottomAnchor.constraint(equalTo: button.topAnchor, constant: -12),
            button.centerXAnchor.constraint(equalTo: content.centerXAnchor), button.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12)
        ])
        window.contentView = content
        loginWindow = window; webView = web
        web.load(URLRequest(url: URL(string: "https://muse.ai/")!))
        window.center(); NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil)
    }

    @objc private func finishLogin() { loginWindow?.close() }

    func windowWillClose(_ notification: Notification) {
        webView?.stopLoading(); webView?.uiDelegate = nil
        webView = nil; loginWindow = nil
        refresh(force: true)
    }

    // Keep authentication popups inside the same first-party login window and cookie store.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }
}
