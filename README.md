# 02 · Darling

住在 macOS 和 Windows 桌面上的小零二。把她拖到屏幕边上，她会探出头。鼠标来回轻扫头顶，可以摸摸头。停在头顶片刻，她会和你打招呼。双击她就能随手写张桌面便签。

**0.1.0 预览版 · macOS 构建 42 · Windows 构建 43**　·　[校验值](SHA256SUMS)　·　[Codex / HD 桌宠素材](https://github.com/FuXihhy/zero-two-desktop-pet)

| 平台 | 下载 | 使用说明 |
| --- | --- | --- |
| Windows 10（2004 及以上）、Windows 11 · x64 | **[Windows 便携版 ZIP](https://raw.githubusercontent.com/FuXihhy/02-Darling/main/dist/Darling-0.1.0-43-win-x64.zip)** | 完整解压后双击 `Darling.exe`。内含 .NET 8，无需另装运行时，预览版未签名。[Windows 使用说明](Windows/README.md) · [移植与验收日志](docs/windows-43.md) |
| Apple 芯片 Mac · macOS 14 及以上 | **[macOS 版 DMG](https://raw.githubusercontent.com/FuXihhy/02-Darling/main/dist/Darling-0.1.0-42-arm64.dmg)** | 打开 DMG，将应用拖到「应用程序」。详见下方安装步骤。[Mac 修复与验证记录](docs/macos-42.md) |

两端均可独立运行，无需模型账号。在 Windows 工作台按 Ctrl + J 打开暂存舱，Ctrl + Shift + N 新建桌面便签，Ctrl + Q 退出。在 02 上按 Alt 滚动调大小。两端分别保留本地数据，未启用跨设备数据同步。

<details>
<summary>查看 Windows 工作台与暂存舱</summary>

![Windows 桌宠与动作图鉴](docs/images/windows-43-home.png)

![Windows 工作台里的摸头反馈](docs/images/windows-43-pat.png)

![Windows 暂存舱，使用演示资料](docs/images/windows-43-cargo.png)

</details>

<table>
<tr>
<td align="center" width="56%"><img src="docs/images/orbit.png" width="430" alt="桌宠右键圆环，互动、工作台和隐藏02"><br><b>右键展开圆环</b></td>
<td align="center"><img src="docs/images/hello.png" width="300" alt="鼠标停在头顶时，02 用气泡打招呼"><br><b>停在头顶打个招呼</b></td>
</tr>
</table>

## Windows 构建 43

按住 02 拖动，身体会绕着抓点轻摆，停手后回摆。跑步时膝盖和脚踝分别弯曲，动作被打断时从当前姿势接上。工作浮窗、对话气泡和右键圆环都可以在开合途中折返。工作台改用 Windows 原生标题栏，默认最小化到系统托盘，双击图标恢复。详见 [Windows 43 逐项验收与已知差异](docs/windows-43.md)。

## macOS 构建 42 · 本次修复

- 暂存舱提取待办时保留小数、日期和版本号。「交给 Codex」预览期间，选中的副本会暂时锁定，关闭预览或移除相应资料后可继续编辑。
- 撤销备忘删除时会恢复原待办及子任务和资料。取消完成后，完成期间已经过期的提醒不会在重启时再次弹出。
- 保存模型密钥和发请求时执行相同检查。开启摘要名称后，包含路径或会话编号的名称仍会省略。两个 Codex 入口统一使用兼容的只读参数。

## 暂存舱和待办清单

把指针放在 02 的脸或身体上，双指张开即可打开**暂存舱**。抬手后在 02 或小舱内捏合就能收起。切换 macOS 桌面后也可以直接操作。用鼠标时，可在工作台按 ⌘J 打开小舱，或点侧栏「暂存舱」查看全部资料。

<table>
<tr>
<td align="center" width="42%"><img src="docs/images/cargo-marquee.png" width="380" alt="在暂存舱拖动选框，一起选中图片和文件夹"><br><b>框选资料，拖出或整理</b></td>
<td align="center"><img src="docs/images/todo-board.png" width="540" alt="待办清单中的子任务、资料、日历和想做的事"><br><b>从资料创建待办，关联日历与备忘</b></td>
</tr>
</table>

- **暂存资料**　把文件、文件夹、图片、网页链接或文字拖到 02 或小舱，在舱内也能按 ⌘V 粘贴。拖动空白处框选，按住 ⌘ 加选，按住 Shift 连选。选好后拖到其他应用，或点「整理」导出。暂存舱保存本地副本，清理副本不会删除原件。
- **交给 Codex**　选好资料后可以在本机保存任务包，或预览范围、填写指令，确认后交给已登录的 Codex 命令行工具。发送可能消耗额度并留下会话记录。
- **待办清单**　输入事项后按回车继续添加，拖动左侧手柄排序，点圆圈完成。可关联资料、备忘和日历。「日历日程」直接显示 02 日历里的安排，完成状态双向同步。
- **想做的事**　单独记录没有截止日期的想法，随时补充备注。点爱心收进「如愿了」，不会增加待办数量或日历提醒。

## 提醒和拼写检查

- **自定义提前提醒**　在日历、备忘录、桌面便签、项目提醒和 DeepSeek 日程草稿中，点「＋ 自定义」输入分钟、小时或天数，最长 365 天。一件事可以提前两天、提前 37 分钟和准时各提醒一次。只想提前收到时，取消「准时」再保存。按天设置会按当地同一时刻提醒。
- **可选拼写检查**　在「设置 → 备忘录」开启后，备忘录和桌面便签都会用 macOS 词典标出疑似错词。右键可以查看建议。默认关闭，开启后也不会自动替换文字。

<table>
<tr>
<td align="center" width="44%"><img src="docs/images/reminders.png" width="262" alt="在关联日历中同时选择预设和自定义提醒"></td>
<td align="center"><img src="docs/images/custom.png" width="292" alt="输入提前 37 分钟"><br><br><img src="docs/images/sticky.png" width="316" alt="桌面便签的拼写标记和保存快捷键"></td>
</tr>
</table>

## 安装与更新 · macOS

1. 已有旧版时，先在工作台按 ⌘Q 正常退出。保留本地数据目录，避免同时运行两个版本。
2. 打开 DMG，把 **02 · Darling.app** 拖到「应用程序」文件夹，再从那里打开。预览版使用临时签名，未经 Apple 公证，macOS 可能阻止首次打开。也可以按下方步骤从源码构建。
3. 右键或按住 Control 单击桌宠，选择「互动」「工作台」或「隐藏02」。也可以按住右键滑向选项再松手，按 Esc 收起。隐藏时 02 和折叠的工作气泡一起收起。重新打开应用，在「我的 02」点「召回02」即可让她回来，日程提醒和便签一直保留。
4. 按住 Option 在桌宠上捏合或滚动可调大小。在「设置 → 暂存舱」关闭双指张开功能，可恢复直接捏合调大小。「设置 → 桌面」可以单独调整圆环大小，或打开默认隐藏的菜单栏图标。

## 日历和便签

- **翻日历**　在日期区向左或向上滑查看下一月、周或日，反向滑动返回。松手后右侧日程才会切换。双击日期添加日程，可以直接输入时间或展开滚轮。日程有资料时，点省略号旁的图标就能打开。
- **提醒与补报**　提前一天的提醒会标明「明天」。准时提醒需要应用保持运行。合盖、关机或退出期间错过的提醒会在唤醒或重新打开时汇总。可在「设置 → 启动与提醒」开启登录时启动。当前版本使用本地日历，未接入 Apple 日历。
- **随手记**　双击桌宠或在工作台按 ⇧⌘N 打开桌面便签。写下文字或添加附件才会保存。用中文输入时先完成选字，按 ⌘ Return 保存并关闭这张便签，内容仍留在备忘录。按 Esc 可退出空白草稿。误删后在备忘录按 ⌥⌘Z 可逐条恢复本次运行中最近删除的 10 条。

<table>
<tr>
<td align="center" width="61%"><img src="docs/images/sleep.png" width="440" alt="月夜窗边的侧睡动作"><br><b>月夜打盹</b></td>
<td align="center"><img src="docs/images/work.png" width="280" alt="02の仕事浮窗，使用演示数据"><br><b>02の仕事 · 示例数据</b></td>
</tr>
</table>

## 陪伴和工作

在「设置 → 陪伴与互动」切换三种模式。

| 模式 | 怎样和 02 互动 |
| --- | --- |
| 经典版（默认） | 右键点「互动」看随机动作和台词。工作台里可以收藏、连播动作，播放环境声或自己选择的本地音乐。 |
| 本地陪伴版 | 使用内置台词，按你的设置聊日程、正在进行的工作和近期进展。可以调整称呼、性格与闲聊频率，无需联网或 API 密钥。 |
| 模型对话版 | 右键点「互动」打开聊天，回车发送，Shift + 回车换行。支持已登录的 Codex 与 Antigravity（agy）命令行工具、DeepSeek、OpenAI API、兼容 Chat Completions 的服务和本机 Ollama。 |

「项目动态」可分别连接本机 Codex 和 Antigravity。头顶气泡用省略号和绿勾显示运行与完成数量，橙色问号或叹号表示待回答或待确认。点气泡展开「02の仕事」，点头像回到工作台。Codex 卡片可返回对应会话，Antigravity 卡片可打开应用。计时前的 ≈ 表示从首次观测到运行开始估算。

## 数据与可选连接

- 「设置 → 暂存舱 → 跨桌面手势增强」默认开启，可单独关闭。仅当指针命中 02 或小舱时，通过 macOS 非公开的 MultitouchSupport 接口辅助识别双指间距，离开即停止，不保存触点位置。系统升级后兼容性可能变化。增强不可用时仍可使用系统手势和工作台 ⌘J。
- 手势诊断默认关闭。手动开始后，本机日志只记录命中状态、事件类型和判定结果，最长 30 分钟。暂存舱只在主动粘贴或使用配置好的快捷键时从系统剪贴板取资料。
- 日历、便签等保存在 `~/Library/Application Support/02-Darling/`。桌宠位置、大小和部分偏好由 macOS 保存。本地陪伴记忆从启用后开始，可选保留 1、3 或 7 天，随时可关闭或清除。
- 项目动态默认关闭。连接后会在本机读取会话索引。Codex 还会从活动会话的事件文件匹配提问与回复标记。默认显示名称和工作浮窗，屏幕共享前可隐藏名称或关闭浮窗。主动添加项目提醒会写入标题和入口。
- 模型对话使用你选择的服务，测试和发送可能消耗额度。聊天的 API 密钥保存在本机钥匙串。自定义服务请只填写可信地址。需要带上日程或工作摘要时，点加号选择并预览，名称默认不附加。含摘要的轮次不会自动带入下一次请求。
- 桌宠不把聊天消息写入本地文件。命令行工具和服务商可能按各自设置留存内容。悬停和主动问候仍使用本地台词。DeepSeek 日程草稿单独启用，主动发送前可检查内容。

## 从源码构建

在 Windows x64 上安装 .NET 8 SDK 后，于仓库根目录用 PowerShell 运行 `./Scripts/verify-windows.ps1` 进行隔离回归检查，运行 `./Scripts/build-windows.ps1` 生成自带运行时的程序。加 `-Package` 可打包 ZIP、解压复验并更新 Windows 校验值。

在 Apple 芯片 Mac 上安装 Xcode 或命令行工具，然后运行

```sh
git clone https://github.com/FuXihhy/02-Darling.git
cd 02-Darling
shasum -a 256 -c SHA256SUMS
Scripts/build.sh
open "build/02 · Darling.app"
```

`Scripts/verify.sh` 运行本机回归测试。`Scripts/playback.sh --nap` 和 `Scripts/playback.sh --flight` 分别在 `build/motion-qa/` 导出侧睡和登舱动画回放。

## About

02 · Darling is a standalone desktop companion for macOS and Windows with a drag-and-drop shelf, to-do list, calendar, sticky notes, ambient sound, optional local work tracking and opt-in model chat. The app interface is in Chinese. This preview is ad-hoc signed and has no Apple notarization.

本项目是《DARLING in the FRANXX》非官方同人作品，角色美术使用 AI 辅助制作。交互设计参考了 [nailv-desktop](https://yutaizhang2003.github.io/nailv-desktop/)。仓库不附带动画原声。项目与原作权利方、OpenAI、Google 及 DeepSeek 均无隶属或代言关系。
