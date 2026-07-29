#!/bin/zsh
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
PLIST="$HOME/Library/LaunchAgents/com.codex.traffic-light-mxp.plist"
APP_DIR="$DIR/dist/CodexTrafficLightApp.app"

"$DIR/build.command"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$DIR/.build/release/CodexTrafficLightApp" "$APP_DIR/Contents/MacOS/CodexTrafficLightApp"
chmod +x "$APP_DIR/Contents/MacOS/CodexTrafficLightApp"
mkdir -p "$HOME/Library/LaunchAgents"

sed "s#__APP_PATH__#$APP_DIR/Contents/MacOS/CodexTrafficLightApp#g" \
  "$DIR/com.codex.traffic-light-mxp.plist.template" > "$PLIST"

launchctl unload "$PLIST" >/dev/null 2>&1 || true
launchctl load "$PLIST"

echo "Autostart installed: $PLIST"
