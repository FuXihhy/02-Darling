# Windows 构建 41 · 移植与验收日志

2026-12-30　|　0.1.0 预览版　|　[Windows 使用说明](../Windows/README.md)　|　[文件校验值](../SHA256SUMS)

基线是 macOS [构建 41，baca5b7](https://github.com/FuXihhy/02-Darling/commit/baca5b7b3c352fd5213f42daed4483645a1acd48)。仓库此前仅有 Swift、AppKit 和 SwiftUI 工程。本次在 [Windows](../Windows) 增加独立的 .NET 8 WPF 应用，沿用仓库中的原画、动作曲线、分层轮廓、飞船矢量路径和台词。原 Mac 源码、构建脚本和 DMG 均保持原样。下文所说的同步指程序功能，Windows 的数据和凭据只保存在本机。

## Mac 构建 41 源码审查

以下六项依据 Swift 源码和状态变化推演，未在 Mac 真机执行。表中的处理均指本次 Windows 版。复核 Mac 时请按所列顺序操作，尤其注意日程的时间条件和异步同步时机。

| 编号 | 触发条件与可见结果 | 原因和源码位置 | Windows 处理与回归 |
| --- | --- | --- | --- |
| M01 | 在暂存舱从文字 `1. 3.14 复核` 提取待办。预览为 `3.14 复核`，确认时可能变为 `14 复核`。直接输入带点的日期或版本号也可能丢掉前缀。 | [CargoHub.swift 第 278 行](../Sources/Cargo/CargoHub.swift#L278)、[第 298–304 行](../Sources/Cargo/CargoHub.swift#L298) 和 [第 449 行](../Sources/Cargo/CargoHub.swift#L449) 在预览和确认时各去一次编号。匹配规则允许句点后跟零个空格。 | 仅生成预览时移除明确的列表符号，提交时保留用户确认的行。已验证带编号小数和日期。 |
| M02 | 对文字 A 打开「交给 Codex」，保持预览，回到舱内将文字改成 B，再从原预览导出本地任务包。清单可能仍写 A，附件却是 B。若改名，旧路径也可能失效。 | [CargoTransfer.swift 第 46–56 行](../Sources/Cargo/CargoTransfer.swift#L46) 缓存资料记录，[第 138–143 行](../Sources/Cargo/CargoTransfer.swift#L138) 继续使用它。[CargoStore.swift 第 183–229 行](../Sources/Cargo/CargoStore.swift#L183) 允许编辑和改名。[CargoBrief.swift 第 132–142 行](../Sources/Cargo/CargoBrief.swift#L132) 从当前磁盘复制附件，同时用缓存文字写清单。 | 预览期间锁定所选副本在应用内的改名、内容修改和移除，发送采用确认的预览。外部程序直接修改数据目录不受应用锁保护。 |
| M03 | 将已关联备忘的日程改为「待办」，加上子任务和资料。删除备忘，等待办同步后再撤销。可能出现一条保留子任务但不再关联日历的旧待办，以及一条新关联的重复待办。 | [PlannerStore.swift 第 485 行](../Sources/Planner/PlannerStore.swift#L485) 删除关联日程，[TodoStore.swift 第 200–218 行](../Sources/Planner/TodoStore.swift#L200) 清空原关联。[撤销备忘删除](../Sources/Planner/PlannerStore.swift#L299) 还原日程后，同步器会将它视为缺少待办的新日程。 | 撤销记录保留原任务身份，恢复时优先重新连接。已验证任务数量、原子任务、资料与双向勾选。 |
| M04 | 新建 10 点准时提醒，提前 5 分钟完成。过 10 点并等一次轮询后取消完成，当次运行不再响，重新启动却可能补报这条已跳过的提醒。 | [PlannerReminders.swift 第 90–134 行](../Sources/Planner/PlannerReminders.swift#L90) 跳过已完成的发生项，未必推进持久化起点。[PlannerStore.swift 第 571–607 行](../Sources/Planner/PlannerStore.swift#L571) 取消完成只移除标记，内存轮询时间在重启后丢失。 | 对完成期间已过期的触发点保留处理记录。已验证重载后不误报，并验证真正错过的日程仍可补报。 |
| M05 | 在需要密钥的 HTTP 模型服务中输入 2049 个可见 ASCII 字符。若系统钥匙串写入成功，界面可能提示已保存，但后续发送一定被本地拒绝。 | [ChatKeys.swift 第 40–45 行](../Sources/Chat/ChatKeys.swift#L40) 和 [第 71–84 行](../Sources/Chat/ChatKeys.swift#L71) 缺少发送端 [ChatHTTP.swift 第 87 行](../Sources/Chat/ChatHTTP.swift#L87) 的 2048 字节限制。 | 对话密钥写入和发送共用长度与字符检查。用隔离凭据验证超长输入被拒绝且原值未被覆盖。 |
| M06 | 打开「时间和标题」，给今明两日一条可分享的普通日程命名为「备份 /Volumes/Team/secret.pdf」。预览摘要时勾选包含名称，可能看见路径。只有继续附加并发送才会发给服务商。 | [ChatSummary.swift 第 3–13 行](../Sources/Chat/ChatSummary.swift#L3) 只过滤部分位置或路径形式，[第 21–36 行](../Sources/Chat/ChatSummary.swift#L21) 继续使用该标题。字符串中间的卷路径和 Windows 盘符路径可以通过。 | 摘要名称包含正反斜杠或会话标识时省略名称。已验证卷路径、Windows 路径和普通标题。名称默认关闭，仍需预览和主动发送。 |

**另记一项命令行版本差异。** [ChatCLI.swift](../Sources/Chat/ChatCLI.swift) 和 [CargoBrief.swift](../Sources/Cargo/CargoBrief.swift) 使用的 `--web-search disabled`、`--no-read-memories`、`--no-subagents` 在 Windows npm 版 Codex CLI 0.166.0 的离线参数解析中被拒绝。Windows 改用只读运行参数和配置项。对本机 0.166.0 和应用内置 0.180.0-alpha.5.1 使用隔离环境检查修改后的帮助参数，均能解析。这只证明版本兼容性，不能据此判断 Mac 上所装的 CLI 一定失败。

## Windows 验收

测试平台为 Windows x64，系统内部版本 26300，.NET SDK 8.0.403，发布包自带 .NET 8.0.34。测试使用合成数据、临时目录和离屏窗口。没有向真实模型发送消息、资料或凭据。应用编译与发布通过。发布脚本先运行成品，再将 ZIP 解压到另一个目录，核对两个可执行文件的 SHA-256，并再次执行功能测试和启动退出测试。两轮均正常退出。

| 范围 | 实际检查 |
| --- | --- |
| 桌宠和工作台 | 7 个工作台页面渲染，18 个图鉴动作和 7 个反应逐个取样，四边探头，双向登舱过程，收藏与缩放限制，工作台重新唤回、演示隐藏、退出保存。检查了导出的界面图。 |
| 日历、备忘、待办 | 用真实 WPF 编辑控件写入中文，检查空白草稿、保存关闭、最近 10 条恢复、批量待办、原任务和关联资料恢复、愿望独立、紧凑窗口布局。测试提前 365 天边界、夏令时的 23/25 小时跨日、重复日程、推迟和停机补报、损坏文件保护及写入失败后的重试。 |
| 暂存舱 | 连续投放、虚拟附件、排序、框选、多选、保护待办引用、撤销和过期清理、导出回滚、12 种整理输出、Codex 预览。Windows OCR 在本机安装了 en-US 和 zh-Hans-CN 的环境中读出测试图的 WELCOME。 |
| 陪伴和声音 | 本地台词加载、工作情境与隐私开关、完成去重和撤销、过期和清除。验证 12 种立体声环境声的 WAV 数据、定时停止期限、暂停后的恢复和过期专注计时。 |
| 工作与模型 | 用合成 SQLite 索引验证 Codex 子线程、提问去重和 Antigravity 估时。用模拟命令行进程和本地回环 HTTP 服务检查输入输出、超时、取消、重定向、超长回复和错误隐藏，另测摘要撤回、凭据范围和日程草稿解析。 |

测试过程中发现本机原生 PDF 渲染器在缩略图加载后可能让进程退出不完整。现改用 PdfPig 提取每页文字及首张可读插图，保留合并、拆分和打开完整 PDF 的入口。替换后重新验证了预览、窗口关闭和进程退出。

**验证边界。** Windows 用 WPF 重新绘制原有动作，表情、转身、侧睡、登舱效果和气泡选词与 Mac 有细节差异。系统拼写仅接入英文。不同触控板驱动、跨虚拟桌面、混合缩放多显示器、物理休眠、真实音频输出切换、真实邮件客户端拖入附件和登录启动还需对应设备验证。未在 Windows 10 真机、Mac 真机或已登录的第三方模型服务上做端到端测试。未找到独立的 `agy.exe`，Antigravity 命令行对话需另行配置。压缩包为未签名预览版。

## 重跑检查

在仓库根目录的 PowerShell 运行以下命令。第一条构建并测试 Windows 应用，第二条同时保留离屏测试图，第三条发布并复验压缩包，成功后更新 Windows 的校验记录。

```powershell
.\Scripts\verify-windows.ps1
.\Scripts\verify-windows.ps1 -Render
.\Scripts\build-windows.ps1 -Package
```

自动化入口见 [桌宠与整机](../Windows/Checks.cs)、[日历和待办](../Windows/Planner/Checks.cs)、[暂存舱](../Windows/Cargo/CargoChecks.cs) 和 [连接](../Windows/Connections/ConnectionChecks.cs)。模拟外部 CLI 与回环 HTTP 服务为本次单独实验，未打进应用或随仓库分发。
