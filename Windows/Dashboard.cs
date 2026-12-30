using System.Diagnostics;
using System.Windows.Controls.Primitives;
using static Darling.Ui;

namespace Darling;

internal static partial class Hub
{
    static TextBlock? heightLabel;
    static Slider? heightSlider;
    static Button? playButton;
    static DockPanel Beside(UIElement first, UIElement trailing)
    {
        var row = new DockPanel();
        DockPanel.SetDock(trailing, Dock.Right); row.Children.Add(trailing); row.Children.Add(first);
        return row;
    }
    static FrameworkElement Home()
    {
        var header = Beside(Text("我的 02", 25, Ink, true), Row(Btn("找回桌宠", FindPet),
            Btn(visible ? "隐藏 02" : "召回 02", () => Visible(!visible), !visible)));
        header.Margin = new Thickness(0, 0, 0, 16);
        var stage = new Grid { MinHeight = 264, ClipToBounds = true };
        var backdrop = new Border { Background = new LinearGradientBrush(Brush("#F7D8DB").Color, Brush("#FFF1DB").Color, 62), CornerRadius = new CornerRadius(20) };
        stage.Children.Add(backdrop);
        var glass = new Border
        {
            Width = 213,
            Background = Brush("#4CFFFFFF"),
            BorderThickness = new Thickness(2, 2, 2, 0),
            BorderBrush = Brush("#ADFFFFFF"),
            CornerRadius = new CornerRadius(110, 110, 0, 0),
            Margin = new Thickness(0, 36, 0, 0)
        };
        stage.Children.Add(glass);
        var pane = new Border { Width = 2, Background = Brush("#ADFFFFFF"), Margin = new Thickness(0, 37, 0, 0) }; stage.Children.Add(pane);
        stage.Children.Add(new Border { Height = 2, Width = 211, Background = Brush("#B0FFFFFF"), VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 143, 0, 0) });
        stage.Children.Add(new System.Windows.Shapes.Ellipse { Height = 9, Width = 148, VerticalAlignment = VerticalAlignment.Bottom, Fill = Brush("#1F752237"), Margin = new Thickness(0, 0, 0, 46) });
        var code = Text("002", 18, Red, true); code.FontStyle = FontStyles.Italic; code.Margin = new Thickness(17, 12, 0, 0); code.VerticalAlignment = VerticalAlignment.Top;
        stage.Children.Add(code);
        preview = new Portrait { Margin = new Thickness(15, 0, 15, 34) };
        stage.Children.Add(preview);
        WireDrop(stage); HookPinch(preview);
        statusText = Text("自然待机", 13, Muted, true); statusText.VerticalAlignment = VerticalAlignment.Bottom;
        statusText.HorizontalAlignment = HorizontalAlignment.Center; statusText.Margin = new Thickness(0, 0, 0, 13); stage.Children.Add(statusText);
        heightLabel = Text(O.Height + " px", 13, Muted);
        heightSlider = Scale(120, 520, O.Height, 1, Resize);
        var sizing = new DockPanel();
        var minus = Btn("−", () => Resize(O.Height - 10)); var plus = Btn("＋", () => Resize(O.Height + 10));
        DockPanel.SetDock(minus, Dock.Left); DockPanel.SetDock(plus, Dock.Right);
        sizing.Children.Add(minus); sizing.Children.Add(plus); sizing.Children.Add(heightSlider);
        var controls = Col(Beside(Text("桌宠大小", 14, Ink, true), Row(heightLabel, Btn("重置", () => Resize(242)))), sizing,
            Beside(Choice(["静态", "安静", "自然"], O.Pace, i => { O.Pace = i; SaveOptions(); }), Btn(ChatEnabled ? "和 02 聊天" : "互动", Interact, true)));
        controls.Margin = new Thickness(0, 12, 0, 0);
        var left = new DockPanel { Margin = new Thickness(0, 0, 22, 0) };
        DockPanel.SetDock(controls, Dock.Bottom); left.Children.Add(controls); left.Children.Add(stage);
        var list = new UniformGrid { Columns = 2 };
        moves.Clear();
        string[] keys = gallery.Keys.Where(k => !onlyFavorites || O.Favorites.Contains(k)).ToArray();
        foreach (var key in keys)
        {
            var item = gallery[key]; bool fav = O.Favorites.Contains(key);
            var play = Btn(item.Label, () => Play(key));
            play.HorizontalContentAlignment = HorizontalAlignment.Left;
            play.Padding = new Thickness(11, 5, 0, 5); play.Background = key == action ? Pale : Brushes.Transparent;
            play.FontSize = 13; play.ToolTip = "播放 " + item.Label + "  ·  " + item.Duration + " 秒";
            var heart = Btn(fav ? "♥" : "♡", () =>
            {
                if (!O.Favorites.Remove(key)) O.Favorites.Add(key);
                SaveOptions(); Navigate("我的 02");
            });
            heart.Foreground = fav ? Red : Muted; heart.ToolTip = fav ? "取消收藏" : "收藏";
            heart.Background = Brushes.Transparent; heart.Padding = new Thickness(6, 0, 6, 0);
            var cell = new Border { Background = Brush("#F6F2EF"), CornerRadius = new CornerRadius(9), Margin = new Thickness(3), Child = Beside(play, heart) };
            moves.Add(key, play); list.Children.Add(cell);
        }
        var head = Beside(Heading("动作图鉴"), Btn(onlyFavorites ? "全部动作" : "♡  收藏", () => { onlyFavorites = !onlyFavorites; Navigate(current); }));
        playButton = Btn(playlist ? "结束连播" : "▶  连播", () =>
        {
            if (playlist) { Play(""); return; }
            if (keys.Length == 0) return;
            next.Clear(); playlist = true;
            foreach (var k in keys) next.Enqueue(k);
            Begin(next.Dequeue());
        });
        progress = new ProgressBar { Maximum = 1, Foreground = Red, Background = Pale, Height = 3, BorderThickness = new Thickness(0), Margin = new Thickness(3, 7, 3, 5) };
        var guide = Text("右键展开圆环，双击写便签。停在头顶听她说话，左右轻扫摸摸头。把资料拖给她，按住 Alt 滚动调大小。", 13, Muted);
        guide.Margin = new Thickness(4, 5, 4, 2);
        var tail = Col(progress, Beside(Row(playButton, Btn("停止", () => Play(""))), Text(keys.Length + " 个动作", 13, Muted)),
            Wrap(Check("视线跟随", O.Track, v => { O.Track = v; SaveOptions(); }), Check("待机呼吸", O.Breathing, v => { O.Breathing = v; SaveOptions(); })), guide);
        var right = new DockPanel(); DockPanel.SetDock(head, Dock.Top); DockPanel.SetDock(tail, Dock.Bottom);
        right.Children.Add(head); right.Children.Add(tail);
        right.Children.Add(keys.Length > 0 ? list : Text("点动作旁的爱心就能收藏。", 14, Muted));
        var grid = new Grid { MinHeight = 555 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(46, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(54, GridUnitType.Star) });
        grid.Children.Add(left); Grid.SetColumn(right, 1); grid.Children.Add(right);
        var body = new DockPanel { Margin = new Thickness(25, 22, 25, 20) };
        DockPanel.SetDock(header, Dock.Top); body.Children.Add(header); body.Children.Add(grid);
        return Scroll(body);
    }
    static void UpdatePrivacy(Action change, bool refresh = false)
    {
        change(); SaveOptions(); SweepMemory(); observedSince = DateTime.Now;
        Connect.PrivacyChanged(); DelayAside(); bubble?.Hide();
        if (refresh) Navigate("设置");
    }
    static FrameworkElement Preferences()
    {
        var title = Text("设置", 25, Ink, true); title.Margin = new Thickness(4, 0, 0, 13);
        var modes = Wrap();
        foreach (var (label, index) in new[] { "经典版", "本地陪伴版", "模型对话版" }.Select((s, i) => (s, i)))
        {
            modes.Children.Add(Btn(label, () =>
            {
                if (O.Mode == index) return;
                UpdatePrivacy(() => O.Mode = index, true);
            }, O.Mode == index));
        }
        var mood = Col(Heading("陪伴与互动"), modes,
            Text("本地陪伴使用内置台词。模型只在主动发送或测试时连接。切回经典版会清空近期记忆。", 13, Muted),
            Check("停在头顶时聊天", O.Hover, v => { O.Hover = v; SaveOptions(); }),
            Wrap(Text("提到日程时"), Choice(["不提日程", "只说时间", "时间和标题"], O.Schedule, i => UpdatePrivacy(() => O.Schedule = i))));
        if (O.Mode != 0)
        {
            var name = Input(O.Name, 140); name.MaxLength = 10;
            name.TextChanged += (_, _) => { O.Name = name.Text; SaveOptions(); };
            mood.Children.Add(Wrap(Text("称呼"), name, Text("性格"), Choice(tempers, O.Temper, i => UpdatePrivacy(() => O.Temper = i))));
            mood.Children.Add(Wrap(Check("主动闲聊", O.Proactive, v => { O.Proactive = v; DelayAside(); SaveOptions(); }),
                Choice(["偶尔", "适中", "经常"], O.Frequency, i => { O.Frequency = i; DelayAside(); SaveOptions(); }),
                Check("感知工作动态", O.Work, v => UpdatePrivacy(() => O.Work = v))));
            int[] retention = [0, 1, 3, 7];
            mood.Children.Add(Wrap(Text("近期记忆"), Choice(["关闭", "1 天", "3 天", "7 天"], Array.IndexOf(retention, O.Days), i => UpdatePrivacy(() => O.Days = retention[i], true)),
                Btn("清除近期记忆", () => { if (Confirm("只清除陪伴记录，保留日历和工作数据。确定清除吗？")) { ClearMemory(); Navigate("设置"); } })));
            mood.Children.Add(Text(memoryIssue != "" ? memoryIssue : MemorySummary ?? "本机只记录启用后的活动，保留按天计数用的匿名标识。", 13, Muted));
        }
        CheckBox Option(string text, bool value, Action<bool> apply) => Check(text, value, v => { apply(v); SaveOptions(); });
        var scale = Text(O.Orbit.ToString("P0"), 13, Muted);
        var orbitSlider = Scale(.55, 1.2, O.Orbit, .05, v => { O.Orbit = v; scale.Text = v.ToString("P0"); SaveOptions(); }); orbitSlider.Width = 175;
        var interval = Text(O.Idle + " 秒", 13, Muted);
        var idle = Scale(15, 180, O.Idle, 5, v => { O.Idle = (int)v; interval.Text = O.Idle + " 秒"; SaveOptions(); }); idle.Width = 175;
        var desktop = Col(Heading("桌面"),
            Wrap(Option("显示托盘图标", O.Tray, v => { O.Tray = v; SetTray(); }), Option("桌宠置顶", O.Topmost, v => { O.Topmost = v; SyncPet(); }),
                 Option("锁定位置", O.Frozen, v => O.Frozen = v), Option("全屏时隐藏", O.FullScreen, v => O.FullScreen = v)),
            Wrap(Option("边缘吸附", O.Snap, v => O.Snap = v), Option("边缘探头", O.Peek, v => { O.Peek = v; if (!v) { O.Edge = ""; Position(false); } }),
                 Option("鼠标穿透", pass, v => { pass = v; PassMouse(pet, v); bubble?.Hide(); }),
                 Option("跟随虚拟桌面", O.Desktops, v => O.Desktops = v)),
            Wrap(Text("右键圆环大小"), orbitSlider, scale, Btn("重置", () => orbitSlider.Value = .7), Btn("预览", OpenOrbit)),
            Wrap(Text("自然待机间隔"), idle, interval, Btn("找回桌宠", FindPet)),
            Text("关闭工作台后仍在后台运行。再次打开 Darling.exe 可恢复工作台。", 13, Muted));
        var hot = Choice(shortcuts.Select(s => s == "" ? "关闭" : "Ctrl + Alt + Shift + " + s).ToArray(), Math.Max(0, Array.IndexOf(shortcuts, O.Shortcut)), i =>
        {
            ChangeShortcut(shortcuts[i]); Navigate("设置");
        });
        var cargo = Col(Heading("暂存舱"), Option("双指张开打开，捏合收起", O.Pinch, v => O.Pinch = v),
            Text("支持触屏缩放，以及转换为 Ctrl + 滚轮的触控板手势。按 Alt 缩放桌宠，或在工作台用 Ctrl + J 打开小舱。", 13, Muted),
            Wrap(Text("快捷暂存剪贴板"), hot, Btn(traceUntil > DateTime.UtcNow ? "停止诊断" : "诊断手势 30 分钟", () =>
            {
                traceUntil = traceUntil > DateTime.UtcNow ? DateTime.MinValue : DateTime.UtcNow.AddMinutes(30); Navigate("设置");
            })), Cargo.Settings());
        var system = Col(Heading("启动与隐私"), Wrap(Check("登录时启动", LoginEnabled(), Login), Check("演示隐藏", Presenting, Present)),
            Text("演示时隐藏桌宠、桌面便签和浮窗，停止播放。退出前会保存数据。", 13, Muted),
            Wrap(Btn("打开本地数据目录", () => Process.Start(new ProcessStartInfo(Root) { UseShellExecute = true })), Btn("退出 02 · Darling", Quit)));
        var body = Col(title, Card(mood), Card(desktop), Card(cargo), Card(system), Planner.Settings(), Connect.Settings(),
            Text("02 · Darling     /     0.1.0   预览版   ·   Windows x64   ·   41", 12, Muted));
        body.Margin = new Thickness(20);
        return Scroll(body);
    }
}
