using System.Windows.Controls.Primitives;
using System.Windows.Input;

namespace Darling;

internal static partial class Planner
{
    public static bool AddReminder(string title, string? link, DateTime when, IEnumerable<int> offsets)
    {
        if (blocked || title.Trim().Length is 0 or > 160 || when.Year is < 2 or > 9998 ||
            !string.IsNullOrWhiteSpace(link) && Link(link) == null) return false;
        var utc = DateTime.UtcNow;
        var valid = offsets.Where(m => m is >= 0 and <= MaxOffset && Trigger(when, m) > utc).ToHashSet();
        if (valid.Count == 0) return false;
        var entry = new Entry { Title = title.Trim(), Link = Link(link ?? "") };
        entry.Prepare(when, 0, false, valid, utc, creating: true);
        Attach(entry);
        if (!Save()) { Detach(entry); return false; }
        refreshCalendar?.Invoke();
        refreshTasks?.Invoke();
        return true;
    }
    private static Button Chip(string title, Action click, bool highlight = false, double size = 12, double height = 25)
    {
        var button = Plain(Caption(title, size, highlight ? Brushes.White : BodyInk, highlight), click, title, 6);
        button.Background = highlight ? AccentFill : Soft;
        button.Height = height;
        return button;
    }
    private static Button Stepper(string name, Action click)
    {
        var b = Symbol(name, click, name == "left" ? "上一页" : "下一页", BodyInk, 14, 22);
        b.Width = 34;
        b.Background = Soft;
        return b;
    }
    private static Button MonthLabel(DateTime current, Action<DateTime> select, double size = 15)
    {
        var name = Caption($"{current.Year} 年 {current.Month} 月", size, BodyInk, true);
        Button button = null!;
        button = Plain(Ui.Row(name, Space(Icon("down", 12), 6)), () =>
        {
            Popover(button, close =>
            {
                var year = current.Year;
                var months = new UniformGrid { Columns = 4 };
                var jump = Ui.Input(year.ToString(), 73);
                void Refresh()
                {
                    year = Math.Clamp(year, 2, 9998);
                    jump.Text = year.ToString();
                    months.Children.Clear();
                    for (int m = 1; m <= 12; m++)
                    {
                        int month = m;
                        months.Children.Add(Space(Chip($"{m} 月", () =>
                        {
                            if (int.TryParse(jump.Text, out int input)) year = Math.Clamp(input, 2, 9998);
                            close();
                            select(new DateTime(year, month, Math.Min(current.Day, DateTime.DaysInMonth(year, month))));
                        }, current.Year == year && current.Month == month), 2, 2, 2, 2));
                    }
                }
                var prev = Stepper("left", () => { year--; Refresh(); });
                var next = Stepper("right", () => { year++; Refresh(); });
                var body = Ui.Col(Dock(jump, left: prev, right: next), Space(months, 0, 7));
                body.Width = 216;
                jump.TextAlignment = TextAlignment.Center;
                jump.LostKeyboardFocus += (_, _) => { if (int.TryParse(jump.Text, out int v)) year = Math.Clamp(v, 2, 9998); jump.Text = year.ToString(); };
                jump.PreviewKeyDown += (_, e) =>
                {
                    if (e.Key != Key.Enter || !int.TryParse(jump.Text, out int v)) return;
                    e.Handled = true;
                    close();
                    select(current.AddYears(Math.Clamp(v, 2, 9998) - current.Year));
                };
                Refresh();
                return body;
            });
        }, "选择年月");
        button.HorizontalAlignment = HorizontalAlignment.Left;
        return button;
    }
    private static UniformGrid Weekdays()
    {
        var names = new UniformGrid { Columns = 7, Height = 24 };
        foreach (var day in "一二三四五六日") names.Children.Add(new TextBlock
        {
            Text = day.ToString(),
            FontSize = 11,
            Foreground = Secondary,
            FontWeight = FontWeights.SemiBold,
            VerticalAlignment = VerticalAlignment.Center,
            HorizontalAlignment = HorizontalAlignment.Center
        });
        return names;
    }
    public static FrameworkElement DateChooser(DateTime selected, Action<DateTime> change, bool shortcuts = true)
    {
        var current = selected.Date;
        int preferred = current.Day;
        var root = Ui.Col();
        root.Width = 282;
        void Choose(DateTime date, bool keep = false)
        {
            if (date.Year is < 2 or > 9998) return;
            current = date.Date;
            if (!keep) preferred = date.Day;
            Draw();
            change(current);
        }
        void Move(int delta)
        {
            var next = current.AddMonths(delta);
            Choose(next.AddDays(Math.Min(preferred, DateTime.DaysInMonth(next.Year, next.Month)) - next.Day), true);
        }
        void Draw()
        {
            root.Children.Clear();
            root.Children.Add(Dock(MonthLabel(current, d => Choose(d)), right: Ui.Row(Stepper("left", () => Move(-1)), Space(Stepper("right", () => Move(1)), 8))));
            root.Children.Add(Space(Weekdays(), 0, 3));
            var days = new UniformGrid { Columns = 7, Height = 174 };
            var start = Monday(new DateTime(current.Year, current.Month, 1));
            var count = (int)(new DateTime(current.Year, current.Month, 1).AddMonths(1) - start).TotalDays;
            for (int i = 0; i < (count > 35 ? 42 : 35); i++)
            {
                var date = start.AddDays(i);
                bool pick = date == current, today = date == DateTime.Today;
                var digit = Caption(date.Day.ToString(), 13, pick ? Brushes.White : today ? Accent : date.Month == current.Month ? BodyInk : MidGrey, pick || today);
                digit.HorizontalAlignment = HorizontalAlignment.Center;
                var circle = Tile(digit, pick ? AccentFill : Brushes.Transparent, 13);
                circle.Width = circle.Height = 26;
                if (today && !pick) { circle.BorderBrush = Accent; circle.BorderThickness = new Thickness(1); }
                days.Children.Add(Plain(circle, () => Choose(date), LabelDay(date)));
            }
            root.Children.Add(days);
            if (!shortcuts) return;
            root.Children.Add(Space(Rule(), 0, 7, 0, 7));
            root.Children.Add(Dock(new Border(), left: Ui.Row(Chip("  今天  ", () => Choose(DateTime.Today)),
                Space(Chip("  明天  ", () => Choose(DateTime.Today.AddDays(1))), 8)), right: Chip("  一周后  ", () => Choose(current.AddDays(7)))));
        }
        root.PreviewMouseWheel += (_, e) => { Move(-Math.Sign(e.Delta)); e.Handled = true; };
        Draw();
        return root;
    }
    public static FrameworkElement TimeChooser(DateTime selected, Action<DateTime?> change, Func<DateTime>? currentDay = null)
    {
        var time = Ui.Input(selected.ToString("HH:mm"), 80);
        time.TextAlignment = TextAlignment.Center;
        time.FontSize = 15;
        time.MaxLength = 5;
        time.ToolTip = "输入 0907 或 9:07，滚轮调分钟，Shift + 滚轮调小时";
        var presets = new UniformGrid { Columns = 4 };
        DateTime? assigned = null;
        DateTime Day() => (currentDay?.Invoke() ?? selected).Date;
        DateTime? Value() => assigned ?? Clock(Day(), time.Text);
        void Set(DateTime d)
        {
            if (d.Year is < 2 or > 9998) return;
            assigned = d;
            selected = d;
            try { time.Text = d.ToString("HH:mm"); time.CaretIndex = time.Text.Length; }
            finally { assigned = null; }
        }
        void Adjust(int delta, bool wheel = false)
        {
            var d = Value() ?? selected;
            if (wheel)
            {
                int h = d.Hour, m = d.Minute;
                if (Keyboard.Modifiers.HasFlag(ModifierKeys.Shift)) h = (h + delta + 24) % 24;
                else m = (m + delta + 60) % 60;
                d = d.Date.AddHours(h).AddMinutes(m);
            }
            else
            {
                // A fixed interval can cross midnight or a daylight saving transition.
                d = Trigger(d, 0).AddMinutes(delta).ToLocalTime();
            }
            if (wheel && TimeZoneInfo.Local.IsInvalidTime(DateTime.SpecifyKind(d, DateTimeKind.Unspecified)))
            {
                int sign = Math.Sign(delta);
                for (int i = 0; i < 24 && TimeZoneInfo.Local.IsInvalidTime(DateTime.SpecifyKind(d, DateTimeKind.Unspecified)); i++)
                    d = d.Date.AddHours((d.Hour + sign + 24) % 24).AddMinutes(d.Minute);
            }
            Set(d);
        }
        void Update()
        {
            presets.Children.Clear();
            var d = Value();
            foreach (int hour in new[] { 9, 12, 15, 20 })
                presets.Children.Add(Space(Chip($"{hour:00}:00", () => Set(Day().AddHours(hour)), d?.Hour == hour && d?.Minute == 0), 2, 0, 2));
            time.Foreground = d == null ? Accent : BodyInk;
        }
        time.TextChanged += (_, _) => { Update(); change(Value()); };
        time.PreviewMouseWheel += (_, e) => { Adjust(Math.Sign(e.Delta), true); e.Handled = true; };
        time.PreviewKeyDown += (_, e) =>
        {
            if (e.Key is Key.Up or Key.Down) { Adjust(e.Key == Key.Up ? 1 : -1, true); e.Handled = true; }
        };
        time.LostKeyboardFocus += (_, _) => { if (Value() is DateTime d) Set(d); };
        var down = Symbol("down", () => { }, "选择时间", BodyInk, 14);
        down.Background = Soft;
        down.Click += (_, _) => Popover(down, close =>
        {
            var d = Value() ?? selected;
            var h = Ui.Col(); var m = Ui.Col();
            for (int i = 0; i < 60; i++)
            {
                int idx = i;
                if (i < 24) h.Children.Add(Chip(i.ToString("00"), () => Set(Day().AddHours(idx).AddMinutes((Value() ?? selected).Minute)), d.Hour == i));
                m.Children.Add(Chip(i.ToString("00"), () => { Set(Day().AddHours((Value() ?? selected).Hour).AddMinutes(idx)); close(); }, d.Minute == i));
            }
            var hours = Ui.Scroll(h); var mins = Ui.Scroll(m);
            hours.Height = mins.Height = 152; hours.Width = mins.Width = 64;
            hours.Loaded += (_, _) => hours.ScrollToVerticalOffset((d.Hour - 2) * 25);
            mins.Loaded += (_, _) => mins.ScrollToVerticalOffset((d.Minute - 2) * 25);
            return Ui.Row(hours, Space(mins, 5));
        });
        Update();
        var body = Ui.Col(Ui.Row(time, Space(down, 2, 0, 9), Chip("−15 分", () => Adjust(-15)), Space(Chip("+15 分", () => Adjust(15)), 6)),
            Space(presets, 0, 5));
        body.Width = 256;
        return new Border { Width = 282, Child = body };
    }

    public static FrameworkElement ReminderChoices(HashSet<int> selected, Action<HashSet<int>> change, Func<int, bool>? expired = null)
    {
        int[] standard = [0, 5, 10, 15, 30, 60, 120, 1440];
        var leads = new HashSet<int>(selected);
        HashSet<int> remembered = leads.Count == 0 ? [0] : new(leads);
        var root = Ui.Col();
        root.Width = 282;
        void Submit()
        {
            if (leads.Count > 0) remembered = new(leads);
            Draw();
            change(new(leads));
        }
        void Add()
        {
            var dialog = Dialog("自定义提前提醒", 320, 207);
            var input = Ui.Input("", 72);
            input.TextAlignment = TextAlignment.Center;
            input.MaxLength = 8;
            var hint = Caption("可多次添加。整天按当地同一时刻提醒。", 10, Secondary);
            int factor = 1;
            var units = Ui.Segments(["分钟", "小时", "天"], 0, i => factor = new[] { 1, 60, 1440 }[i]);
            units.Width = 130;
            var add = Ui.Btn("添加", () =>
            {
                hint.Foreground = Accent;
                if (Lead(input.Text, factor) is not int m) hint.Text = "输入正整数，最长 365 天。";
                else if (leads.Contains(m)) hint.Text = "已选此项。";
                else if (expired?.Invoke(m) == true) hint.Text = "该提醒时间已过。";
                else { leads.Add(m); dialog.Close(); Submit(); return; }
                input.Focus(); input.SelectAll();
            });
            add.IsDefault = true;
            var cancel = Ui.Btn("取消", dialog.Close);
            cancel.IsCancel = true;
            var controls = Ui.Row(Caption("提前"), Space(input, 7, 0, 7), units);
            dialog.Content = Space(Ui.Col(Caption("自定义提前提醒", 13, BodyInk, true), Space(controls, 0, 10),
                Space(hint, 0, 10, 0, 7), Dock(new Border(), right: Ui.Row(cancel, add))), 16, 16, 16, 14);
            dialog.Loaded += (_, _) => { input.Focus(); input.SelectAll(); };
            dialog.ShowDialog();
        }
        void Draw()
        {
            root.Children.Clear();
            bool on = leads.Count > 0;
            var toggle = Ui.Switch("", on, yes => { if (yes) leads.UnionWith(remembered); else leads.Clear(); Submit(); });
            System.Windows.Automation.AutomationProperties.SetName(toggle, "启用提醒");
            toggle.Margin = new Thickness(0);
            var label = Ui.Row(Icon(on ? "bell.fill" : "bell", 14, Accent), Space(Caption("提前提醒", 12, Accent, true), 7),
                Space(Caption($"已选 {leads.Count} 项", 10, Secondary), 9));
            root.Children.Add(Dock(label, right: Ui.Row(Space(ActionText("＋  自定义", Add), 0, 0, 6), toggle)));
            var grid = new UniformGrid { Columns = 4 };
            root.Children.Add(Space(grid, -2, 4, -2));
            var custom = Ui.Row();
            var state = new List<Action>();
            foreach (int m in standard.Union(leads.Order()))
            {
                bool has = leads.Contains(m);
                var name = LeadName(m).Replace("分钟", "分") + (standard.Contains(m) ? "" : " ×");
                var b = Chip(name, () => { if (!leads.Remove(m)) leads.Add(m); Submit(); }, has, 11.5, 26);
                state.Add(() =>
                {
                    bool late = expired?.Invoke(m) == true;
                    b.IsEnabled = !late || has;
                    b.ToolTip = late ? "这个提醒时间已过" : name;
                    b.Opacity = !late ? 1 : has ? .6 : .4;
                    if (b.Content is TextBlock text) text.TextDecorations = has && late ? TextDecorations.Strikethrough : null;
                });
                if (standard.Contains(m)) grid.Children.Add(Space(b, 2, 3, 2, 3));
                else
                {
                    b.Padding = new Thickness(10, 0, 10, 0);
                    custom.Children.Add(Space(b, 0, 3, 5, 2));
                }
            }
            if (custom.Children.Count > 0)
            {
                var scroll = new ScrollViewer
                {
                    Content = custom,
                    HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden,
                    VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
                    PanningMode = PanningMode.HorizontalOnly
                };
                scroll.PreviewMouseWheel += (_, args) => { scroll.ScrollToHorizontalOffset(scroll.HorizontalOffset - args.Delta); args.Handled = true; };
                scroll.Loaded += (_, _) => scroll.ScrollToRightEnd();
                root.Children.Add(scroll);
            }
            void Refresh() { foreach (var update in state) update(); }
            root.Tag = (Action)Refresh;
            Refresh();
        }
        Draw();
        return root;
    }
}
