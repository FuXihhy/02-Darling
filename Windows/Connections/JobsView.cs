using System.Windows.Input;
using static Darling.Ui;

namespace Darling;

internal static partial class Connect
{
    static Action? updatePage;
    static event Action? optionsUpdated;
    static bool CanName => prefs.Names && !Hub.Presenting;
    static bool Enabled => prefs.Codex || prefs.Agy;
    static bool Both => prefs.Codex && prefs.Agy;

    static void Names(bool value)
    {
        prefs.Names = value;
        if (!value) Hub.ForgetWork();
        Save();
        PrivacyChanged();
        optionsUpdated?.Invoke();
        Refresh();
    }
    static void Floating(bool value)
    {
        prefs.Float = value;
        if (value) prefs.Collapsed = false;
        Save();
        optionsUpdated?.Invoke();
        Refresh();
    }
    static FrameworkElement DisplayOptions()
    {
        var names = Switch("显示名称", prefs.Names, Names);
        names.IsEnabled = !Hub.Presenting;
        names.ToolTip = "显示对话名和项目名，关闭后同时隐藏列表与浮窗中的名称";
        var floating = Switch("弹幕浮窗", prefs.Float, Floating);
        floating.ToolTip = "在「02の仕事」中显示运行和置顶的任务。点头顶的气泡可收起或展开，空闲时自动隐藏。";
        var controls = Row(names, Gap(16), floating);
        controls.VerticalAlignment = VerticalAlignment.Center;
        void Sync() { names.IsChecked = prefs.Names; floating.IsChecked = prefs.Float; }
        controls.Loaded += (_, _) => optionsUpdated += Sync;
        controls.Unloaded += (_, _) => optionsUpdated -= Sync;
        return controls;
    }
    static Button PinPicker()
    {
        var picker = Plain(new Border(), "设置任务结束后的置顶时间");
        void Render()
        {
            string caption = prefs.Retain == 0 ? (Both ? "关闭" : "关闭置顶") : (Both ? "" : "置顶 ") + prefs.Retain + " 分钟";
            var inner = Row(Mark("pin", 12, charcoal), Gap(4), Label(caption, 12), Gap(4), Label("⌄", 11, secondary));
            picker.Content = Round(inner, Tone("#EFEFEE", "#424145"), 6, 7, 4);
        }
        picker.Click += (_, _) =>
        {
            var menu = Menu();
            foreach (int minutes in Minutes)
                Option(menu, (minutes == prefs.Retain ? "✓  " : "　 ") + (minutes == 0 ? "立即收起" : minutes + " 分钟"), () =>
                {
                    prefs.Retain = minutes;
                    Save();
                    Render();
                    Refresh();
                });
            menu.Items.Add(new Separator());
            Option(menu, "浮窗移回角色旁", () => { positioned = false; FollowPet(); });
            Pop(menu, picker);
        };
        Render();
        return picker;
    }

    static string JobSymbol(Job job, bool floatCard) => job.State switch
    {
        _ when job.Questions > 0 && floatCard => "help",
        JobState.运行中 => "pulse",
        JobState.思考中 => floatCard ? "sparkles" : "dots",
        JobState.正在检查 => "checklist",
        JobState.等待确认 => "hand",
        JobState.本轮结束 => floatCard ? "check" : "flag",
        JobState.中断 => "pause",
        JobState.失败 => "alert",
        _ => "help"
    };
    static string Project(Job job) => CanName && job.Title != null && job.Project != "未分组" && job.Project != job.Title ? job.Project : "";
    static string JobHelp(Job job) => job.Label(CanName) + (Project(job) is { Length: > 0 } project ? " · " + project : "") +
        " · " + (job.Agy ? "打开 Antigravity" : "返回 Codex 会话");
    static Border Questions(int count) => Round(Label("待答 " + count, 10.5, Brush("#8A3A00"), true), Brush("#FFDB91"), 10, 6, 2);
    static void OpenActions(FrameworkElement source, Job job, bool compact)
    {
        var menu = Menu();
        Option(menu, job.Agy ? "打开 Antigravity" : "返回 Codex 会话", () => OpenJob(job.Id));
        if (CanName && job.Title != null)
            Option(menu, "复制对话名", () =>
            {
                if (!CanName || current.FirstOrDefault(j => j.Id == job.Id)?.Title is not string title) return;
                try { Clipboard.SetText(title); } catch { Hub.Say("剪贴板不可用。"); }
            });
        if (compact)
        {
            Option(menu, "添加日历提醒…", () => { if (source.IsLoaded) Remind(source, job); });
            Option(menu, "打开项目动态", () => Hub.Go("项目动态"));
        }
        source.ContextMenu = menu;
    }
    static FrameworkElement JobRow(Job job, List<Action> clocks)
    {
        var color = job.Active ? teal : job.State == JobState.等待确认 ? amber : job.State == JobState.失败 ? rose : secondary;
        var symbol = Round(Mark(JobSymbol(job, false), 17, color), Tint(color, .1), 8);
        symbol.Width = symbol.Height = 34;
        var title = Label(job.Label(CanName), 13, charcoal, true);
        var sourceColor = job.Agy ? Tone("#E8E6F8", "#403C56") : Tone("#EFEFEF", "#3D3C40");
        var info = Row(Round(Label(job.Source, 10.5, charcoal, true), sourceColor, 10, 6, 1),
            Gap(7), Label(job.State.ToString(), 11.5, color));
        if (job.Questions > 0) { info.Children.Add(Gap(7)); info.Children.Add(Questions(job.Questions)); }
        var project = Project(job);
        var group = Label(project == "" ? "" : "  ·  " + project, 11.5, secondary);
        var updated = Label(job.Updated == DateTime.MinValue ? "" : job.Updated.ToLocalTime().ToString("  ·  M月d日 HH:mm"), 11.5, secondary);
        var caption = Edge(Edge(group, info, Dock.Left), updated);
        caption.HorizontalAlignment = HorizontalAlignment.Left;
        var clock = Label("", 11.5, secondary);
        clock.ToolTip = job.Estimated ? "未确认本轮开始时间，从桌宠发现运行时开始计时。" : "本轮耗时";
        void Time() => clock.Text = job.Elapsed(DateTime.UtcNow);
        Time();
        if (job.Active || job.State == JobState.等待确认) clocks.Add(Time);
        var labels = Col(title, Gap(0, 2), caption);
        labels.VerticalAlignment = VerticalAlignment.Center;
        var open = Plain(Edge(Edge(labels, Row(symbol, Gap(12)), Dock.Left), Row(Gap(6), clock, Gap(10), Mark("arrow", 11, secondary))),
            JobHelp(job), () => OpenJob(job.Id));
        OpenActions(open, job, false);
        var remind = GlyphButton("calendar.badge.plus", "添加日历提醒", size: 16, color: rose);
        remind.Margin = new(10, 0, 0, 0);
        remind.Click += (_, _) => Remind(remind, job);
        var row = Round(Edge(open, remind), Brushes.Transparent, 9, 3, 0);
        row.Height = 61;
        row.MouseEnter += (_, _) => row.Background = Tone("#0C000000", "#0CFFFFFF");
        row.MouseLeave += (_, _) => row.Background = Brushes.Transparent;
        return Col(row, Rule());
    }
    static FrameworkElement Centered(string symbol, string title, string caption, FrameworkElement? action = null)
    {
        var content = Col(Mark(symbol, 44, symbol == "network" ? Red : secondary), Gap(0, 14), Label(title, 18, charcoal, true), Gap(0, 14));
        var description = Text(caption, 13, secondary);
        description.TextAlignment = TextAlignment.Center;
        description.LineHeight = 21;
        description.MaxWidth = 475;
        content.Children.Add(description);
        if (action != null) { content.Children.Add(Gap(0, 12)); content.Children.Add(action); }
        if (!Enabled)
        {
            content.Children.Add(Gap(0, 14));
            content.Children.Add(Label("随时可以断开，下次启动会记住你的选择。", 11, secondary));
        }
        foreach (FrameworkElement child in content.Children) child.HorizontalAlignment = HorizontalAlignment.Center;
        content.VerticalAlignment = VerticalAlignment.Center;
        content.HorizontalAlignment = HorizontalAlignment.Center;
        return content;
    }
    public static FrameworkElement Jobs()
    {
        var rows = Col();
        var body = new Border();
        var list = Scroll(rows);
        var footer = new Border { Margin = new(0, 16, 0, 0) };
        var search = Input();
        search.Background = Brushes.Transparent;
        search.Margin = new(0);
        search.Padding = new(2, 0, 2, 0);
        search.BorderThickness = new(0);
        search.VerticalContentAlignment = VerticalAlignment.Center;
        search.ToolTip = "搜索对话、项目或来源，如 Antigravity";
        var clear = GlyphButton("xmark", "清空搜索", search.Clear, 10);
        clear.Width = 15;
        clear.Visibility = Visibility.Collapsed;
        var field = Round(Edge(Edge(Placeholder(search, "搜索对话或项目"), Row(Icon("magnifyingglass", 13, secondary), Gap(4)), Dock.Left), clear),
            Tone("#F0F0EF", "#373639"), 9, 9, 0);
        field.Width = 197;
        field.Height = 28;
        field.Margin = new(0, 0, 18, 0);
        var source1 = Switch("Codex", prefs.Codex, on => ChangeSource(0, on));
        var source2 = Switch("Antigravity", prefs.Agy, on => ChangeSource(1, on));
        source1.ToolTip = "接入本机 Codex 项目动态";
        source2.ToolTip = "接入本机 Antigravity 项目动态";
        var heading = Edge(Label("项目动态", 25, charcoal, true), Row(field, source1, Gap(16), source2));
        var controls = new Border { Margin = new(0, 18, 0, 18) };
        var panel = Edge(Edge(body, Col(heading, controls), Dock.Top), footer, Dock.Bottom);
        panel.Margin = new(24);

        int filter = 0, source = 0;
        string? project = null;
        bool updating = false;
        var elapsed = new List<Action>();
        var filters = new Border();
        string? Problem() => string.Join("  ", sources.Where(s => s.Error != null).Select(s => s.Error));
        void Reload() { foreach (var s in sources) s.Poll(true); }
        void Choose(int index) { filter = index; RebuildFilter(); Draw(); }
        void RebuildFilter()
        {
            var segment = Segments(["最近", "运行中", "待操作", "已结束"], filter, index => { filter = index; Draw(); });
            segment.Width = 254;
            var fields = Row(segment, Gap(Both ? 6 : 8));
            if (Both)
            {
                var picker = Choice(["全部来源", "Codex", "Antigravity"], source, index => { source = index; Draw(); });
                picker.Width = 113; picker.Margin = new(0, 0, 6, 0);
                fields.Children.Add(picker);
            }
            if (CanName)
            {
                string[] labels = ["所有项目", .. current.Select(j => j.Project).Distinct().Order()];
                var picker = Choice(labels, Math.Max(0, Array.IndexOf(labels, project)), index =>
                {
                    project = index == 0 ? null : labels[index];
                    Draw();
                });
                picker.Width = Both ? 110 : 150; picker.Margin = new(0);
                fields.Children.Add(picker);
            }
            filters.Child = Edge(fields, PinPicker());
        }
        void Draw()
        {
            if (updating || !Enabled) return;
            elapsed.Clear();
            rows.Children.Clear();
            if (sources.Where(s => s.Enabled).All(s => s.Error != null))
            {
                body.Child = Centered("alert", "连接暂不可用", Problem()!, Btn("重新连接", Reload, true));
                return;
            }
            foreach (var job in current)
            {
                if (filter == 1 && !job.Active || filter == 2 && job.Waiting == 0 ||
                    filter == 3 && !job.Finished || source == 1 && job.Agy || source == 2 && !job.Agy) continue;
                if (CanName && (project != null && job.Project != project ||
                    !string.Join(" ", job.Label(true), job.Project, job.Source).Contains(search.Text.Trim(), StringComparison.CurrentCultureIgnoreCase))) continue;
                rows.Children.Add(JobRow(job, elapsed));
            }
            if (rows.Children.Count > 0) body.Child = list;
            else if (current.Length > 0)
                body.Child = Centered("tray", "没有匹配的任务", "当前筛选下没有记录。", Btn("清除筛选", () =>
                {
                    project = null; source = 0; search.Clear(); Choose(0);
                }));
            else if (sources.Any(s => s.Enabled && s.Last == null && s.Error == null))
                body.Child = Centered("pulse", "正在检查本机项目…", "");
            else body.Child = Centered("tray", "暂无本机记录", "新的本地记录会在这里出现。");
        }
        search.TextChanged += (_, _) => { clear.Visibility = search.Text.Length == 0 ? Visibility.Collapsed : Visibility.Visible; Draw(); };
        Job[]? rendered = null;
        (bool, bool, bool, string?, bool) previous = default;
        var stamp = Label("", 11.5, secondary);
        void Update()
        {
            var error = Problem();
            DateTime? updated = sources.Max(s => s.Last);
            stamp.Text = updated?.ToLocalTime().ToString("HH:mm:ss") ?? "";
            var options = (prefs.Codex, prefs.Agy, CanName, error, updated.HasValue);
            if (rendered != null && previous == options && rendered.SequenceEqual(current))
            {
                foreach (var draw in elapsed) draw();
                return;
            }
            previous = options;
            rendered = current;
            updating = true;
            controls.Visibility = footer.Visibility = Enabled ? Visibility.Visible : Visibility.Collapsed;
            field.Visibility = Enabled && CanName ? Visibility.Visible : Visibility.Collapsed;
            if (!CanName || !Enabled) { search.Clear(); project = null; }
            if (!Both) source = 0;
            if (!Enabled)
            {
                filter = 0;
                body.Child = Centered("network", "关注本机项目",
                    "在右上角开启 Codex 或 Antigravity，也可以同时开启。\n02 只读本机会话摘要，显示对话名、项目名和运行状态。", DisplayOptions());
                controls.Child = null;
            }
            else
            {
                if (project != null && !current.Any(j => j.Project == project)) project = null;
                RebuildFilter();
                var active = Plain(Row(Mark("pulse", 16, teal), Gap(5), Label(current.Count(j => j.Active) + " 运行", 13, teal)),
                    "筛选所有正在运行的项目", () => { project = null; Choose(filter == 1 ? 0 : 1); });
                var waiting = Plain(Row(Mark("hand", 15, amber), Gap(5), Label(current.Sum(j => j.Waiting) + " 待操作", 13, amber)),
                    "筛选待回答或待确认的项目，运行中的项目也可能有待答问题", () => { project = null; Choose(filter == 2 ? 0 : 2); });
                var counters = Edge(Row(active, Gap(15), waiting), Row(DisplayOptions(), Gap(12), GlyphButton("arrow.clockwise", "立即刷新", Reload)));
                controls.Child = null;
                var stack = Col(counters, Gap(0, 14));
                if (filters.Parent is Panel old) old.Children.Remove(filters);
                stack.Children.Add(filters);
                controls.Child = stack;
                string caption = prefs.Agy ? (prefs.Codex ? "点击 Codex 可直达会话，点击 Antigravity 会打开应用。" : "点击 Antigravity 任务会打开应用。") +
                    (CanName ? "右键可复制 Antigravity 对话名。" : "") :
                    "仅显示本地轮次。结束不等于项目成功，活动超过 30 分钟未更新则标为未知。";
                if (stamp.Parent is Panel owner) owner.Children.Remove(stamp);
                footer.Child = updated == null ? null : Edge(!string.IsNullOrEmpty(error) ?
                    Edge(Text(error, 11.5, amber), Small("重试", Reload)) : Text(caption, 11.5, secondary), stamp);
            }
            updating = false;
            Draw();
        }
        panel.Loaded += (_, _) => { updatePage = Update; Update(); };
        panel.Unloaded += (_, _) => { if (updatePage == Update) updatePage = null; };
        Update();
        return panel;
    }
}
