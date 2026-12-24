#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bundle="build/02 · Darling.app"
codesign --verify --strict --deep "$bundle"
version=$(plutil -extract CFBundleShortVersionString raw -o - "$bundle/Contents/Info.plist")
number=$(plutil -extract CFBundleVersion raw -o - "$bundle/Contents/Info.plist")
target="build/Darling-$version-$number-arm64.dmg"
if [[ -e "$target" ]]; then hdiutil verify "$target"; echo "Existing disk image retained. Bump CFBundleVersion before packaging a new build."; exit 0; fi
staging="$(mktemp -d "$PWD/build/.pkg-XXXXXX")"
trap 'rm -rf -- "$staging"' EXIT
mkdir "$staging/payload"
ditto "$bundle" "$staging/payload/02 · Darling.app"
codesign --verify --strict --deep "$staging/payload/02 · Darling.app"
cat > "$staging/payload/预览版使用说明.txt" <<'TXT'
02 · Darling    /    CODE 002

适用 Apple 芯片 Mac，macOS 14 或更高版本。仅作本地预览，使用临时签名，未公证。
将应用复制到自己的文件夹后双击打开即可。已有相同预览运行时，请先从菜单栏正常退出。
不需要安装 Codex、Python 或 Xcode。

打开后可关闭主窗口。在普通桌面找到 02，拖动换位置，双击打开便签草稿，右键直接打开主界面。
「我的 02」下方可调节桌宠大小，也可在桌面角色上捏合或按住 Option 滚动。
鼠标停在头顶片刻，02 会用文字打招呼或提起近期日程。默认只提时间，可在设置里选择显示标题、不提日程或关闭悬停说话。
不按键来回划过头顶可以摸摸头。按住鼠标拖近边缘，02 会缩进去，只露出脸。直接向内拖可撤回，松手记住位置。
图鉴里可以分别选向左跑和向右跑。拎起后会绕抓住的位置摆动，静态模式或开启系统减弱动态效果时停用摆动。
打盹有三分之二的机会侧躺在床上，其余站着睡。每次安睡约 31 秒，睡着时再点打盹可以续睡。摸摸头、单击或点图鉴动作，可提前唤醒。拖动会先跟手，放下后再打哈欠。
待机呼吸默认开启。设置里的「桌宠置顶」只影响桌宠和气泡。主窗口与桌面便签保持普通层级。
菜单栏的双角爱心可以找回桌宠、关闭穿透、显示主窗口或退出。全屏应用中请先回到普通桌面。
在日期区向左或向上滑看下一月、周或日，向右或向下返回。按住鼠标也可以拖动，拉回原位再松开可取消。滑动时日程保持原位，松手翻页后才更新。日程列表仍可上下滚动。分类色圆点表示未完成，绿勾表示已完成。
月历单击选日，双击或点右侧「添加日程」新建。直接输入 1430 或 14:30，点旁边的展开按钮切换到时分滚轮。
有关联资料时，点日程卡省略号旁的鹤望兰或右上箭头，一次打开网址、文档或 Codex 会话。原有的「更多操作 → 打开资料」仍可用。
周末开始的工作日安排定位到周一。已过期的单次提醒可以仅作记录，或改到未来。备忘录中的「不提醒」会随日程保留。
日历和备忘录中 ⌘N 在当前页面新建，⇧⌘N 新建桌面便签。准时提醒需要应用运行。
写下文字或添加附件才保存备忘。Esc 或 ⌘↩ 结束编辑，空白草稿直接取消。删光后可继续写，结束编辑时取消删除可恢复文字。
勾选「删除或清空备忘时不再提醒」再确认删除即可记住选择，可在「设置 → 备忘录」重新开启。误删后可在备忘录中按 ⌥⌘Z 撤销，限本次运行最近 10 条。
合盖、关机或退出期间错过的提醒，在唤醒或重新打开时统一补报。需要登录后自动补报，可在「设置 → 启动与提醒」开启「登录时启动」。
点左侧空白处收起当前备忘，长列表底部仍有留白。右侧空纸可单击书写，左上角图标可切换纸张风格，和桌面便签同步。声音默认关闭，支持离线环境声和自选本地音乐。
本地数据位于 ~/Library/Application Support/02-Darling/ ，请勿随意删除。
「项目动态」可连接本机 Codex，记住连接选择。默认显示对话名、项目名及弹幕浮窗。
头顶气泡中，省略号旁显示进行中数量，绿勾旁显示已完成数量。点气泡可收起或展开「02の仕事」。单击浮窗左上角的 02 头像打开「我的 02」，按住头像或标题拖动可移动浮窗。展开时工作卡单独置顶。结束卡默认保留 5 分钟。屏幕共享前可在「项目动态」隐藏名称或关闭浮窗。
DeepSeek 日程草稿在「设置」内，发送前会显示内容。
当前是 B 版动效原型，完整分层、长动作和小剧场还在制作。未接入 Apple 日历。
TXT
hdiutil create -quiet -volname "02 · Darling" -format UDZO -fs HFS+ -srcfolder "$staging/payload" "$staging/preview.dmg"
hdiutil verify "$staging/preview.dmg"
mv "$staging/preview.dmg" "$target"
shasum -a 256 "$target"
