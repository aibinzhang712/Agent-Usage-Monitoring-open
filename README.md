# 用量助手

macOS 菜单栏用量总览。一个面板同时查看 Codex、Muse 和当前 VPN 订阅，支持系统、浅色与深色外观。

当前版本：**1.5.23**（2026-11-16）。源码继续使用 CodexPulse 历史工程名，应用显示为「用量助手」。

## 功能概览

- 原生玻璃面板 390 × 600 pt，同屏查看 Codex 的 5 小时/每周额度、Muse 套餐用量和 VPN 流量/到期时间。
- 各服务独立加载、显示更新时间和错误；成功结果缓存 60 秒，点击“刷新全部”立即更新（服务商冷却期除外）。菜单栏模式关闭面板后没有定时用量轮询。
- 设置可自由选择“菜单栏”或“刘海屏”，即时生效并持久保存；默认沿用菜单栏入口。
- 刘海屏每 8 秒轮播 Codex、Muse 与 VPN，常驻 VPN 以整 GB 显示；在刘海区域悬停约 0.16 秒，在刘海高度内横向展开，显示 Codex、Muse、VPN 圆环与余量，移开后自动收回，点击查看三列用量详情。完整窗口右上角提供带文字的设置按钮和收起按钮；摄像头占位不放置界面内容。
- 显示器切换或无刘海屏时自动回退菜单栏；恢复内置刘海屏后自动恢复所选模式。刘海模式启动及每 5 分钟更新一次，共用现有缓存和去重；无刘海屏及睡眠时停止后台用量定时器。
- “显示 Codex 工作状态”默认关闭。开启后才监听任务日志并显示任务状态点/文案；关闭后立即停止监听，不影响任何用量查询。菜单栏悬停 0.35 秒展开、点击外部关闭的原交互保留。
- 设置支持跟随系统、浅色、深色、登录时自动启动与清理 Codex 失联任务。Esc 从设置返回，再按一次关闭。
- App 与面板右上角使用用户提供的图标；菜单栏保留原创三柱图标。

版本变化见 [更新记录](CHANGELOG.md)。

## 服务连接

Codex 额度需要本机已登录的 Codex CLI。程序优先查找官方桌面 App 内置 CLI，也可通过环境变量 `CODEX_TRAFFIC_LIGHT_CODEX_BIN` 指定可执行文件的绝对路径。Muse 与 VPN 的连接条件如下，三项服务各自独立。

### VPN 订阅

只读本机 Clash Verge Rev `profiles.yaml` 中当前远程订阅的元数据，不修改客户端或代理配置。
使用该订阅原有 HTTPS 地址查询 `subscription-userinfo` 响应头；在收到头部后取消正文传输，
不下载或保存节点列表。订阅凭据只在内存中使用，不展示、不记录到日志或随安装包分发。

显示上传加下载的已用流量、总量、剩余量和套餐到期时间。按服务商/Clash 的二进制字节口径显示 GB。
不把套餐到期日当成流量重置日，也不凭套餐总量推断实际套餐名称。
服务商请求失败时在应用缓存与当前 Clash 本地缓存中选取时间较新的有效数据，明确显示缓存标识、错误原因与原数据时间。
当前订阅或其 URL 变化时清除上一订阅的用量；当前配置不是远程订阅时不展示其他账号的数据。

### Muse

首次点击“连接账号”，在本应用 WebKit 窗口登录 muse.ai，完成后点击底部按钮。
登录状态保存在本应用的 WebKit 数据存储中，不读取 Muse.app、Chrome 或钥匙串中的登录凭据。
连接/切换账号时清除旧账号用量。Muse 登录后的实测需由用户完成首次登录。

读取网站 Settings 使用的订阅 Server Action，并非公开 API。缓存 action ID，网站更新造成 404 时重新发现并重试一次。
兼容旧版 `static/chunks/` 与新版 `static/immutable/chunks/` 脚本路径，包括延迟加载的设置依赖。
发现过程限制并发、扫描数、体积和时间。接口研究参考 [CodexBar 的 Muse 接入记录](https://github.com/steipete/CodexBar/issues/3797)，用 Swift 独立实现。
保留服务端 token 数值精度，仅翻译显示文案；不把百分比或内部余额换算成原始模型输入/输出 token。

### 更新兼容

保持现有 Bundle ID、状态路径及底层 CLI 名称，以继续使用已有外观偏好、Muse WebKit 登录与任务状态。
Swift 包、命令行工具和源码工程目录保留历史名称；用户可见的应用名与面板文案统一为「用量助手」。
项目基于 [lb08111/codex-pulse](https://github.com/lb08111/codex-pulse) 定制，保留 Apache-2.0 许可证与上游历史。

## 状态识别

此功能需要在设置中开启“显示 Codex 工作状态”，默认关闭。

| Codex 任务状态 | 菜单栏显示 |
| --- | --- |
| 等你回复 | 红色状态点呼吸 |
| 正在运行 | 绿色状态点呼吸 |
| 已完成 | 紫色状态点常亮 |
| 空闲 | 仅显示三柱图标 |

多会话按“等待 > 运行 > 完成 > 空闲”聚合。主图标静止，运行与等待的状态点由系统图层执行呼吸动画。完成紫点在本次进程中维持到下一轮任务开始，首次启动无任务时不显示状态点。

- 读取本机 `~/.codex/sessions` 与 `~/.codex/archived_sessions` 的 JSONL 会话记录，不修改会话文件，不读取账号令牌或私有数据库。
- 按真实会话 ID 汇总，记录原工作区；归档移动不会重复创建任务。
- 分别处理任务开始、用户消息、完成、中断、助手最终回复和输入请求。异步输入请求在后台继续工作时仍保持等待，收到用户回复后恢复运行。
- 最终回复有明确请求时可作为等待信号的补充；单独的问号不代表等待。自然语言回退仍有判断边界，结构化事件优先。
- 初次启动从每份近期记录的末尾向前寻找最近一轮，不固定截取 40 行/128 KB。大段原生工具输出只检查头部；后续只解析新增的完整行。
- 使用日志文件的 vnode 写入监听处理实时变化，FSEvents 辅助发现新文件。每 1 秒复查文件元数据作为独立兜底，合并连续事件，睡眠唤醒后立即复查；内容没变时不读取或解析日志。最多给最近 96 份日志分配文件监听，其他文件仍由每秒检查覆盖。
- 完成态 10 分钟过期。运行态连续 6 小时无日志活动、等待态连续 24 小时无日志活动后视为失联；长时间无日志的真实任务也可能触及此保守上限。
- “清空失联任务”重新核查会话并清理过期任务，保留仍正常运行或等待回复的任务。CLI `clear` 仍是显式清空全部任务。
- App、CLI 与 Hooks 通过文件锁串行更新状态，并以原子替换写入，避免并发丢失任务。内容没变时不写文件。

## 构建与安装

运行要求 macOS 13+；构建需要 Swift 6 及包含 macOS 26+ SDK 的工具链（本分支已用 macOS 27 SDK 验证）。macOS 26+ 使用原生玻璃，旧系统自动回退。

```bash
./build.command
./install-global-command.command
./install-autostart.command
```

底层兼容命令保持 `codex-light-mxp` 与 `codex-light-hook-mxp`。菜单栏程序只运行一个实例。

自启使用 `RunAtLoad` 与 `KeepAlive.SuccessfulExit=false`：登录时启动、异常退出时恢复，正常点击“退出”后保持关闭；下次登录或手动启动时恢复。移除自启运行 `./uninstall-autostart.command`。

## 独立 App 安装包

运行 `./package-app.command` 可生成 `dist/installers/Usage-Assistant-1.5.6-arm64.dmg` 和 App ZIP，包含完整资源、应用图标、许可证与可选 CLI 助手；终端用户不需要源码或编译工具。DMG 中将 App 拖入 Applications 后启动，旧版正在运行时应先退出旧版。齿轮设置页提供“登录时自动启动”开关，通过 macOS 的 `SMAppService.mainApp` 管理登录启动，显示系统实际状态；若需要系统允许，点击“前往系统设置”进入系统登录项。首次启动不自动开启；操作开关时会移除旧源码版本的 LaunchAgent 文件，避免下次登录启动旧版本。应用图标使用用户提供的 ICNS，来源和校验值见 [图标来源](Sources/CodexTrafficLightApp/Resources/SOURCE.md)。打包仅保留 DMG 和 ZIP，不额外留下散装 App，避免应用搜索重复。

当前包针对 Apple Silicon、最低部署版本 macOS 13；仅在当前 macOS 真机验证，尚未覆盖旧系统及 Intel。Codex 额度和任务功能依赖本机安装并登录的 Codex / ChatGPT；安装包不含开发者的账号、状态或会话数据。当前使用临时签名以校验完整性，没有 Developer ID 签名或 Apple 公证，正式公开分发仍需补齐证书与公证。

打包后运行 `python3 Tests/packaged_app.py dist/installers/Usage-Assistant-1.5.6-arm64.zip`，会把 App 移到临时目录，在最小环境中验证资源、签名、系统库依赖、隔离会话的开始/完成以及正常退出；不查询账号或改写真实任务。

## CLI / Hooks 兼容

```bash
codex-light-mxp --task demo working
codex-light-mxp --task demo done
codex-light-mxp --task demo waiting
codex-light-mxp --task demo idle
codex-light-mxp --json status
codex-light-mxp clear
codex-light-mxp quit
```

可使用 `--workspace <path>`，并用环境变量 `CODEX_TRAFFIC_LIGHT_STATE_PATH` 隔离状态文件；运行时集成测试还可用 `CODEX_PULSE_SESSION_ROOT` 指定隔离的 JSONL 日志目录。默认位置是 `~/Library/Application Support/CodexTrafficLight/state.json`；旁边的 `.lock` 和 `.app.lock` 分别用于事务和单实例控制。

如已有 Hooks 集成，可继续使用 `Docs/hooks.example.toml` 中的兼容命令。`UserPromptSubmit` / `PreToolUse` 表示运行，`PermissionRequest` 表示等待，`Stop` / `SubagentStop` 表示完成或明确等待。桌面日志的新事件会替代同一会话中较旧的 Hook 状态。

CLI 的 `quota` 子命令及旧状态中的 `quota` 字段保留兼容。菜单栏面板单独维护本次运行的额度缓存，不改任务状态文件：

- 展开面板时异步调用官方 `account/rateLimits/read`；成功后 60 秒内重复展开使用缓存；失败后遵守退避间隔，重新展开不会绕过退避；点击“刷新全部”可立即更新。
- 面板首次展开才创建，关闭后释放弹出窗口、视图和事件监听器，仅保留额度缓存；重新展开复用缓存策略。macOS 26+ 使用单层 `NSGlassEffectView`，旧系统回退 `.popover` 材质。服务区域使用轻量分区；底部按钮在悬停时提供交互反馈。没有叠加玻璃。支持悬停菜单栏图标 0.35 秒后展开，提前移开取消；点击图标切换、点击外部关闭和 Esc 关闭。悬停展开只触发一次，不因持续停留重复刷新。悬停展开后第一次点击图标保持面板打开，再次点击才关闭；直接点击在按下时打开，避免悬停计时和点击切换相互抵消。
- Codex 只允许一个查询并发；查询不发起模型任务；菜单栏模式关闭面板后没有额度轮询或常驻额度子进程；刘海模式常驻时每 5 分钟刷新。
- 查询使用短生命周期的本地 `codex app-server --stdio`，初始化最多 8 秒、额度读取最多 12 秒；成功、失败、超时都会关闭管道并回收子进程。
- 支持 5 小时、每周窗口、剩余比例和本地重置时间；日期旁显示距重置的小时/分钟或天/小时。倒计时仅在面板视图存在时每分钟本地更新，关闭即随视图释放；倒计时绘制不直接触发网络请求，网络由独立调度器控制。窗口缺失显示不可用；跨过重置时间的旧数据不当作最新额度。
- 失败保留上次成功数据并标识；缓存只驻留内存，重启后重新读取，不复制或保存登录凭据。
- 界面参考 [CodexBar](https://github.com/steipete/CodexBar) 的额度分区和进度条思路，使用原生 SwiftUI / AppKit 独立实现，没有新增第三方包。

额度数据解析、子进程超时/回收包含在核心测试中；面板缓存和失败保留测试位于 `Tests/usage_panel_model.swift`；VPN 头部读取、缓存、切换与实时探测位于 `Tests/vpn_usage_model.swift`；短暂故障恢复、重试边界、冷却与较新缓存选择位于 `Tests/vpn_network_recovery.swift`。
可在本机显式运行 `work/vpn-check --live` 验证真实订阅，只打印服务名与流量，不输出订阅 URL。

## 验证

新增用量一览的离线读取、缓存、面板、设置及浅深色原生渲染验证：

```bash
./Tests/check_usage_overview.command
```

```bash
./build.command
BUILD_DIR="$(swift build -c release --show-bin-path)"
"$BUILD_DIR/codex-light-mxp-tests"
"$BUILD_DIR/codex-light-mxp-tests" --benchmark-sessions
python3 Tests/session_monitor_runtime.py
```

`Tests/session_monitor_runtime.py` 额外验证保持写入句柄打开时的连续开始/完成/等待切换，以及 `CODEX_PULSE_FORCE_POLLING=1` 关闭通知后每秒元数据兜底的实际 App 行为；使用独立的临时状态与日志，结束后退出测试进程。

回归覆盖多会话同时完成、异步/同步输入、问号误判、中断、半条 UTF-8 日志、超长输出、增量读取、文件替换/截断/删除、归档身份、失联清理、保留独立 CLI 任务、并发进程写入，以及已有 Hooks / CLI 兼容行为。

性能基准只读取会话记录，不修改状态或会话。界面与自启的实际运行验证应另外完成。

## 设置回归与本地清理

构建后可在不修改真实登录项的情况下验证外观偏好、自启动状态、失败重试及返回逻辑：

```bash
BUILD_DIR="$(swift build -c release --show-bin-path)"
swiftc -parse-as-library -I "$BUILD_DIR" -L "$BUILD_DIR" -lCodexTrafficLightCore \
  Sources/CodexTrafficLightApp/ServiceGlyph.swift Sources/CodexTrafficLightApp/UsagePanel.swift Sources/CodexTrafficLightApp/MuseAccount.swift \
  Sources/CodexTrafficLightApp/MuseUsageSection.swift Sources/CodexTrafficLightApp/VPNUsageSection.swift Tests/panel_settings.swift \
  -o /tmp/codex-pulse-settings-check
/tmp/codex-pulse-settings-check
```

本地交付物保留在 `dist/installers`，不提交 Git。只保留当前版本的 DMG、ZIP 和对应校验文件；不要解压一份 App 留在源码目录，以免重复出现在应用搜索中。验证完成后可删除 `.build` 和 `work` 中的构建缓存与临时预览，下次构建会重新生成；用户数据与配置不属于构建缓存。

## 仓库与许可

- 维护仓库：[Gitee · 用量助手](https://gitee.com/unique-traveler/codex---usage-monitoring)
- 上游项目：[lb08111/codex-pulse](https://github.com/lb08111/codex-pulse)
- 源码许可：[Apache-2.0](LICENSE)；图标来源见 [SOURCE.md](Sources/CodexTrafficLightApp/Resources/SOURCE.md)。本项目是独立定制应用。

## 刘海屏实现参考

交互研究参考 [notch-limits](https://github.com/matheusm/notch-limits) 的额度圆环与悬停细节，
以及 [CodexIsland](https://github.com/ericjypark/codex-island) 的 compact/peek/expanded 三层交互。
本项目独立实现 `NotchUsage.swift`；沿用本项目原有官方 Codex CLI、Muse WebKit 和 VPN 查询路径，没有复制第三方凭据读取逻辑。
`NSScreen.safeAreaInsets` 与两侧辅助区域决定摄像头占位；透明浮动窗口、命中区域、悬停迟滞、屏幕/睡眠通知独立管理。
原生渲染与交互状态回归在 `Tests/notch_mode.swift`，任务监听反复开关在 `Tests/session_monitor_toggle.swift`。


刘海窗口性能：固定尺寸的 `NSHostingView` 关闭自动内容尺寸测量；隐藏时不创建用量 `TimelineView`。
悬停由本地/全局鼠标移动事件驱动，只在进出区域时安排一次性延时，无固定频率鼠标轮询；窗口鼠标穿透状态仅在变化时写入。
API 参考：[NSHostingView.sizingOptions](https://developer.apple.com/documentation/swiftui/nshostingview/sizingoptions)、
[AppKit 事件监听](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/MonitoringEvents/MonitoringEvents.html)。


## 刷新调度（1.5.5）

三项服务使用独立的成功时间、退避状态和请求去重。刘海屏后台正常周期均为 5 分钟，VPN 不改为 15 分钟；
窗口持续打开时 Codex/Muse 按 1 分钟检查更新，VPN 自动周期仍为 5 分钟。菜单栏窗口关闭后没有自动用量计时器。
打开或悬停仍使用 60 秒成功缓存，手动“刷新全部”跳过普通缓存与退避，服务商冷却时间始终优先。

Codex 5 小时/每周及 Muse 重置时间约 5 秒后补查；服务端仍返回旧重置时间时，额外补查最多 3 次，
后续两次与上次补查间隔至少 15 秒、40 秒；新的重置时间重新计数。失败请求受独立退避约束，不因重置补查突破限流。
普通失败间隔为 30、60、120、240、300 秒，之后保持 300 秒；成功后恢复正常周期。
VPN 的到期日不作为流量重置日。Muse 登录窗口打开期间暂停该服务的自动查询，完成登录后再刷新。
调度器只维护最近截止时间的一次性计时器，没有恢复鼠标轮询或秒级刷新。


## 刘海数据时间（1.5.6）

悬停速览保持 38 pt 高度：每项数值下方独立显示“刚更新 / 几分前 / 更新中 / 旧数据 / 缓存”等状态。
鼠标停留在具体服务上，显示完整数据时间、当前错误以及已安排的下一次自动检查时间。
成功时间取自数据快照，失败尝试不改写该时间；VPN 本地缓存使用“缓存数据时间”，没有来源时间时不伪造更新时间。
时间文字使用原有可见状态的每分钟时间线刷新，不发起额外网络请求；隐藏状态仍不创建时间线。
