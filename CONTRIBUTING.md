# Contributing to Usage Assistant / 贡献指南

Thank you for your interest in contributing to **Usage Assistant**!

感谢你对「用量助手」开源项目的关注与支持！

---

## Development Environment / 开发环境

- **Runtime**: macOS 13+ (Apple Silicon recommended)
- **Build Toolchain**: Swift 6 with Xcode / macOS 26+ SDK
- **Zero External Swift Dependencies**: The project intentionally uses only Apple system frameworks (`SwiftUI`, `AppKit`, `WebKit`, `ServiceManagement`, `Foundation`). Please avoid adding third-party Swift packages unless discussed in an issue first.

---

## Local Verification Workflow / 本地验证流程

Before opening a Pull Request, please run the offline verification suite:

```bash
# 1. Build release binaries & run all 62 core tests + UI/notch/refresh regressions
./Tests/check_usage_overview.command

# 2. Run isolated session monitor runtime & polling-fallback integration test
python3 Tests/session_monitor_runtime.py

# 3. (If packaging, resources, or app startup changed) Verify packaged bundle
./package-app.command
python3 Tests/packaged_app.py dist/installers/Usage-Assistant-*-arm64.zip
```

Keep temporary build outputs (`work/`, `dist/`, `.build/`) out of Git commits (they are ignored via `.gitignore`).

---

## Privacy & Security Hygiene / 隐私与代码红线

- **Never commit real credentials or personal data**: No real cookies, tokens, VPN subscription URLs, Clash node lists, local `/Users/<name>/...` paths, or real account screenshots.
- **Use synthetic fixtures**: All automated tests and preview renders must rely strictly on offline fixtures (e.g., `https://example.invalid/...`, synthetic token/byte figures) without touching live user accounts.
- **Preserve backward compatibility**: Keep the Bundle ID (`com.codex.traffic-light-mxp`), default state path, and `codex-light-mxp` / `codex-light-hook-mxp` CLI contracts compatible unless a breaking change is explicitly approved.
- **Respect third-party licenses**: Do not copy proprietary code or unlicensed artwork; follow `LICENSE` (Apache-2.0) and `NOTICE`.

---

## Submitting Pull Requests / 提交规范

1. Fork this repository and create a descriptive feature or fix branch from `main`.
2. Keep commits focused and follow [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`, `docs:`, `test:`, `refactor:`).
3. Include a clear description of the problem, solution, and verification results (screenshots or test logs if UI/behavior changed).
4. Ensure `git diff --check` is clean before submitting.
