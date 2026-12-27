#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bundle="build/02 · Darling.app"
codesign --verify --strict --deep "$bundle"
version=$(plutil -extract CFBundleShortVersionString raw -o - "$bundle/Contents/Info.plist")
number=$(plutil -extract CFBundleVersion raw -o - "$bundle/Contents/Info.plist")
target="build/Darling-$version-$number-arm64.dmg"
# Only rotate local, generated images for this release series. Never touch
# tracked dist/ files, other projects, newer builds, or the last good image
# while making the replacement.
retire_old_images() {
  [[ "$number" =~ ^[1-9][0-9]*$ ]] || return 0
  local image prior
  for image in build/Darling-"$version"-*-arm64.dmg; do
    [[ -f "$image" && ! -L "$image" ]] || continue
    prior=${image#build/Darling-"$version"-}
    prior=${prior%-arm64.dmg}
    [[ "$prior" =~ ^[1-9][0-9]*$ && "$prior" -lt "$number" ]] || continue
    /usr/bin/trash "$image" || echo "旧镜像未移入废纸篓：$image" >&2
  done
}
if [[ -e "$target" ]]; then hdiutil verify "$target"; echo "Existing disk image retained. Bump CFBundleVersion before packaging a new build."; exit 0; fi
staging="$(mktemp -d "$PWD/build/.pkg-XXXXXX")"
trap 'rm -rf -- "$staging"' EXIT
mkdir "$staging/payload"
ditto "$bundle" "$staging/payload/02 · Darling.app"
codesign --verify --strict --deep "$staging/payload/02 · Darling.app"
cat > "$staging/payload/预览版使用说明.txt" <<'TXT'
02 · Darling    /    CODE 002

适用 Apple 芯片 Mac，macOS 14 或更高版本。仅作本地预览，使用临时签名，未公证。
将应用复制到自己的文件夹后双击打开即可。已有相同预览运行时，请先在工作台按 ⌘Q 正常退出。
不需要安装 Codex、Python 或 Xcode。

打开后可关闭主窗口。在普通桌面找到 02，拖动换位置，双击打开便签草稿。右键或按住 Control 单击展开圆环，可点按钮，也可以按住右键滑向按钮后松开。按 Esc 收起。
「互动」搭配动作和台词。「工作台」打开主页。「隐藏02」让 02 登舱离开，重新打开应用后，可在「我的 02」点「召回02」回到原位置。减弱动态效果时直接切换。工作浮窗、便签、声音和日程提醒各自保留。
右键圆环默认 70%。在「设置 → 桌面」可独立调节到 55%～120%，拖动时直接看效果，点回转箭头复位。
在「设置 → 陪伴与互动」选模式。默认经典版保留原互动。本地陪伴版使用内置台词和本地记录，无需 API、密钥、模型或联网。
模型对话版支持 Codex、Antigravity（agy）、DeepSeek、OpenAI API、兼容 Chat Completions 的服务和本机 Ollama。前两项需先登录对应命令行工具。API 密钥在本机钥匙串独立保存。自定义地址仅限可信服务，远程地址必须是 HTTPS。测试和发送可能消耗额度。
右键「互动」或从已开启的菜单栏图标选择「和 02 聊天」打开对话，回车发送，Shift + 回车换行。悬停和主动问候仍由本地台词完成。点击加号，选择需要的摘要并预览，附加后随下一条消息一起发送。名称默认不附加。含摘要的轮次不自动带入下次请求。
聊天窗口最多保留 40 轮，最多携带最近 6 轮中的普通对话。切换来源或退出模型版会清空会话。桌宠不把消息写入本地文件，命令行工具和服务商可能按各自设置留存，agy 会话可能出现在项目动态中。
本地陪伴版可改称呼、性格、主动闲聊频率、日程显示和工作感知。可连点几次「互动」或摸摸头。点带箭头的气泡可查看日期、工作动态或工作来源。需要项目动态时，在「连接」里自行选择本机来源。
记忆只从启用后开始，按本地日期保留 1、3 或 7 天，也可关闭或清除。项目与勾选记录使用本机生成的代号匹配，不向外发送。关闭工作感知、隐藏名称或停用某来源会清除对应项目记忆。选「不提日程」会清除日程记忆。切回经典版会清空近期记忆。
「我的 02」下方可调节桌宠大小，也可在桌面角色上捏合或按住 Option 滚动。
鼠标停在头顶片刻，02 会用文字打招呼或提起近期日程。点日程气泡可查看当天安排。默认只提时间，可在设置里选择显示标题、不提日程或关闭悬停说话。专注期间仍可主动互动。
不按键来回划过头顶可以摸摸头。按住鼠标拖近边缘，02 会缩进去，只露出脸。直接向内拖可撤回，松手记住位置。
图鉴里可以分别选向左跑和向右跑。拎起后会绕抓住的位置摆动，静态模式或开启系统减弱动态效果时停用摆动。
图鉴最后两行是尝尝糖、踮脚张望、打喷嚏和追蝴蝶。都可以收藏、连播。自然待机会偶尔尝糖、踮脚或追蝴蝶，打喷嚏只在点播或连播时出现。
打盹有三分之二的机会侧躺在床上，其余站着睡。每次安睡约 31 秒，睡着时再点打盹可以续睡。摸摸头、单击或点图鉴动作，可提前唤醒。拖动会先跟手，放下后再打哈欠。
待机呼吸默认开启。设置里的「桌宠置顶」只影响桌宠和气泡。主窗口与桌面便签保持普通层级。
菜单栏图标默认关闭。在「设置 → 桌面」开启「在菜单栏显示图标」，可从带星光的 02 图标新建便签、找回桌宠或退出。图标关闭时，重新打开应用仍可在「我的 02」点「找回桌宠」关闭穿透，设置底部也可退出。全屏应用中请先回到普通桌面。
在日期区向左或向上滑看下一月、周或日，向右或向下返回。按住鼠标也可以拖动，拉回原位再松开可取消。滑动时日程保持原位，松手翻页后才更新。日程列表仍可上下滚动。分类色圆点表示未完成，绿勾表示已完成。
月历单击选日，双击或点右侧「添加日程」新建。直接输入 1430 或 14:30，点旁边的展开按钮切换到时分滚轮。
有关联资料时，点日程卡省略号旁的鹤望兰或右上箭头，一次打开网址、文档、Codex 会话或 Antigravity 应用。原有的「更多操作 → 打开资料」仍可用。
周末开始的工作日安排定位到周一。已过期的单次提醒可以仅作记录，或改到未来。备忘录中的「不提醒」会随日程保留。
日历、备忘录、桌面便签、项目提醒和 DeepSeek 日程草稿均可多选提前提醒。点「＋ 自定义」输入提前的分钟、小时或天数，最多 365 天。整天按当地同一时刻计算。可多次添加，点自定义项的叉号移除。只想提前收到时，请取消「准时」。最后在日程上点保存或添加。
日历和备忘录中 ⌘N 在当前页面新建，⇧⌘N 新建桌面便签。准时提醒需要应用运行。
写下文字或添加附件才保存备忘。桌面便签按 ⌘ Return 保存并关闭当前这张，内容保留在「备忘录」。数字小键盘 ⌘ Enter 同样有效。中文组词时请先完成选字。Esc 结束编辑，空白草稿直接取消。删光后可继续写，结束编辑时取消删除可恢复文字。
桌面便签和备忘录只同步已确认的文字。输入法组词时可以继续选字。编辑时按 ⌘Z 撤销，⇧⌘Z 重做。
「设置 → 备忘录 → 拼写检查」默认关闭。开启后，备忘录和桌面便签同时使用 macOS 词典标记可能的拼写错误，右键查看建议，不自动改字。识别的语言取决于系统词典。
勾选「删除或清空备忘时不再提醒」再确认删除即可记住选择，可在「设置 → 备忘录」重新开启。误删后可在备忘录中按 ⌥⌘Z 撤销，限本次运行最近 10 条。
合盖、关机或退出期间错过的提醒，在唤醒或重新打开时统一补报。需要登录后自动补报，可在「设置 → 启动与提醒」开启「登录时启动」。
点左侧空白处收起当前备忘，长列表底部仍有留白。右侧空纸可单击书写，左上角图标可切换纸张风格，和桌面便签同步。声音默认关闭，支持离线环境声和自选本地音乐。
本地数据位于 ~/Library/Application Support/02-Darling/ ，请勿随意删除。
「项目动态」可单独或同时连接本机 Codex 与 Antigravity，默认关闭新来源，记住连接选择。默认显示对话名、项目名及弹幕浮窗。
项目动态在本机读取会话索引。Codex 另从活动会话的本地事件文件匹配提问与回复标记，不保存或转发问答正文。Codex 点击可回到会话，Antigravity 点击打开应用，右键可复制对话名方便搜索。Antigravity 项目取自工作区文件夹，结束表示本轮已空闲。
Antigravity 每轮单独计时。刚接入时如果无法确认本轮开始时间，≈ 表示从桌宠首次发现运行开始计时。
对话名和项目名不会随连接设置保存。主动添加日历提醒时会写入提醒标题和入口。隐藏名称时改用通用标题。
头顶气泡中，省略号旁显示进行中数量，绿勾旁显示已完成数量。橙色问号表示待回答，叹号表示待确认，数字为待操作总数。点气泡可收起或展开「02の仕事」。单击浮窗左上角的 02 头像打开「我的 02」，按住头像或标题拖动可移动浮窗。展开时工作卡单独置顶。结束卡默认保留 5 分钟。屏幕共享前可在「项目动态」隐藏名称或关闭浮窗。
「设置」里原有的 DeepSeek 日程草稿是独立选项，只有主动使用才会发送，发送前会显示内容。
当前是 B 版动效原型，完整分层、长动作和小剧场还在制作。未接入 Apple 日历。
TXT
hdiutil create -quiet -volname "02 · Darling" -format UDZO -fs HFS+ -srcfolder "$staging/payload" "$staging/preview.dmg"
hdiutil verify "$staging/preview.dmg"
mv "$staging/preview.dmg" "$target"
shasum -a 256 "$target"
retire_old_images
