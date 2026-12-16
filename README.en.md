<div align="center">

<img src="Docs/screenshots/panel-dark.png" width="260" alt="Usage Assistant Dark Panel Preview" />
&nbsp;&nbsp;&nbsp;&nbsp;
<img src="Docs/screenshots/panel-light.png" width="260" alt="Usage Assistant Light Panel Preview" />

# Usage Assistant (用量助手)

**Native macOS Menu Bar & Notch Multi-Service Usage Monitor**

Monitor **Codex**, **Muse**, and **Clash Verge Rev (VPN subscription)** quotas, reset countdowns, and remaining bandwidth in a single native glass popover or MacBook notch overlay.

[![Platform](https://img.shields.io/badge/macOS-13%2B%20(Apple%20Silicon)-000000?logo=apple&logoColor=white)](https://github.com/aibinzhang712/Agent-Usage-Monitoring-open/releases)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](Package.swift)
[![Version](https://img.shields.io/badge/Release-v1.5.23-2ea44f)](https://github.com/aibinzhang712/Agent-Usage-Monitoring-open/releases/latest)
[![License](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](LICENSE)

[简体中文](README.md) · **English**

</div>

---

## Previews

> All preview images are rendered natively from synthetic offline fixtures and contain no real account or subscription data.

### MacBook Notch Mode

| Resident Carousel (rotates every 8s) | Hover Peek (progress rings & freshness) |
| :---: | :---: |
| <img src="Docs/screenshots/notch-compact.png" width="260" alt="Notch Resident Carousel" /> | <img src="Docs/screenshots/notch-peek.png" width="420" alt="Notch Hover Peek" /> |

<div align="center">
  <img src="Docs/screenshots/notch-expanded.png" width="560" alt="Notch Expanded Overview" />
  <br />
  <sub>Click the notch to expand the full three-service usage overview with per-service retry, account switch, and settings</sub>
</div>

---

## Features

- **Unified Three-Service Overview**: A native 390 × 600 pt SwiftUI / AppKit glass panel (single-layer `NSGlassEffectView` on macOS 26+, graceful `.popover` fallback on earlier macOS) displaying Codex 5-hour/weekly quotas, Muse allowance, and Clash Verge Rev VPN traffic & expiration.
- **Menu Bar & Notch Display Modes**:
  - **Menu Bar Mode**: Opens on 0.35s hover or click with **zero background quota polling** once closed; supports System, Light, and Dark appearances.
  - **Notch Mode**: Pure-black surface blending seamlessly with MacBook hardware notches (camera safe-area exclusion and corner seam coverage). Features resident carousel rotation, hover-to-peek rings, click-to-expand details, and automatic fallback to menu bar on external/non-notch displays.
- **Low Overhead & Smart Refresh Scheduling**:
  - Per-service freshness timestamps, 60-second success caching, in-flight request deduplication, and capped exponential backoff (30s → 300s). Manual "Refresh All" bypasses local cache and backoff while strictly respecting provider rate-limit cooldowns.
  - Automatic follow-up check ~5 seconds after quota reset timestamps; event-driven hover & hidden-state teardown keep idle CPU usage near 0%.
- **Optional Codex Activity Indicator**: Off by default. When enabled, monitors `~/.codex/sessions` and `~/.codex/archived_sessions` JSONL logs incrementally in read-only mode to show aggregated task status dots (`Waiting` red > `Working` green > `Done` purple > `Idle`), with CLI and Codex Hooks compatibility.
- **Privacy-First & Zero Third-Party Packages**: Built purely with Apple system frameworks and Swift 6. Zero telemetry, zero analytics, and strict local credential isolation.

See [CHANGELOG.md](CHANGELOG.md) for full release history (in Chinese).

---

## Installation

### Option 1: Download Prebuilt App (Recommended)

Download the latest Apple Silicon build (macOS 13+) from [GitHub Releases](https://github.com/aibinzhang712/Agent-Usage-Monitoring-open/releases/latest):

- `Usage-Assistant-1.5.23-arm64.dmg` (drag `用量助手.app` into `Applications`)
- `Usage-Assistant-1.5.23-arm64.zip`
- `SHA256SUMS.txt` (verify with `shasum -a 256 -c SHA256SUMS.txt`)

> **Ad-Hoc Code Signing / Gatekeeper Note**
>
> Prebuilt binaries are currently ad-hoc signed without an Apple Developer ID certificate or Apple notarization. After copying to `/Applications`, if macOS blocks the first launch, clear the quarantine attribute or allow it in **System Settings → Privacy & Security**:
> ```bash
> xattr -cr /Applications/用量助手.app
> ```
> You can also audit and build the app locally from source below.

Enable **Launch at Login** (managed natively via `SMAppService.mainApp`) from the gear settings view inside the panel.

### Option 2: Build from Source

**Requirements**: macOS 13+ runtime (tested on Apple Silicon); building from source requires **Swift 6** with a **macOS 26+ SDK** toolchain (verified on macOS 27 SDK).

```bash
git clone https://github.com/aibinzhang712/Agent-Usage-Monitoring-open.git
cd Agent-Usage-Monitoring-open

# 1. Build release binaries
./build.command

# 2. (Optional) Package standalone macOS DMG & ZIP in dist/installers/
./package-app.command

# 3. (Optional) Install CLI helpers or legacy LaunchAgent autostart
./install-global-command.command
./install-autostart.command
./uninstall-autostart.command
```

---

## Service Integrations & Privacy

Each service runs independently; missing or failing services never block the others.

### 1. Codex
- Uses your locally signed-in Codex CLI (auto-discovered from `/Applications/ChatGPT.app`, `/Applications/Codex.app`, Homebrew/local paths, or `CODEX_TRAFFIC_LIGHT_CODEX_BIN`).
- Spawns a short-lived local `codex app-server --stdio` subprocess to invoke `account/rateLimits/read` (8s init / 12s read timeout, immediately terminated afterward). Never triggers model inference or copies account tokens.

### 2. Muse
- Click "Connect Account" in the Muse section to sign in to `muse.ai` inside the app's own isolated `WKWebView` store. **Never reads** cookies or credentials from Chrome, Safari, Muse.app, or the macOS Keychain.
- Queries the website Settings subscription Server Action (supporting both legacy `static/chunks/` and `static/immutable/chunks/` discovery, action ID caching, and automatic rediscovery on deploy 404). Cookies are only sent to `muse.ai` root and action endpoints, never to public chunk requests.

### 3. VPN Subscription (Clash Verge Rev)
- Reads `~/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/profiles.yaml` **read-only** to inspect the currently selected remote profile metadata. Never modifies Clash or system proxy settings.
- Queries the profile's HTTPS endpoint solely for the `subscription-userinfo` response header and cancels the response body immediately — node lists are never downloaded or stored. Subscription URLs stay strictly in memory and are never logged or bundled.

---

## CLI & Hooks Compatibility

Historical package/CLI identifiers (`CodexTrafficLightMXP`, `codex-light-mxp`, `codex-light-hook-mxp`, bundle ID `com.codex.traffic-light-mxp`) are preserved for smooth state, preferences, and WebKit session continuity.

```bash
codex-light-mxp --task demo working
codex-light-mxp --task demo waiting
codex-light-mxp --task demo done
codex-light-mxp --task demo idle
codex-light-mxp --json status
codex-light-mxp clear
codex-light-mxp quit
```

See [Docs/hooks.example.toml](Docs/hooks.example.toml) for Codex hook integration. State defaults to `~/Library/Application Support/CodexTrafficLight/state.json` (overridable via `CODEX_TRAFFIC_LIGHT_STATE_PATH` and `CODEX_PULSE_SESSION_ROOT`).

---

## Testing & Verification

All automated tests run offline against synthetic fixtures without touching live accounts or real subscriptions:

```bash
# Full offline & native rendering verification suite (62 core tests + UI/notch/refresh regressions)
./Tests/check_usage_overview.command

# Live file-watcher & polling fallback integration test (isolated temp directory)
python3 Tests/session_monitor_runtime.py

# Relocated standalone app bundle verification (resources, ad-hoc signature, system-only dylibs, lifecycle)
./package-app.command
python3 Tests/packaged_app.py dist/installers/Usage-Assistant-1.5.23-arm64.zip
```

---

## Credits & License

- **License**: [Apache License 2.0](LICENSE). Full attribution notices are in [NOTICE](NOTICE).
- **Upstream**: Customized fork of [lb08111/codex-pulse](https://github.com/lb08111/codex-pulse), preserving Apache-2.0 licensing and upstream Git history.
- **Design & Artwork References**:
  - Quota layout, Muse action research, and service icon paths reference/adapt [steipete/CodexBar](https://github.com/steipete/CodexBar) (MIT license bundled at [CodexBar-artwork-LICENSE.txt](Sources/CodexTrafficLightApp/Resources/CodexBar-artwork-LICENSE.txt); see [SOURCE.md](Sources/CodexTrafficLightApp/Resources/SOURCE.md)).
  - Notch rings and compact/peek/expanded interaction patterns are inspired by [notch-limits](https://github.com/matheusm/notch-limits) and [CodexIsland](https://github.com/ericjypark/codex-island), independently implemented in SwiftUI/AppKit.
- **Trademarks**: OpenAI / Codex, Muse, and Clash Verge Rev marks belong to their respective owners. This project is an independent open-source utility and is not affiliated with or endorsed by any of those services.

Contributions and issue reports are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md).
