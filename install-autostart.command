#!/bin/zsh
# Modified in this fork on 2026-10-29; see README.md.
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
PLIST="$HOME/Library/LaunchAgents/com.codex.traffic-light-mxp.plist"
APP_DIR="$DIR/dist/CodexTrafficLightApp.app"

"$DIR/build.command"
BUILD_DIR="$(cd "$DIR" && swift build -c release --show-bin-path)"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BUILD_DIR/CodexTrafficLightApp" "$APP_DIR/Contents/MacOS/CodexTrafficLightApp"
chmod +x "$APP_DIR/Contents/MacOS/CodexTrafficLightApp"
ditto "$BUILD_DIR/CodexTrafficLightMXP_CodexTrafficLightApp.bundle" "$APP_DIR/Contents/Resources/CodexTrafficLightMXP_CodexTrafficLightApp.bundle"
cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.codex.traffic-light-mxp</string>
  <key>CFBundleName</key><string>用量助手</string>
  <key>CFBundleDisplayName</key><string>用量助手</string>
  <key>CFBundleExecutable</key><string>CodexTrafficLightApp</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

mkdir -p "$HOME/Library/LaunchAgents"

sed "s#__APP_PATH__#$APP_DIR/Contents/MacOS/CodexTrafficLightApp#g" \
  "$DIR/com.codex.traffic-light-mxp.plist.template" > "$PLIST"

launchctl unload "$PLIST" >/dev/null 2>&1 || true
launchctl load "$PLIST"

echo "Autostart installed: $PLIST"
