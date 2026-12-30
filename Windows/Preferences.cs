using System.Diagnostics;
using System.Windows.Controls.Primitives;
using static Darling.Ui;
namespace Darling;

internal static partial class Hub
{
    static void UpdatePrivacy(Action change, bool refresh = false)
    {
        change(); SaveOptions(); SweepMemory(); observedSince = DateTime.Now;
        Connect.PrivacyChanged(); DelayAside(); DismissSpeech(false);
        if (refresh) Navigate("设置");
    }

    static FrameworkElement Preferences()
    {
        var title = Text("设置", 25, Ink, true); title.Margin = new Thickness(24, 22, 0, 12);
        var page = new DockPanel(); DockPanel.SetDock(title, Dock.Top); page.Children.Add(title);
        var body = Col(); body.Margin = new Thickness(22, 5, 22, 22);
        var scroller = Scroll(body);
        page.Children.Add(scroller);
        void Redraw()
        {
            double offset = scroller.VerticalOffset;
            Navigate("设置");
            if (pageHost.Child is DockPanel p && p.Children[1] is ScrollViewer v) v.ScrollToVerticalOffset(offset);
        }
        TextBlock Hint(string t)
        {
            var hint = Text(t, 12, Muted); hint.Margin = new Thickness(0, 4, 0, 0); return hint;
        }
        void Section(string label, params FrameworkElement[] rows)
        {
            var h = Text(label, 14, Ink, true); h.Margin = new Thickness(4, 11, 0, 5);
            var group = Col();
            foreach (var row in rows)
            {
                if (group.Children.Count > 0) group.Children.Add(Rule(0, 9));
                group.Children.Add(row);
            }
            var paper = Card(group, 12);
            paper.BorderBrush = Tone("#E6E5E4", "#46424A"); paper.Background = Tone("#F8F8F7", "#28262B"); paper.CornerRadius = new CornerRadius(10);
            body.Children.Add(h); body.Children.Add(paper);
        }
        CheckBox Toggle(string label, bool value, Action<bool> set) => Switch(label, value, v => { set(v); SaveOptions(); });
        var modes = new UniformGrid { Rows = 1, Margin = new Thickness(-4, 0, -4, 6) };
        string[] captions = ["原有互动", "离线 · 无需密钥", "和 02 聊天"];
        foreach (var (label, i) in new[] { "经典版", "本地陪伴版", "模型对话版" }.Select((n, i) => (n, i)))
        {
            bool active = i == O.Mode;
            var color = active ? Red : Muted;
            var lead = Icon(i == 0 ? "heart" : i == 1 ? "bubble" : "sparkles", 19, color); lead.Margin = new Thickness(0, 0, 10, 0);
            var content = Beside(Row(lead, Col(Text(label, 13, Ink, true), Hint(captions[i]))), Icon(active ? "checkmark.circle" : "circle", 15, color));
            var b = Link("", () => { if (O.Mode != i) { UpdatePrivacy(() => O.Mode = i); Redraw(); } });
            b.Content = new Border
            {
                Child = content,
                Background = active ? Tone("#F9E9EA", "#522C38") : Tone("#F2F1F0", "#353239"),
                BorderBrush = active ? Tone("#D77884", "#CE6476") : Tone("#E1E0DF", "#4A474F"),
                CornerRadius = new CornerRadius(12),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 7, 10, 7)
            };
            b.HorizontalContentAlignment = HorizontalAlignment.Stretch; b.VerticalContentAlignment = VerticalAlignment.Stretch;
            b.Margin = new Thickness(4, 0, 4, 0); b.Height = 58;
            System.Windows.Automation.AutomationProperties.SetName(b, label); modes.Children.Add(b);
        }
        var rows = new List<FrameworkElement> {Col(modes, Hint(O.Mode switch{
            0=>"沿用原来的动作和气泡，不记录近期活动。选择本地陪伴版后，02 可以记住最近几天。",
            1=>"只在这台电脑上选台词。切回经典版会清空近期记忆，日程、便签和项目不受影响。",
            _=>"右键「互动」打开对话。主动问候仍用本地台词，只有发送和测试时才调用模型。切回经典版会清空近期记忆。"}))};
        if (O.Mode == 2) rows.Add(Connect.ModelSettings());
        if (O.Mode != 0)
        {
            var name = Input(O.Name, 158); name.MaxLength = 10; name.ToolTip = "Darling";
            name.TextChanged += (_, _) => { O.Name = name.Text; SaveOptions(); };
            var temper = Segments(tempers, O.Temper, i => { UpdatePrivacy(() => O.Temper = i); Redraw(); });
            rows.Add(Beside(Text("性格倾向"), temper));
            string[] examples = ["今天的糖，分你一半？", "你再靠近一点点嘛。", "猜猜我把糖藏哪儿了？", "嗯，我在这里。"];
            var quote = new Border
            {
                Child = Caption("heart.fill", examples[O.Temper], 13, Red, 12),
                Background = Pale,
                Padding = new Thickness(10, 5, 10, 5),
                CornerRadius = new CornerRadius(18),
                VerticalAlignment = VerticalAlignment.Center
            };
            rows.Add(Beside(Row(Text("我的称呼  "), name), quote));
        }
        rows.Add(Toggle("停在头顶时，02 会和你说话", O.Hover, v => { O.Hover = v; Redraw(); }));
        if (O.Mode != 0)
        {
            rows.Add(Toggle("主动找我说话", O.Proactive, v => { O.Proactive = v; DelayAside(); Redraw(); }));
            if (O.Proactive)
            {
                int factor = O.Temper == 3 ? 2 : 1;
                var time = new[] { (90, 120), (30, 60), (15, 25) }[O.Frequency];
                rows.Add(Beside(Row(Text("主动闲聊"), Choice(["偶尔", "适中", "经常"], O.Frequency, i => { O.Frequency = i; SaveOptions(); DelayAside(); Redraw(); })),
                    Hint($"约每 {time.Item1 * factor}～{time.Item2 * factor} 分钟")));
            }
        }
        var schedule = Choice(["不提日程", "只说时间", "时间和标题"], O.Schedule, i => UpdatePrivacy(() => O.Schedule = i));
        schedule.IsEnabled = O.Mode != 0 || O.Hover;
        var agenda = Col(Beside(Text("提到日程时"), schedule));
        if (O.Mode == 0) agenda.Children.Add(Hint("偶尔提起未来两小时内的日程。已关闭提醒的日程不会提及。"));
        rows.Add(agenda);
        if (O.Mode != 0)
        {
            rows.Add(Switch("感知工作动态", O.Work, v => UpdatePrivacy(() => O.Work = v)));
            int[] retention = [0, 1, 3, 7];
            var clear = Btn("清除近期记忆", () => { if (Confirm("只清除陪伴记录，保留日历和工作数据。确定清除吗？")) { ClearMemory(); Redraw(); } });
            rows.Add(Col(Beside(Row(Text("近期记忆"), Choice(["关闭", "1 天", "3 天", "7 天"], Array.IndexOf(retention, O.Days),
                i => { UpdatePrivacy(() => O.Days = retention[i]); Redraw(); })), clear), Hint(memoryIssue != "" ? memoryIssue : MemorySummary ?? "本机只记录启用后的活动，保留按天计数用的匿名标识。")));
        }
        Section("陪伴与互动", rows.ToArray());
        var scale = Text(O.Orbit.ToString("0%"), 13, Muted); scale.Width = 43;
        var sample = new Border { Visibility = Visibility.Collapsed, Margin = new Thickness(0, 9, 0, 0) };
        var previewToggle = Btn("预览效果", () => { });
        void Preview(bool open)
        {
            sample.Child = open ? OrbitSample(O.Orbit) : null;
            sample.Visibility = open ? Visibility.Visible : Visibility.Collapsed;
            previewToggle.Content = open ? "收起预览" : "预览效果";
        }
        previewToggle.Click += (_, _) => Preview(sample.Visibility != Visibility.Visible);
        var slider = Scale(.55, 1.2, O.Orbit, .05, v => { O.Orbit = v; scale.Text = v.ToString("0%"); SaveOptions(); Preview(true); });
        var reset = Symbol("arrow.counterclockwise", "恢复默认圆环大小（70%）", () => slider.Value = .7);
        var orbit = new DockPanel();
        var tail = Row(scale, previewToggle, reset);
        DockPanel.SetDock(tail, Dock.Right); orbit.Children.Add(tail); orbit.Children.Add(Text("右键圆环大小")); orbit.Children.Add(slider);
        var interval = Text($"约 {O.Idle} 秒", 13, Muted);
        var idle = Scale(15, 180, O.Idle, 5, v => { O.Idle = (int)v; interval.Text = $"约 {O.Idle} 秒"; SaveOptions(); });
        var timeRow = new DockPanel();
        DockPanel.SetDock(interval, Dock.Right); timeRow.Children.Add(interval); timeRow.Children.Add(Text("自然待机动作间隔")); timeRow.Children.Add(idle);
        var recall = Btn("找回桌宠并恢复交互", FindPet); recall.HorizontalAlignment = HorizontalAlignment.Left;
        Section("桌面",
            Col(Toggle("工作台最小化到系统托盘", O.MinimizeToTray, v => O.MinimizeToTray = v), Hint("双击托盘图标恢复工作台。关闭此项后，最小化的工作台留在任务栏。")),
            Col(Toggle("始终在系统托盘显示图标", O.Tray, v => { O.Tray = v; SetTray(); }), Hint("关闭后，仅在工作台最小化到托盘时显示图标。关闭工作台后，重新打开应用即可唤回。")),
            Col(orbit, sample),
            Col(Toggle("桌宠置顶", O.Topmost, v => { O.Topmost = v; SyncPet(); }), Hint("只影响 02 和她的气泡。展开的「02の仕事」单独置顶，主窗口与桌面便签保持普通层级。")),
            Col(Toggle("待机呼吸", O.Breathing, v => O.Breathing = v), Hint("自然和安静待机时轻轻起伏。关闭后仍会眨眼和追视。")),
            Toggle("锁定位置", O.Frozen, v => O.Frozen = v), Toggle("靠近屏幕边缘时吸附", O.Snap, v => O.Snap = v),
            Col(Toggle("拖到屏幕边缘时探头", O.Peek, v => { O.Peek = v; if (!v) { O.Edge = ""; Position(false); } }), Hint("按住拖近边缘就会探头，往回拉可直接恢复全身。")),
            Toggle("全屏时隐藏桌宠", O.FullScreen, v => { O.FullScreen = v; SyncPet(); }),
            Col(Switch("鼠标穿透", pass, v => { pass = v; InterruptPointer(); PassMouse(pet, v); DismissSpeech(false); }), Hint("穿透后，重新打开应用并点「找回桌宠」即可恢复交互。")),
            Toggle("跟随虚拟桌面", O.Desktops, v => O.Desktops = v), timeRow, recall);
        var hot = Choice(shortcuts.Select(s => s == "" ? "关闭" : "Ctrl + Alt + Shift + " + s).ToArray(), Math.Max(0, Array.IndexOf(shortcuts, O.Shortcut)), i => { ChangeShortcut(shortcuts[i]); Redraw(); });
        Section("暂存舱",
            Col(Toggle("双指张开打开，捏合收起", O.Pinch, v => O.Pinch = v), Hint("支持触屏缩放和转换为 Ctrl + 滚轮的触控板手势。也可在工作台用 Ctrl + J 打开小舱。")),
            Beside(Row(Text("快捷暂存剪贴板"), hot), Btn(traceUntil > DateTime.UtcNow ? "停止诊断" : "诊断手势 30 分钟", () =>
            {
                traceUntil = traceUntil > DateTime.UtcNow ? DateTime.MinValue : DateTime.UtcNow.AddMinutes(30); Redraw();
            })), Cargo.Settings());
        Section("启动与提醒", Switch("登录时启动", LoginEnabled(), Login));
        body.Children.Add(Planner.Settings());
        Section("连接", Connect.Settings());
        var open = Btn("打开本地数据文件夹", () => Process.Start(new ProcessStartInfo(Root) { UseShellExecute = true })); open.HorizontalAlignment = HorizontalAlignment.Left;
        Section("隐私与显示", Col(Switch("演示隐藏", Presenting, Present), Hint("隐藏桌宠、项目浮窗和桌面便签，暂停声音。可在工作台左下角结束演示隐藏。")), open);
        var footer = Beside(Text("Darling   /   CODE · 002     ·     0.1.0   预览版    ·    Windows 43", 12, Muted), Btn("退出 02 · Darling", Quit));
        footer.Margin = new Thickness(4, 12, 4, 0); body.Children.Add(footer);
        return page;
    }
}
