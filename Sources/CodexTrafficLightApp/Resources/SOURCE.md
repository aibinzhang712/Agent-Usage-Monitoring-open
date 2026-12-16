# 用量助手图标来源

自 1.4.6 起，App 图标使用用户提供的 `1792324346209-5ec8c602bb.icns`，按原文件复制。
SHA-256：`ec360b8ccbf7d5bba322148c1d7614b3fb2368a28c732268806b38ca1f8147c4`。
菜单栏继续使用本项目原创三柱图标，由 `StatusBarController.swift` 绘制，此次未改动。

1.4.0–1.4.5 的原创应用图标由 `Tools/create-usage-icon.swift` 生成，工具保留供历史追溯。

## 历史资源

以下是保留在源码中的历史来源记录；当前界面不再渲染 Codex 标志。

# Icon source

CodexOfficial.svg is copied without path changes from the installed official OpenAI desktop app:
/Applications/ChatGPT.app/Contents/Resources/app.asar → /webview/assets/codex_new-f14177b03534.svg

Extracted 2026-10-29. Earlier versions rendered these vector paths in the system label color; the current app uses the original three-bar menu icon instead. OpenAI/Codex marks belong to OpenAI. This utility is a local customization, not an official OpenAI application.

The historical AppIcon.icns (replaced in 1.4.6) was supplied by the user on 2026-11-09
(`Codex_OpenAi_jYEZtNAKwa_icns-35ec9e2bf2.icns`), copied unchanged.


## 用量服务矢量标识（1.5.1）

- Codex：OpenAI 结形标识，来自 CodexBar `Sources/CodexBar/Resources/ProviderIcon-codex.svg`。
- Muse：muse.ai 的字标，来自 CodexBar `Sources/CodexBar/Resources/ProviderIcon-museai.svg`（不是 Meta Muse 的无限环标识）。
- 来源仓库：https://github.com/steipete/CodexBar ，路径数据按 SVG 原始轮廓转换为 SwiftUI Path，保持等比并按实际轮廓边界居中。
- CodexBar MIT 许可全文随资源打包，见 `CodexBar-artwork-LICENSE.txt`；商标权属于各服务所有者。
- 1.5.3 起，刘海内 Codex 使用本项目绘制的无外框命令标记，完整窗口保留上述品牌轮廓；Muse 字标保留。
- VPN 使用本项目绘制的上下行流量箭头，不再使用地球经纬线或盾牌。
