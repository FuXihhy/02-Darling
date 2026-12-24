# 02 · Darling

住在 macOS 桌面上的小零二。把她拖到屏幕边上，她会探出头。鼠标来回轻扫头顶，可以摸摸头。停在头顶片刻，她会和你打招呼。双击她就能随手写张桌面便签。

**[下载 02 · Darling 0.1.0 预览版 · 构建 22](https://raw.githubusercontent.com/FuXihhy/02-Darling/main/dist/Darling-0.1.0-22-arm64.dmg)**　·　[校验值](SHA256SUMS)　·　[Codex / HD 桌宠素材](https://github.com/FuXihhy/zero-two-desktop-pet)

适用于 Apple 芯片 Mac，macOS 14 或更高版本。可以独立运行，无需安装 Codex、Xcode 或 Python。

![02 的主界面、动作图鉴和桌宠大小设置](docs/images/home.png)

## 构建 22 有哪些变化

<table>
<tr>
<td align="center" width="48%"><img src="docs/images/hello.png" width="340" alt="鼠标停在头顶时，02 用气泡打招呼"></td>
<td align="center"><img src="docs/images/tomorrow.png" width="358" alt="提前一天的提醒标明明天、日期和星期"><br><br><img src="docs/images/sticky.png" width="300" alt="使用鹤望兰图标和水印的桌面便签"></td>
</tr>
</table>

- **日程资料一键打开**　有资料时，点日程卡上省略号旁的鹤望兰，就能打开关联的网页、文件或 Codex 会话。备忘录和桌面便签也换上了同款图标。
- **翻日历**　在日期区向左或向上滑进入下一个月、周或日，反向滑动返回。右侧日程在松手后才切换。分类色圆点表示待办，绿勾表示已完成。
- **提前提醒和补报**　提前一天的提醒会标明“明天”。合盖或关机期间错过的提醒，会在唤醒电脑或重新打开应用时汇总。可在“设置 → 启动与提醒”开启登录时启动。
- **随手写备忘**　单击右侧空白处直接写，写下文字或添加附件才保存。按 Esc 或 ⌘↩ 结束编辑。删除确认可选择不再提醒。误删后在备忘录按 ⌥⌘Z 可逐条恢复本次运行中最近删除的 10 条。
- **悬停问候**　02 偶尔会提起两小时内设有提醒的日程。默认只说时间，标题可在设置中开启。也可以关闭日程提示或全部悬停问候。

## 安装与更新

已有旧版时，先从菜单栏正常退出，再用新版替换应用。请保留本地数据目录，避免同时运行两个版本。

1. 下载并打开 DMG，把 **02 · Darling.app** 拖到“应用程序”文件夹，再从那里打开。当前预览使用本地临时签名，未经 Apple 公证，macOS 可能阻止首次打开。也可以按下方步骤从源码构建。
2. 右键点击桌宠打开主页。关闭主页后，她会继续留在桌面。找不到时，可从菜单栏的双角爱心选择“找回桌宠”。
3. 在桌宠上捏合或按住 Option 滚动来调整大小。拖到屏幕边缘就能探头，向内拉回即可。

<table>
<tr>
<td align="center" width="61%"><img src="docs/images/sleep.png" width="440" alt="月夜窗边的侧睡动作"><br><b>月夜打盹</b></td>
<td align="center"><img src="docs/images/work.png" width="280" alt="02の仕事浮窗，使用演示数据"><br><b>02の仕事 · 示例数据</b></td>
</tr>
</table>

## 陪伴和工作

- **动作图鉴**有 14 个动作，可以收藏或连播。打盹时可能站着睡，也可能蜷进被窝。睡着后轻轻摸头能提前叫醒她。
- **日历和备忘录**支持本地提醒、滚轮或键盘输入时间、桌面便签和四种纸张主题。准时提醒需要应用保持运行。当前版本不与 Apple 日历同步。
- **声音和专注**可以播放环境声或自己选择的本地音乐。仓库不附带动画原声。
- **02の仕事**可选连接本机 Codex，显示运行与结束数量。点头顶气泡展开或收起工作卡，点浮窗头像回到主页。

## 数据与可选连接

日历、便签、声音设置等保存在 `~/Library/Application Support/02-Darling/`。桌宠位置、大小和部分偏好由 macOS 保存。

在“项目动态”中启用 Codex 后，应用只读查询本机索引中的会话名称、项目与状态。连接后默认显示名称，屏幕共享前可以隐藏名称或关闭浮窗。连接可随时断开。

在“设置”中可选用 DeepSeek 生成日程草稿。发送前可以检查内容，确认发送后才会请求 DeepSeek。需要自备 API 密钥，默认仅供本次使用。

## 从源码构建

在 Apple 芯片 Mac 上安装 Xcode 或命令行工具，然后运行

```sh
git clone https://github.com/FuXihhy/02-Darling.git
cd 02-Darling
shasum -a 256 -c SHA256SUMS
Scripts/build.sh
open "build/02 · Darling.app"
```

`Scripts/verify.sh` 运行本机回归测试。`Scripts/playback.sh --nap` 在 `build/motion-qa/nap.mp4` 导出躺下和起身的原速与四分之一速回放。[肩颈检查](Tests/NeckCheck.swift)覆盖六种侧睡过渡。

## About

02 · Darling is a standalone macOS desktop companion with a calendar, sticky notes, ambient sound and an optional local Codex activity panel. The app interface is in Chinese. This preview is ad-hoc signed and has no Apple notarization.

本项目是《DARLING in the FRANXX》非官方同人作品，角色美术使用 AI 辅助制作。交互设计参考了 [nailv-desktop](https://yutaizhang2003.github.io/nailv-desktop/)。项目与原作权利方、OpenAI 及 DeepSeek 均无隶属或代言关系。
