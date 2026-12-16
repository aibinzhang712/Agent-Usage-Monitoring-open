# Security & Privacy Policy / 安全与隐私策略

## Supported Versions / 支持版本

| Version | Supported |
| :--- | :---: |
| `1.5.x` | ✅ |
| `< 1.5` | ❌ |

---

## Privacy Architecture / 隐私架构承诺

Usage Assistant is designed as a strictly local macOS utility:

- **Zero Telemetry**: The application sends no analytics, crash reports, or tracking events to any third-party or developer server.
- **Codex**: Invokes the locally installed official Codex CLI (`codex app-server --stdio`) and reads only local `~/.codex/sessions` / `~/.codex/archived_sessions` JSONL files (when activity monitoring is explicitly enabled). No account tokens are copied or stored.
- **Muse**: Uses an isolated, app-private `WKWebView` cookie store. It never reads cookies or credentials from Chrome, Safari, Muse.app, or the macOS Keychain. Cookies are scoped strictly to `muse.ai` root and subscription action requests, never sent to static chunk requests.
- **VPN (Clash Verge Rev)**: Reads `profiles.yaml` in read-only mode to fetch the `subscription-userinfo` HTTP response header and cancels the body immediately. Node lists are never downloaded or saved, and subscription URLs remain in memory only (never logged or bundled).

---

## Reporting a Vulnerability / 漏洞反馈

If you discover a security or privacy vulnerability (such as credential leakage, unsafe subprocess execution, or unintended data transmission):

1. **Please do NOT post sensitive details publicly** (such as real subscription URLs, cookies, or account logs) in public GitHub Issues.
2. Prefer reporting privately via GitHub **Security Advisories** (**Security → Advisories → Report a vulnerability**) on this repository.
3. Include affected version, macOS version, minimal reproduction steps, and expected vs. actual behavior.

We will review and respond as promptly as possible.
