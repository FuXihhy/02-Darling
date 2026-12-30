using System.Windows.Input;
using System.Windows.Media.Imaging;
using static Darling.Ui;

namespace Darling;

internal static partial class Connect
{
    static readonly SolidColorBrush teal = Brush("#11756A"), amber = Brush("#A9550C");
    static Action? updatePage;
    static Window? floatWindow;
    static bool positioned;
    static Job[] displayed = [];
    static bool displayedNames;
    static int displayedCount;
    static event Action? optionsUpdated;
    static readonly List<Action> floatClocks = [];

    static bool CanName => prefs.Names && !Hub.Presenting;
    static DockPanel Edge(UIElement body, UIElement side, Dock placement = Dock.Right)
    {
        var panel = new DockPanel();
        DockPanel.SetDock(side, placement);
        panel.Children.Add(side);
        panel.Children.Add(body);
        return panel;
    }
    static TextBlock Hint(string text)
    {
        var label = Text(text, 12, Muted);
        label.Margin = new(4, 5, 4, 5);
        return label;
    }
    static Button Small(string text, Action action)
    {
        var button = Btn(text, action);
        button.FontSize = 12;
        button.Padding = new(8, 4, 8, 4);
        return button;
    }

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
    static WrapPanel JobOptions(bool settings)
    {
        var names = Check("显示名称", prefs.Names, Names);
        names.IsEnabled = !Hub.Presenting;
        var floatToggle = Check("工作浮窗", prefs.Float, Floating);
        var switches = Wrap(Check("Codex", prefs.Codex, value => ChangeSource(0, value)),
            Check("Antigravity", prefs.Agy, value => ChangeSource(1, value)), names, floatToggle);
        if (!settings) switches.Children.Add(Small("刷新", () => { foreach (var s in sources) s.Poll(true); }));
        void Sync() { names.IsChecked = prefs.Names; floatToggle.IsChecked = prefs.Float; }
        switches.Loaded += (_, _) => optionsUpdated += Sync;
        switches.Unloaded += (_, _) => optionsUpdated -= Sync;
        return switches;
    }
    static WrapPanel PinOptions() => Wrap(Hint("结束后置顶"),
        Choice(Minutes.Select(m => m == 0 ? "立即收起" : m + " 分钟").ToArray(), Array.IndexOf(Minutes, prefs.Retain),
            i => { prefs.Retain = Minutes[i]; Save(); Refresh(); }),
        Small("移回角色旁", () => { positioned = false; FollowPet(); }));

    static Border JobCard(Job job, bool compact, List<Action> clocks)
    {
        string label = job.Label(CanName);
        string project = CanName && job.Title != null && job.Project != "未分组" && job.Project != job.Title ? " · " + job.Project : "";
        string status = job.State + (job.Questions > 0 ? " · 待答 " + job.Questions : "");
        var color = job.Waiting > 0 ? amber : job.Active || job.State == JobState.本轮结束 ? teal :
            job.State == JobState.失败 ? Red : Muted;
        var time = Text("", 12, Muted);
        time.Margin = new(8, 0, 0, 0);
        time.ToolTip = job.Estimated ? "从首次观测到运行开始估算" : "本轮耗时";
        void UpdateTime()
        {
            var now = DateTime.UtcNow;
            time.Text = job.Elapsed(now);
            if (compact && job.Finished && job.End != null)
            {
                var left = TimeSpan.FromMinutes(prefs.Retain) - (now - job.End.Value);
                if (left > TimeSpan.Zero) time.Text += " · 置顶 " + left.ToString(@"mm\:ss");
            }
        }
        UpdateTime();
        if (job.Active || job.State == JobState.等待确认 || compact && job.Finished) clocks.Add(UpdateTime);
        var name = Text(label, compact ? 13 : 15, Ink, true);
        name.TextTrimming = TextTrimming.CharacterEllipsis;
        name.TextWrapping = TextWrapping.NoWrap;
        name.Cursor = Cursors.Hand;
        name.MouseLeftButtonUp += (_, _) => OpenJob(job.Id);
        name.ToolTip = label + project + "\n" + (job.Agy ? "打开 Antigravity" : "返回 Codex 会话");
        var caption = Text(job.Source + project, 12, Muted);
        caption.TextTrimming = TextTrimming.CharacterEllipsis;
        caption.TextWrapping = TextWrapping.NoWrap;
        caption.Margin = new(0, 4, 0, 0);
        if (CanName)
        {
            var copy = new MenuItem { Header = "复制对话名" };
            copy.Click += (_, _) => { if (CanName) try { Clipboard.SetText(label); } catch { Hub.Say("剪贴板不可用。"); } };
            name.ContextMenu = new ContextMenu { Items = { copy } };
        }

        var menu = new ContextMenu();
        void Add(string text, Func<DateTime> date)
        {
            var option = new MenuItem { Header = text };
            option.Click += (_, _) =>
            {
                if (!sources[job.Agy ? 1 : 0].Enabled) return;
                var start = date();
                if (start <= DateTime.Now) { Info("这个时间已过，请重新选择。"); return; }
                string title = CanName ? "查看「" + job.Label(true) + "」" : "查看 " + job.Source + " 对话";
                Planner.Schedule(title[..Math.Min(title.Length, 160)], job.Link, start, [0], requireReminder: true);
            };
            menu.Items.Add(option);
        }
        Add("半小时后", () => DateTime.Now.AddMinutes(30));
        if (DateTime.Now.Hour < 20) Add("今晚 20:00", () => DateTime.Today.AddHours(20));
        Add("明早 09:00", () => DateTime.Today.AddDays(1).AddHours(9));
        Add("自定义日期和提前量…", () => DateTime.Now.AddMinutes(30));
        var remind = Small("提醒", () => menu.IsOpen = true);
        menu.PlacementTarget = remind;
        var source = Col(name, caption);
        source.Margin = new(0, 0, 9, 0);
        var state = Text(status, 12, color, true);
        if (compact)
        {
            var footer = Edge(state, Row(time, remind));
            var card = Card(Col(source, footer), 9);
            card.Background = Brush(job.Waiting > 0 ? "#FFF4D8" : job.Finished ? "#FFE8E7" : "#E0F6EE");
            card.BorderBrush = Brush(job.Waiting > 0 ? "#F2BD72" : job.Finished ? "#E6A1AA" : "#84C9BC");
            return card;
        }
        var open = Small(job.Agy ? "打开应用" : "返回会话", () => OpenJob(job.Id));
        var actions = Row(state, time, open, remind);
        return Card(Edge(source, actions), 12);
    }

    public static FrameworkElement Jobs()
    {
        var rows = Col();
        var status = Hint("");
        var search = Input("", 155);
        search.ToolTip = "搜索对话、项目或来源";
        var controls = Col();
        bool updating = false;
        var elapsed = new List<Action>();
        var filter = Choice(["最近", "运行中", "待操作", "已结束"], 0, _ => { });
        var source = Choice(["全部来源", "Codex", "Antigravity"], 0, _ => { });
        var project = new ComboBox
        {
            Width = 136,
            Margin = new(5),
            Padding = new(7, 5, 7, 5),
            VerticalAlignment = VerticalAlignment.Center
        };
        project.SelectionChanged += (_, _) => Draw();
        filter.SelectionChanged += (_, _) => Draw();
        source.SelectionChanged += (_, _) => Draw();
        search.TextChanged += (_, _) => Draw();
        var named = Wrap(project, Hint("搜索"), search);
        var active = Small("", () => filter.SelectedIndex = filter.SelectedIndex == 1 ? 0 : 1);
        var waiting = Small("", () => filter.SelectedIndex = filter.SelectedIndex == 2 ? 0 : 2);
        active.Foreground = teal;
        waiting.Foreground = amber;
        controls.Children.Add(Wrap(active, waiting, PinOptions()));
        controls.Children.Add(Wrap(filter, source, named));
        var header = Col(Edge(Text("项目动态", 25, Ink, true), JobOptions(false)),
            Hint("仅在连接后只读本机会话索引。Codex 还会匹配活动会话中的提问和回复标记。"), controls);
        var page = Edge(Edge(Scroll(rows), status, Dock.Bottom), header, Dock.Top);
        page.Margin = new(22);
        void Reset()
        {
            search.Clear();
            project.SelectedIndex = source.SelectedIndex = filter.SelectedIndex = 0;
        }
        void Draw()
        {
            if (updating) return;
            elapsed.Clear();
            rows.Children.Clear();
            if (!prefs.Agy && !prefs.Codex)
            {
                var intro = Col(Text("关注本机项目", 20, Ink, true),
                    Hint("勾选上方的 Codex 或 Antigravity，即可在这里查看运行状态和本轮耗时。"),
                    Hint("工作浮窗会显示正在运行、待回答或刚刚结束的任务。点击会话可回到原应用。"),
                    Hint("共享屏幕前，可关闭「显示名称」或「工作浮窗」。关闭连接后停止读取，退出后会记住你的选择。"));
                intro.Margin = new(20, 28, 20, 28);
                rows.Children.Add(Card(intro));
                return;
            }
            foreach (var job in current)
            {
                if (filter.SelectedIndex == 1 && !job.Active || filter.SelectedIndex == 2 && job.Waiting == 0 ||
                    filter.SelectedIndex == 3 && !job.Finished || source.SelectedIndex == 1 && job.Agy || source.SelectedIndex == 2 && !job.Agy)
                    continue;
                if (CanName && (project.SelectedIndex > 0 && job.Project != (string)project.SelectedItem ||
                    !string.Join(" ", job.Label(true), job.Project, job.Source).Contains(search.Text.Trim(), StringComparison.CurrentCultureIgnoreCase))) continue;
                rows.Children.Add(JobCard(job, false, elapsed));
            }
            if (rows.Children.Count == 0)
                rows.Children.Add(Card(Col(Heading(current.Length > 0 ? "没有匹配的任务" :
                    sources.Any(s => s.Enabled && s.Last == null && s.Error == null) ? "正在检查本机项目…" : "暂无本机记录"),
                    current.Length > 0 ? (UIElement)Small("清除筛选", Reset) : Hint("连接成功后，新的本地记录会自动出现在这里。"))));
        }
        Job[]? rendered = null;
        (bool, bool, bool) previous = default;
        void Update()
        {
            var errors = string.Join("\n", sources.Where(s => s.Error != null).Select(s => s.Error));
            status.Text = errors.Length > 0 ? errors : "超过 30 分钟没有新动态时，状态标为未知。≈ 表示从首次观测到运行开始估算。";
            status.Foreground = errors.Length > 0 ? amber : Muted;
            var options = (prefs.Codex, prefs.Agy, CanName);
            if (rendered != null && previous == options && rendered.SequenceEqual(current))
            {
                foreach (var draw in elapsed) draw();
                return;
            }
            previous = options;
            rendered = current;
            updating = true;
            controls.Visibility = prefs.Codex || prefs.Agy ? Visibility.Visible : Visibility.Collapsed;
            active.Content = current.Count(j => j.Active) + " 运行中";
            waiting.Content = current.Sum(j => j.Waiting) + " 待操作";
            if (!CanName) search.Clear();
            named.Visibility = CanName ? Visibility.Visible : Visibility.Collapsed;
            string? selected = project.SelectedItem as string;
            string[] labels = ["所有项目", .. current.Where(j => CanName).Select(j => j.Project).Distinct().Order()];
            project.ItemsSource = labels;
            project.SelectedIndex = Math.Max(0, Array.IndexOf(labels, selected));
            source.Visibility = prefs.Codex && prefs.Agy ? Visibility.Visible : Visibility.Collapsed;
            if (source.Visibility != Visibility.Visible) source.SelectedIndex = 0;
            if (!prefs.Codex && !prefs.Agy) Reset();
            updating = false;
            Draw();
        }
        page.Loaded += (_, _) => { updatePage = Update; Update(); };
        page.Unloaded += (_, _) => { if (updatePage == Update) updatePage = null; };
        Update();
        return page;
    }

    static void ShowFloat()
    {
        if (Hub.Testing || stopped || hidden || Hub.Presenting || !prefs.Float || prefs.Collapsed || cards.Length == 0 || Hub.Fullscreen())
        {
            floatWindow?.Hide();
            if (cards.Length == 0 || CanName != displayedNames)
            {
                displayed = [];
                floatClocks.Clear();
                if (floatWindow != null) floatWindow.Content = null;
            }
            return;
        }
        if (floatWindow == null)
        {
            var window = floatWindow = new Window
            {
                Title = "02の仕事",
                ShowInTaskbar = false,
                Width = 314,
                WindowStyle = WindowStyle.None,
                ResizeMode = ResizeMode.NoResize,
                AllowsTransparency = true,
                Background = Brushes.Transparent,
                ShowActivated = false,
                Topmost = true,
                SizeToContent = SizeToContent.Height
            };
            window.Closing += (_, e) =>
            {
                if (!stopped && !Application.Current.Dispatcher.HasShutdownStarted) { e.Cancel = true; ToggleFloat(); }
            };
            window.Closed += (_, _) => floatWindow = null;
        }
        var latest = cards.Take(4).ToArray();
        floatWindow.Topmost = Hub.O.Topmost;
        if (floatWindow.Content == null || !displayed.SequenceEqual(latest) || CanName != displayedNames || displayedCount != cards.Length)
        {
            displayed = latest;
            displayedCount = cards.Length;
            displayedNames = CanName;
            floatClocks.Clear();
            var title = Text("02 の 仕事", 15, Brushes.White, true);
            title.Margin = new(6, 0, 0, 0);
            title.Cursor = Cursors.SizeAll;
            title.MouseLeftButtonDown += (_, e) =>
            {
                if (e.LeftButton == MouseButtonState.Pressed && floatWindow != null)
                {
                    positioned = true;
                    floatWindow.DragMove();
                }
            };
            var avatar = Small("", () => Hub.Go("我的 02"));
            avatar.Background = Brushes.Transparent;
            avatar.Padding = new(0);
            avatar.Content = Avatar();
            avatar.ToolTip = "返回我的 02";
            var menu = new ContextMenu();
            void Add(string label, Action action)
            {
                var option = new MenuItem { Header = label };
                option.Click += (_, _) => action();
                menu.Items.Add(option);
            }
            Add("打开项目动态", () => Hub.Go("项目动态"));
            Add(CanName ? "隐藏对话和项目名称" : "显示对话和项目名称", () => Names(!prefs.Names));
            Add("移回桌宠旁", () => { positioned = false; FollowPet(); });
            Add("关闭工作浮窗", () => Floating(false));
            var more = Small("•••", () => menu.IsOpen = true);
            more.ToolTip = "工作浮窗设置";
            menu.PlacementTarget = more;
            var count = Text(displayedCount + " 项", 11, Brush("#C6F5E4"), true);
            count.Margin = new(4, 0, 6, 0);
            var head = new Border
            {
                Child = Edge(Edge(title, avatar, Dock.Left), Row(count, Small("收起", ToggleFloat), more)),
                Background = Brush("#452B3C"),
                CornerRadius = new(20),
                Padding = new(2, 1, 6, 1),
                Margin = new(3)
            };
            var body = Col(head);
            foreach (var job in latest) body.Children.Add(JobCard(job, true, floatClocks));
            if (cards.Length > latest.Length) body.Children.Add(Small("查看全部 " + cards.Length + " 项", () => Hub.Go("项目动态")));
            floatWindow.Content = Scroll(body);
        }
        else foreach (var draw in floatClocks) draw();
        if (!floatWindow.IsVisible)
        {
            FollowPet();
            floatWindow.Show();
        }
        FollowPet();
    }
    public static void FollowPet()
    {
        if (floatWindow is not Window window || hidden || prefs.Collapsed) return;
        Rect pet = Hub.PetBounds;
        Rect area = Hub.WorkArea(pet);
        window.MaxHeight = area.Height;
        double x = positioned ? window.Left : pet.Right + window.Width + 12 <= area.Right ? pet.Right + 12 : pet.Left - window.Width - 12;
        double y = positioned ? window.Top : pet.Top;
        window.Left = Math.Clamp(x, area.Left, Math.Max(area.Left, area.Right - window.Width));
        window.Top = Math.Clamp(y, area.Top, Math.Max(area.Top, area.Bottom - window.ActualHeight));
        if (window.IsVisible) Hub.FollowDesktop(window, false);
    }

    static FrameworkElement Avatar()
    {
        // Reuse the original resource and face coordinates used by PetBadge.
        var art = new BitmapImage(new Uri("pack://application:,,,/Portrait.png"));
        var face = new ImageBrush(art)
        {
            ViewboxUnits = BrushMappingMode.Absolute,
            Viewbox = new Rect(173, 0, 683, 683),
            Stretch = Stretch.Fill
        };
        var picture = new System.Windows.Shapes.Ellipse { Fill = face };
        RenderOptions.SetBitmapScalingMode(picture, BitmapScalingMode.HighQuality);
        return new Border { Width = 33, Height = 33, CornerRadius = new(17), Background = Pale, Child = picture };
    }
}
