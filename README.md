<div align="center">

<img src="Docs/screenshots/panel-dark.png" width="260" alt="用量助手深色面板预览" />
&nbsp;&nbsp;&nbsp;&nbsp;
<img src="Docs/screenshots/panel-light.png" width="260" alt="用量助手浅色面板预览" />

# 用量助手（Usage Assistant）

**原生 macOS 菜单栏与刘海屏多服务用量总览工具**

一个轻量原生玻璃面板，同屏掌握 **Codex**、**Muse** 与 **Clash Verge Rev（VPN 订阅）** 的实时剩余额度、重置倒计时与流量余量。

[![Platform](https://img.shields.io/badge/macOS-13%2B%20(Apple%20Silicon)-000000?logo=apple&logoColor=white)](https://github.com/aibinzhang712/Agent-Usage-Monitoring-open/releases)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](Package.swift)
[![Version](https://img.shields.io/badge/Release-v1.5.23-2ea44f)](https://github.com/aibinzhang712/Agent-Usage-Monitoring-open/releases/latest)
[![License](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](LICENSE)

**简体中文** · [English](README.en.md)

</div>

---

## 界面预览

> 所有预览图均由离线测试夹具原生渲染生成，不包含真实账号或订阅数据。

### 刘海屏模式（MacBook 实体刘海无缝融合）

| 常驻轮播（每 8 秒切换） | 悬停速览（额度圆环与数据时效） |
| :---: | :---: |
| <img src="Docs/screenshots/notch-compact.png" width="260" alt="刘海屏常驻轮播" /> | <img src="Docs/screenshots/notch-peek.png" width="420" alt="刘海屏悬停速览" /> |

<div align="center">
  <img src="Docs/screenshots/notch-expanded.png" width="560" alt="刘海屏展开用量总览" />
  <br />
  <sub>点击刘海展开完整三服务用量总览，支持单项重试、切换账号与直达设置</sub>
</div>

---

## 核心特性

- **一屏三服务总览**：390 × 600 pt 原生 SwiftUI / AppKit 玻璃面板（macOS 26+ 使用单层 `NSGlassEffectView`，旧版 macOS 自动优雅回退），同屏查看 Codex（5 小时 / 每周额度）、Muse 订阅余量与 Clash Verge Rev VPN 剩余流量及到期日。
- **菜单栏 / 刘海屏自由切换**：
  - **菜单栏模式**：悬停 0.35 秒展开或点击切换，关闭面板后**零后台用量轮询**；支持跟随系统、浅色、深色三种外观。
  - **刘海屏模式**：纯黑表面无缝贴合 MacBook 实体摄像头刘海（避让摄像头占位、覆盖物理圆角接缝），支持常驻轮播、悬停展开圆环速览、点击查看详情；外接无刘海显示器或合盖时自动回退菜单栏，回到内置刘海屏后自动恢复。
- **低占用与智能刷新调度**：
  - 三项服务各自独立维护成功时间、60 秒缓存、请求去重与指数退避（30s → 60s → 120s → 240s → 300s），手动“刷新全部”跳过普通缓存与退避但严格遵守服务端冷却期。
  - 额度重置约 5 秒后自动补查；隐藏待机状态采用事件驱动监听、关闭自动尺寸测量与隐藏时间线，日常待机 CPU 占用接近 0%。
- **可选的 Codex 任务工作状态指示**：默认关闭；开启后以只读增量方式监听 `~/.codex/sessions` 与 `~/.codex/archived_sessions` 日志，按“等你回复（红）> 正在运行（绿）> 已完成（紫）> 空闲”聚合显示状态点，同时兼容 CLI 与 Hooks。
- **隐私优先、纯本地零遥测**：不引入任何第三方 Swift 依赖包，不收集或上传任何统计数据；所有账号会话与订阅元数据仅驻留本机，按服务与账号严格隔离。

完整版本演进见 [更新记录 (CHANGELOG.md)](CHANGELOG.md)。

---

## 快速安装

### 方式一：直接下载预编译安装包（推荐）

前往 [GitHub Releases](https://github.com/aibinzhang712/Agent-Usage-Monitoring-open/releases/latest) 下载最新版本（Apple Silicon / macOS 13+）：

- `Usage-Assistant-1.5.23-arm64.dmg`（推荐，拖入 `Applications` 即可使用）
- `Usage-Assistant-1.5.23-arm64.zip`
- `SHA256SUMS.txt`（下载后可用 `shasum -a 256 -c SHA256SUMS.txt` 校验完整性）

> **关于 macOS 临时签名（Gatekeeper）提示**
>
> 本开源版本目前使用本机临时签名（Ad-hoc Signing），尚未购买 Apple Developer ID 证书与公证。从网络下载并拖入「应用程序」后，首次打开若系统提示“无法验证开发者”或“已损坏”，可在终端执行以下任一方式放行：
> ```bash
> xattr -cr /Applications/用量助手.app
> ```
> 或前往 **系统设置 → 隐私与安全性** 点击“仍要打开”。如对二进制有顾虑，可直接通过下方源码自行编译打包。

启动后点击面板左下角齿轮进入设置，即可开启 **登录时自动启动**（通过原生 `SMAppService.mainApp` 管理）。

### 方式二：从源码构建

**环境要求**：运行需要 macOS 13+（Apple Silicon 已实机验证）；从源码编译需要 **Swift 6** 及包含 **macOS 26+ SDK** 的 Xcode 工具链（已通过 macOS 27 SDK 验证）。

```bash
git clone https://github.com/aibinzhang712/Agent-Usage-Monitoring-open.git
cd Agent-Usage-Monitoring-open

# 1. 编译 Release 可执行文件
./build.command

# 2. （可选）打包独立 macOS App 安装包（生成 dist/installers/*.dmg 与 *.zip）
./package-app.command

# 3. （可选）安装全局 CLI 兼容命令与旧版 LaunchAgent 自启
./install-global-command.command
./install-autostart.command
# 移除 LaunchAgent 自启：
./uninstall-autostart.command
```

---

## 服务连接与隐私说明

三项服务彼此独立，任一服务未配置或失败均不影响另外两项正常展示。

### 1. Codex
- 依赖本机已登录的官方 Codex CLI（优先查找 `/Applications/ChatGPT.app` 或 `/Applications/Codex.app` 内置 CLI，也可通过环境变量 `CODEX_TRAFFIC_LIGHT_CODEX_BIN` 指定绝对路径）。
- 仅通过短生命周期的本地 `codex app-server --stdio` 调用 `account/rateLimits/read` 读取 5 小时与每周剩余额度（初始化超时 8s、读取超时 12s，结束后立即回收子进程），不发起模型推理请求，不保存或复制登录凭据。

### 2. Muse
- 点击面板中 Muse 区域的“连接账号”，在本应用独立的 WebKit 窗口完成 `muse.ai` 登录；登录态仅保存在本应用专属的 WebKit 存储中，**绝不读取** Chrome、Safari、Muse.app 或系统钥匙串中的凭据。
- 查询使用网站 Settings 的订阅 Server Action（非公开稳定 API），内置旧版 `static/chunks/` 与新版 `static/immutable/chunks/` 双路径发现、action ID 缓存与部署变更 404 自动重试，Cookie 仅发往 `muse.ai` 根路径与订阅接口，不发给公开脚本请求。
- 切换账号时自动清理旧账号缓存；原样保留服务端 token 数值文案，不做猜测换算。

### 3. VPN 订阅（Clash Verge Rev）
- 仅以**只读方式**读取本机 `~/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/profiles.yaml` 中当前激活的远程订阅元数据，**不修改**任何客户端或代理配置。
- 向原订阅 HTTPS 地址请求 `subscription-userinfo` 响应头，收到响应头后立即取消正文传输，不下载或落盘节点列表；订阅 URL 与凭据仅驻留内存，不记录日志、不随安装包分发。
- 优先通过本机 Clash 混合代理端口发起请求并支持瞬断重试与回退；网络失败时在应用缓存与 Clash 本地缓存间选取时间戳较新的有效数据并明确标注缓存来源与错误原因。

---

## Codex 工作状态识别（可选）

默认关闭，可在设置中随时开启或关闭（关闭后立即停止文件监听，不影响额度读取）。

| Codex 任务状态 | 菜单栏状态点 | 说明 |
| :--- | :--- | :--- |
| **等你回复** | 红色呼吸点 | 触发权限确认、输入请求或明确等待用户回复 |
| **正在运行** | 绿色呼吸点 | 任务执行中 |
| **已完成** | 紫色常亮点 | 本轮任务结束（10 分钟后自动过期） |
| **空闲** | 仅三柱图标 | 无活跃任务 |

- 多会话按 **等待 > 运行 > 完成 > 空闲** 聚合；采用 vnode 监听 + FSEvents + 1 秒元数据兜底，文件内容未变时不重复读取解析。
- 支持通过 `codex-light-mxp` CLI 与 [Docs/hooks.example.toml](Docs/hooks.example.toml) 兼容接入：

```bash
codex-light-mxp --task demo working
codex-light-mxp --task demo waiting
codex-light-mxp --task demo done
codex-light-mxp --task demo idle
codex-light-mxp --json status
codex-light-mxp clear
codex-light-mxp quit
```

状态默认存储于 `~/Library/Application Support/CodexTrafficLight/state.json`（可通过 `CODEX_TRAFFIC_LIGHT_STATE_PATH` 与 `CODEX_PULSE_SESSION_ROOT` 隔离测试路径）。

---

## 测试与验证

项目包含 62 项核心单元测试及完整的离线/原生渲染/刘海动效回归脚本（不访问真实账号或真实网络）：

```bash
# 运行完整离线回归套件（构建 + 62 项核心测试 + Muse/VPN/面板/刘海/刷新调度/105 帧动效检查）
./Tests/check_usage_overview.command

# 运行日志监听实时性与轮询兜底集成测试
python3 Tests/session_monitor_runtime.py

# 打包后验证独立 App 资源、签名、系统库依赖与隔离运行生命周期
./package-app.command
python3 Tests/packaged_app.py dist/installers/Usage-Assistant-1.5.23-arm64.zip
```

> 说明：源码工程目录与底层 CLI 保留 `CodexTrafficLightMXP` / `codex-light-mxp` 历史标识，以保持已有用户状态路径、Bundle ID（`com.codex.traffic-light-mxp`）与 WebKit 登录态的平滑兼容；对外展示名称统一为「用量助手」。

---

## 致谢与许可证

- **源码许可证**：[Apache License 2.0](LICENSE)（完整上游与第三方版权声明见 [NOTICE](NOTICE)）。
- **上游项目**：本项目基于 [lb08111/codex-pulse](https://github.com/lb08111/codex-pulse) 深度定制，完整保留 Apache-2.0 许可证与上游 Git 历史。
- **界面与资源致谢**：
  - 额度分区、Muse 接口研究与服务矢量轮廓参考/引用自 [steipete/CodexBar](https://github.com/steipete/CodexBar)（MIT 许可全文随资源打包于 [CodexBar-artwork-LICENSE.txt](Sources/CodexTrafficLightApp/Resources/CodexBar-artwork-LICENSE.txt)），图标来源详情见 [SOURCE.md](Sources/CodexTrafficLightApp/Resources/SOURCE.md)。
  - 刘海屏额度圆环与三层交互参考 [notch-limits](https://github.com/matheusm/notch-limits) 与 [CodexIsland](https://github.com/ericjypark/codex-island)，由本项目使用原生 SwiftUI / AppKit 独立实现。
- **商标声明**：OpenAI / Codex、Muse、Clash Verge Rev 等商标与标识均归各自所有者所有。本项目为独立开源工具，与上述服务商无官方从属关系。

欢迎通过 [Issues](https://github.com/aibinzhang712/Agent-Usage-Monitoring-open/issues) 反馈问题或提交 Pull Request（详见 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [SECURITY.md](SECURITY.md)）。
