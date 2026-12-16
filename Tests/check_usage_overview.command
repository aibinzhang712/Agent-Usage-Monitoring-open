#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
./build.command
BUILD_DIR="$(swift build -c release --show-bin-path)"
mkdir -p work
"$BUILD_DIR/codex-light-mxp-tests"
swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore \
  Tests/muse_usage_reader.swift -o work/muse-reader-check
work/muse-reader-check
swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore \
  Sources/CodexTrafficLightApp/VPNUsageSection.swift Sources/CodexTrafficLightApp/ServiceGlyph.swift Tests/vpn_usage_model.swift -o work/vpn-check
work/vpn-check
swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore \
  Sources/CodexTrafficLightApp/VPNUsageSection.swift Sources/CodexTrafficLightApp/ServiceGlyph.swift Tests/vpn_network_recovery.swift -o work/vpn-recovery-check
work/vpn-recovery-check
swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore \
  Tests/vpn_proxy_routes.swift -o work/vpn-routes-check
work/vpn-routes-check
SOURCES=(Sources/CodexTrafficLightApp/ServiceGlyph.swift Sources/CodexTrafficLightApp/UsagePanel.swift Sources/CodexTrafficLightApp/MuseAccount.swift Sources/CodexTrafficLightApp/MuseUsageSection.swift Sources/CodexTrafficLightApp/VPNUsageSection.swift)
swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore \
  "${SOURCES[@]}" Sources/CodexTrafficLightApp/UsagePanelWindow.swift Tests/usage_panel_model.swift -o work/panel-model-check
work/panel-model-check
swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore \
  "${SOURCES[@]}" Tests/panel_settings.swift -o work/settings-check
work/settings-check
swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore \
  "${SOURCES[@]}" Tests/overview_render.swift -o work/overview-render
work/overview-render work/overview

swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore \
  "${SOURCES[@]}" Sources/CodexTrafficLightApp/NotchUsage.swift Tests/notch_mode.swift -o work/notch-check
work/notch-check work/notch-preview
swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore \
  Sources/CodexTrafficLightApp/SessionLogMonitor.swift Tests/session_monitor_toggle.swift -o work/monitor-toggle-check
work/monitor-toggle-check

swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore \
  "${SOURCES[@]}" Sources/CodexTrafficLightApp/UsagePanelWindow.swift Sources/CodexTrafficLightApp/NotchUsage.swift \
  Sources/CodexTrafficLightApp/HoverPanelTrigger.swift Sources/CodexTrafficLightApp/StatusBarController.swift \
  Tests/display_mode_runtime.swift -o work/display-mode-runtime
work/display-mode-runtime

swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore Tests/refresh_policy.swift -o work/refresh-policy-check
work/refresh-policy-check
swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore "${SOURCES[@]}" Tests/refresh_scheduler.swift -o work/refresh-scheduler-check
work/refresh-scheduler-check

swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore Tests/usage_freshness.swift -o work/freshness-check
work/freshness-check

swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore \
  "${SOURCES[@]}" Sources/CodexTrafficLightApp/NotchUsage.swift Tests/notch_animation.swift -o work/notch-animation-check
work/notch-animation-check work/notch-animation
