#!/bin/zsh
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR"
VERSION="${PULSE_PACKAGE_VERSION:-1.5.23}"
ARCH="$(uname -m)"
OUT="$DIR/dist/installers"
mkdir -p "$OUT"
STAGE="$(mktemp -d "$DIR/dist/package-stage.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
"$DIR/build.command"
BUILD_DIR="$(swift build -c release --show-bin-path)"
APP="$STAGE/用量助手.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers"
cp "$BUILD_DIR/CodexTrafficLightApp" "$APP/Contents/MacOS/"
cp "$BUILD_DIR/codex-light-mxp" "$BUILD_DIR/codex-light-hook-mxp" "$APP/Contents/Helpers/"
ditto "$BUILD_DIR/CodexTrafficLightMXP_CodexTrafficLightApp.bundle" "$APP/Contents/Resources/CodexTrafficLightMXP_CodexTrafficLightApp.bundle"
cp LICENSE "$APP/Contents/Resources/LICENSE"
cp Sources/CodexTrafficLightApp/Resources/SOURCE.md "$APP/Contents/Resources/Icon-source.md"
cp Sources/CodexTrafficLightApp/Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.codex.traffic-light-mxp</string>
<key>CFBundleName</key><string>用量助手</string>
<key>CFBundleDisplayName</key><string>用量助手</string>
<key>CFBundleExecutable</key><string>CodexTrafficLightApp</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$(date +%Y%m%d%H%M)</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSHumanReadableCopyright</key><string>Independent utility. Apache-2.0. OpenAI marks belong to OpenAI.</string>
</dict></plist>
PLIST
cat > "$STAGE/安装说明.txt" <<'NOTES'
用量助手 — macOS 菜单栏与刘海屏用量监测

安装
1. 将 用量助手.app 拖到 Applications（应用程序）。
2. 如果旧版正在运行，先从菜单栏点击“退出”，再双击新版 App。
3. 启动后在屏幕顶部菜单栏显示图标，不显示 Dock 图标或普通主窗口。
4. 点击面板左下角齿轮，在设置中使用“登录时自动启动”开关。
   开启后在登录 Mac 时自动运行；如系统要求允许，点击说明进入系统登录项。
   旧源码版本的启动项会在操作开关后移除，避免下次登录启动旧版本。

使用
• 鼠标在菜单栏图标停留约 0.35 秒后展开，点击也可展开。
• Codex、Muse 与 VPN 订阅用量在同一面板展示；点击“刷新全部”刷新额度。
• 点击 Muse 区域“连接账号”，在官方网页登录，完成后点击下方按钮。
• Muse 登录状态由本应用 WebKit 保存，不读取其他应用的登录凭据。
• VPN 自动读取 Clash Verge 当前订阅，向原订阅服务查询流量，不改代理配置。
• 点击外部关闭面板。
• 齿轮打开设置，可在“菜单栏”和“刘海屏”两种显示方式间自由切换，选择会自动记住。
• 刘海屏：每 8 秒轮播一项用量；在刘海区域悬停显示圆环与余量，点击查看完整用量，移开自动收起。
• 刘海余量数值下方分别显示更新时间、更新中或旧数据；停留在某项上查看完整数据时间与下一次自动检查。
• 完整用量窗口右上角提供“设置”与收起按钮，底部提供退出和刷新。
• 无刘海屏或合盖使用外接显示器时，自动回到菜单栏；返回内置屏后恢复刘海屏。
• 刘海屏启用时三项服务默认各自每 5 分钟更新；VPN 自动周期保持 5 分钟。
• 用量窗口保持打开时，Codex 与 Muse 每分钟检查更新；窗口关闭后恢复低频或停止（菜单栏模式）。
• AI 额度重置约 5 秒后补查，旧重置时间最多额外补查 3 次；失败按 30 秒至 5 分钟逐步退避。
• 手动“刷新全部”跳过普通缓存和退避，但仍遵守服务商限流冷却。
• “显示 Codex 工作状态”默认关闭，可随时开启；关闭后停止任务日志监听，不影响额度读取。
• 常规面板可选择跟随系统、浅色或深色；刘海屏固定纯黑以融入摄像头刘海。
• 设置中还可配置登录时自动启动。
• 设置中的“清理 Codex 失联任务”保留正常任务，不重置账号额度。
• Esc 从设置返回主面板，再按一次关闭。

运行条件
• Apple Silicon Mac（M 系列），macOS 13 或以上。
• Codex 额度需要本机已安装并登录 Codex / ChatGPT（默认安装在“应用程序”中），
  或已安装可用的 Codex CLI。读取的是当前 Mac 用户自己的会话与额度。
• VPN 用量需要本机 Clash Verge 的远程订阅，Muse 需要在本应用完成一次登录。
• 不需要源码、Swift、Xcode、Python，也不包含开发者的账号或个人数据。
• 未在 Intel Mac 或较旧 macOS 真机测试；本安装包不包含 Intel 版本。

签名说明
这是供本机和内部使用的临时签名版本，未做 Apple Developer ID 签名与公证。
下载或传到其他 Mac 后，系统可能提示无法验证开发者。
正式公开分发前需要使用开发者证书签名并完成 Apple 公证。

此工具不是 OpenAI 官方应用；第三方标识归其所有者所有。
源码保留 Apache-2.0 许可证。
NOTES
# Ad-hoc signing verifies bundle integrity but does not replace Developer ID notarization.
for binary in "$APP/Contents/Helpers/"*; do codesign --force --sign - "$binary"; done
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
plutil -lint "$APP/Contents/Info.plist"
ln -s /Applications "$STAGE/Applications"
DMG="$OUT/Usage-Assistant-$VERSION-$ARCH.dmg"
ZIP="$OUT/Usage-Assistant-$VERSION-$ARCH.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
hdiutil create -ov -volname "用量助手" -srcfolder "$STAGE" -format UDZO "$DMG"
shasum -a 256 "$DMG" "$ZIP" > "$OUT/SHA256SUMS.txt"
echo "Packaged: $DMG"
echo "App ZIP: $ZIP"
