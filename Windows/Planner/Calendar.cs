using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;

namespace Darling;

internal static partial class Planner
{
    private static Action? refreshCalendar;
    private static DateTime activeDate = DateTime.Today;
    private static int preferredDay = activeDate.Day;
    private static int mode;
    private static bool expandedWeek;
    private static void ChooseDay(DateTime day)
    {
        if (day.Year is < 2 or > 9998) return;
        activeDate = day.Date;
        preferredDay = activeDate.Day;
    }
    public static void GoDay(DateTime date)
    {
        ChooseDay(date);
        Hub.Go("日历");
    }
    private static DateTime Destination(int delta)
    {
        var next = mode == 0 ? activeDate.AddMonths(delta) : activeDate.AddDays(delta * (mode == 1 ? 7 : 1));
        if (next.Year is < 2 or > 9998) return activeDate;
        return mode == 0 ? next.AddDays(Math.Min(preferredDay, DateTime.DaysInMonth(next.Year, next.Month)) - next.Day) : next;
    }
    private static void ChangePage(int delta)
    {
        var next = Destination(delta);
        if (mode == 0) activeDate = next;
        else ChooseDay(next);
    }
    private sealed class CalendarDrag(Point origin)
    {
        public bool? Vertical { get; private set; }
        public double Distance { get; private set; }
        public int Direction => -Math.Sign(Distance);
        public int Commit => Math.Abs(Distance) >= 42 ? Direction : 0;
        public bool Move(Point point)
        {
            var delta = point - origin;
            double x = Math.Abs(delta.X), y = Math.Abs(delta.Y);
            if (!Vertical.HasValue)
            {
                if (Math.Max(x, y) < 10 || Math.Max(x, y) <= 1.15 * Math.Min(x, y)) return false;
                Vertical = y > x;
            }
            Distance = Vertical.Value ? delta.Y : delta.X;
            return true;
        }
    }
    private static DateTime Monday(DateTime day) => day.Date.AddDays(-(((int)day.DayOfWeek + 6) % 7));
    private static double MonthProgress(double distance)
    {
        double raw = Math.Abs(distance) / 310;
        return raw < .8 ? raw : 1 - .2 / (1 + (raw - .8) * 5);
    }
    private static void Drag(FrameworkElement handle, string format, Guid id)
    {
        Point? start = null;
        handle.PreviewMouseLeftButtonDown += (_, e) => start = e.GetPosition(handle);
        handle.MouseMove += (_, e) =>
        {
            if (start is not Point point || e.LeftButton != MouseButtonState.Pressed ||
                (e.GetPosition(handle) - point).Length < 6) return;
            start = null;
            DragDrop.DoDragDrop(handle, new DataObject(format, id), DragDropEffects.Move);
        };
    }
    private static Brush Tint(Entry e, double opacity) => new SolidColorBrush(ColorOf(e).Color) { Opacity = opacity };
    private static FrameworkElement EventRow(Entry e, DateTime when, bool agenda, Action? toggle = null)
    {
        bool done = e.IsDone(when);
        var marker = !agenda && e.Task && !done ? new Border
        {
            BorderBrush = ColorOf(e),
            BorderThickness = new Thickness(1.4),
            CornerRadius = new CornerRadius(3),
            Width = 14,
            Height = 14
        } : Icon(done ? "done" : "circle", agenda ? 17 : 15, agenda && done ? Ui.Tone("#30B75E", "#30D158") : ColorOf(e));
        var check = Plain(marker, toggle ?? (() => Toggle(e, when)), done ? "恢复本次" : "标为完成");
        check.Width = 20;
        check.Height = 24;
        check.VerticalAlignment = agenda ? VerticalAlignment.Center : VerticalAlignment.Top;
        string clock = e.AllDay ? "全天" : (e.Task && !agenda ? "截止 " : "") + when.ToString("HH:mm");
        var text = Caption(e.Title, agenda ? 14 : 13, done ? Secondary : BodyInk, agenda && !done);
        if (done) text.TextDecorations = TextDecorations.Strikethrough;
        var time = Ui.Row(Caption(clock, agenda ? 12 : 11, Secondary));
        if (!agenda && e.Offsets.Count > 0) time.Children.Add(Space(Icon("bell", 11), 6));
        if (!agenda && e.Cycle > 0) time.Children.Add(Space(Icon("repeat", 11), 6));
        var actions = Ui.Row();
        if (e.Link is string link)
        {
            var resource = Tile(Ui.Row(Cargo.Mark(21), Icon("link", 10, Ui.Tone("#C83F50", "#FFC2C9"))),
                Ui.Tone("#FFFFFF", "#1AFFFFFF"), 7.5, new Thickness(3, 1, 5, 1));
            if (Ui.Dark)
            {
                resource.BorderThickness = new Thickness(.65);
                resource.BorderBrush = Ui.Brush("#33FFC2C9");
                resource.MouseEnter += (_, _) => { resource.Background = Ui.Brush("#33FFFFFF"); resource.BorderBrush = Ui.Brush("#8CFFC2C9"); };
                resource.MouseLeave += (_, _) => { resource.Background = Ui.Brush("#1AFFFFFF"); resource.BorderBrush = Ui.Brush("#33FFC2C9"); };
            }
            actions.Children.Add(Plain(resource, () => Open(link), "打开资料"));
        }
        var more = Symbol("more", () => { }, "更多操作", Accent, 14, 24);
        if (!agenda) actions.Children.Add(Space(more, 5));
        Border row;
        if (agenda)
        {
            if (e.NoteId is Guid id) actions.Children.Insert(0, Symbol("note", () => GoNote(id), "查看原备忘", Secondary, 14));
            actions.Children.Add(Symbol("right", () => GoDay(when), "前往对应日期", Secondary, 12, 20));
            var meta = Ui.Row();
            if (e.Task) meta.Children.Add(Space(Tile(Caption("待办", 10.5, Secondary), Tint(e, .10), 10, new Thickness(6, 2, 6, 2)), 0, 0, 10));
            if (e.Cycle > 0) meta.Children.Add(Space(Ui.Row(Icon("repeat", 11), Space(Caption(Cycles[e.Cycle], 10.5, Secondary), 4)), 0, 0, 9));
            if (e.Offsets.Count > 0) meta.Children.Add(Space(Icon("bell", 11), 0, 0, 9));
            time.Width = 58;
            text.TextWrapping = TextWrapping.Wrap;
            text.MaxHeight = 42;
            var open = Plain(Dock(text, left: time, right: meta), () => GoDay(when), "在日历中查看");
            open.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            row = Tile(Dock(open, left: Space(check, 0, 0, 10), right: actions), Tint(e, done ? .035 : .072), 10, new Thickness(10, 6, 10, 6));
            row.Margin = new Thickness(0, 0, 5, 6);
            row.MinHeight = 42;
        }
        else
        {
            var stamp = Plain(time, () => Edit(e), "编辑日程");
            stamp.HorizontalContentAlignment = HorizontalAlignment.Left;
            var title = Plain(text, () => Edit(e), "编辑日程");
            text.TextWrapping = TextWrapping.Wrap;
            text.MaxHeight = 56;
            title.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            var body = Ui.Col(Dock(stamp, right: actions), Space(title, 0, 3));
            row = Tile(Dock(body, left: Space(check, 0, 0, 8)), Tint(e, .085), 10, new Thickness(11, 8, 11, 10));
            row.Opacity = done ? .68 : 1;
            row.Margin = new Thickness(0, 0, 0, 9);
        }
        var options = new List<MenuItem> { Option("编辑", () => Edit(e)) };
        if (e.Cycle == 0)
        {
            Drag(row, "Darling.Event", e.Id);
            options.Add(Option("移到今天", () => MoveEvent(e, DateTime.Today)));
            options.Add(Option("移到明天", () => MoveEvent(e, DateTime.Today.AddDays(1))));
            options.Add(Option("推迟一周", () => MoveEvent(e, when.AddDays(7))));
        }
        if (e.NoteId is Guid note) options.Add(Option("查看原备忘", () => GoNote(note)));
        if (e.Link is string url) options.Add(Option("打开资料", () => Open(url)));
        options.Add(Option("删除日程", () => DeleteEvent(e)));
        Menu(row, options.ToArray());
        more.Click += (_, _) => { row.ContextMenu.PlacementTarget = more; row.ContextMenu.Placement = PlacementMode.Bottom; row.ContextMenu.IsOpen = true; };
        return row;
    }
    private static FrameworkElement CalendarPageIcon(int day)
    {
        var number = Caption(day.ToString(), 21, Accent, true);
        number.HorizontalAlignment = HorizontalAlignment.Center;
        var strip = new Border { Height = 12, Background = AccentFill, CornerRadius = new CornerRadius(9, 9, 0, 0) };
        var card = Tile(Dock(number, top: strip), Ui.Surface, 9);
        card.Width = 47;
        card.Height = 46;
        card.BorderBrush = Ui.Brush("#44C83F50");
        card.BorderThickness = new Thickness(1);
        var layer = new Grid { Width = 86, Height = 55 };
        layer.Children.Add(card);
        var hooks = Ui.Row();
        foreach (int side in new[] { 0, 17 })
        {
            var hook = new Border
            {
                Width = 4,
                Height = 10,
                CornerRadius = new CornerRadius(2),
                Background = Ui.Dark ? Ui.Paper : Brushes.White,
                BorderBrush = Ui.Brush("#40C83F50"),
                BorderThickness = new Thickness(1)
            };
            hooks.Children.Add(Space(hook, side));
        }
        hooks.VerticalAlignment = VerticalAlignment.Top;
        hooks.HorizontalAlignment = HorizontalAlignment.Center;
        layer.Children.Add(Space(hooks, 0, 2));
        layer.Children.Add(Space(Ui.Icon("sparkle", 15, Ui.Brush("#FF9515")), 65, 0, 0, 26));
        layer.Children.Add(Space(Ui.Icon("sparkle", 10, Accent), 0, 18, 70));
        return layer;
    }
    private static void MoveEvent(Entry e, DateTime day)
    {
        if (e.Cycle != 0 || day.Date == e.Start.Date || day.Year is < 2 or > 9998) return;
        e.Prepare(day.Date + e.Start.TimeOfDay, 0, e.AllDay, new(e.Offsets), DateTime.UtcNow);
        ChooseDay(day);
        Save();
        DrawReminders();
        RefreshLinkedNote(e);
        refreshCalendar?.Invoke();
        refreshTasks?.Invoke();
    }
    public static FrameworkElement Calendar()
    {
        var host = new Grid { ClipToBounds = true, Background = Brushes.Transparent };
        CalendarDrag? pan = null;
        MonthFlow? slide = null;
        int previewDirection = 0;
        DateTime? lastPick = null;
        var agenda = new Border();
        var month = new Border { MinWidth = 126 };
        var range = Caption("", 12, Secondary);
        var tools = Ui.Row();
        var surface = new Grid();
        var zoom = Plain(new Border(), () => { expandedWeek = !expandedWeek; refreshCalendar?.Invoke(); }, "展开或收起选中周");
        var picker = new Border { Width = 138 };
        void Add(DateTime day, bool task = false)
        {
            if (day.Year is < 2 or > 9998) return;
            Edit(new Entry { Start = DefaultTime(day, DateTime.Now), Task = task });
        }
        void PageBy(int delta, bool vertical = false, double progress = 0)
        {
            lastPick = null;
            var from = activeDate;
            ChangePage(delta);
            if (from == activeDate) return;
            Refresh();
            if (SystemParameters.ClientAreaAnimation && host.IsLoaded)
            {
                agenda.BeginAnimation(UIElement.OpacityProperty, new System.Windows.Media.Animation.DoubleAnimation(.2, 1, TimeSpan.FromSeconds(.19)));
                if (mode == 2 && Monday(from) == Monday(activeDate)) return;
                if (mode == 0 && vertical)
                {
                    var motion = new MonthFlow(from, activeDate, Cell);
                    var layer = WrapDates(motion);
                    layer.IsHitTestVisible = false;
                    host.Children[0].Opacity = 0;
                    host.Children.Add(layer);
                    var glide = new System.Windows.Media.Animation.DoubleAnimation(progress, 1, TimeSpan.FromSeconds(.12 + .16 * (1 - progress)))
                    {
                        EasingFunction = new System.Windows.Media.Animation.CubicEase { EasingMode = System.Windows.Media.Animation.EasingMode.EaseOut }
                    };
                    glide.Completed += (_, _) =>
                    {
                        if (!host.Children.Contains(layer)) return;
                        host.Children.Remove(layer);
                        host.Children[0].Opacity = 1;
                    };
                    motion.BeginAnimation(MonthFlow.ProgressProperty, glide);
                    return;
                }
                var tracking = new TranslateTransform();
                host.Children[0].RenderTransform = tracking;
                var move = new System.Windows.Media.Animation.DoubleAnimation(delta * (vertical ? host.ActualHeight : host.ActualWidth) * .24, 0,
                    TimeSpan.FromSeconds(.19))
                {
                    EasingFunction = new System.Windows.Media.Animation.CubicEase
                    { EasingMode = System.Windows.Media.Animation.EasingMode.EaseOut }
                };
                tracking.BeginAnimation(vertical ? TranslateTransform.YProperty : TranslateTransform.XProperty, move);
            }
        }
        void Today() { ChooseDay(DateTime.Today); Refresh(); }
        FrameworkElement Cell(DateTime day, bool tall, DateTime displayed)
        {
            bool selected = day == displayed, today = day == DateTime.Today;
            var entries = On(day).ToList();
            var number = Caption(day.Day.ToString(), 15, selected ? Brushes.White : today ? Accent : BodyInk, selected || today);
            number.HorizontalAlignment = HorizontalAlignment.Center;
            var circle = Tile(number, selected ? AccentFill : null, 13);
            circle.Width = circle.Height = 26;
            if (today && !selected) { circle.BorderThickness = new Thickness(1); circle.BorderBrush = Accent; }
            var dots = Ui.Row();
            dots.HorizontalAlignment = HorizontalAlignment.Center;
            dots.Height = 9;
            int complete = entries.Count(e => e.IsDone(day));
            int visible = entries.Count > 3 ? 2 : entries.Count;
            int active = Math.Min(entries.Count - complete, complete > 0 ? visible - 1 : visible);
            foreach (var e in entries.Where(e => !e.IsDone(day)).Take(active))
                dots.Children.Add(Space(new Border { Width = 4, Height = 4, CornerRadius = new CornerRadius(2), Background = ColorOf(e) }, 1, 0, 1));
            for (int i = active; i < visible; i++) dots.Children.Add(Space(Icon("check", 9, Ui.Tone("#167657", "#63D9B0")), 1, 0, 1));
            if (entries.Count > visible) dots.Children.Add(Caption($"+{entries.Count - visible}", 9, Secondary));
            var content = Ui.Col(circle, dots);
            if (tall)
            {
                var details = Ui.Col();
                details.Height = 36;
                foreach (var e in entries.Take(2))
                {
                    var summary = Caption(e.Title, 10);
                    summary.HorizontalAlignment = HorizontalAlignment.Center;
                    if (e.IsDone(day)) summary.TextDecorations = TextDecorations.Strikethrough;
                    details.Children.Add(Space(Tile(summary, Tint(e, .16), 3, new Thickness(2, 1, 2, 1)), 0, 2));
                }
                content.Children.Add(details);
            }
            content.VerticalAlignment = VerticalAlignment.Center;
            if (mode == 0 && day.Month != displayed.Month) content.Opacity = .43;
            var cell = Tile(content, selected ? Ui.Brush("#1CC83F50") : null, 10);
            cell.Tag = day;
            cell.Margin = new Thickness(1.5);
            cell.Cursor = Cursors.Hand;
            cell.ToolTip = LabelDay(day) + string.Concat(entries.Select(e => "\n" + (e.IsDone(day) ? "✓  " : "") + e.Title));
            cell.AllowDrop = true;
            cell.ClipToBounds = true;
            cell.MouseEnter += (_, _) => { if (!selected) cell.Background = Ui.Tone("#10000000", "#10FFFFFF"); };
            cell.MouseLeave += (_, _) => { if (!selected) cell.Background = Brushes.Transparent; };
            cell.DragEnter += (_, args) => { if (args.Data.GetDataPresent("Darling.Event")) { cell.BorderBrush = Accent; cell.BorderThickness = new Thickness(1); } };
            cell.DragLeave += (_, _) => cell.BorderThickness = new Thickness(0);
            cell.Drop += (_, args) =>
            {
                cell.BorderThickness = new Thickness(0);
                if (args.Data.GetData("Darling.Event") is Guid id && book.Events.FirstOrDefault(e => e.Id == id) is Entry moved)
                    MoveEvent(moved, day);
            };
            cell.MouseLeftButtonDown += (_, args) =>
            {
                if (args.ClickCount != 2) return;
                // Picking an adjacent month can put a different date under the second click.
                var target = lastPick == activeDate ? activeDate : day;
                lastPick = null;
                args.Handled = true;
                ChooseDay(target);
                Add(target);
            };
            cell.MouseLeftButtonUp += (_, _) => { lastPick = day; ChooseDay(day); Refresh(); };
            Menu(cell, Option("添加日程", () => Add(day)), Option("添加待办", () => Add(day, true)),
                Option("查看当天时间轴", () => { ChooseDay(day); mode = 2; UpdatePicker(); Refresh(); }));
            return cell;
        }
        FrameworkElement Timeline(List<Entry> entries)
        {
            var day = activeDate;
            var body = Ui.Col();
            foreach (var e in entries.Where(e => e.AllDay)) body.Children.Add(EventRow(e, e.At(day)!.Value, false));
            foreach (int hour in Enumerable.Range(0, 24))
            {
                var time = Caption($"{hour:00}:00", 12, Secondary);
                time.VerticalAlignment = VerticalAlignment.Top;
                var slots = Ui.Col();
                foreach (var e in entries.Where(e => !e.AllDay && e.Start.Hour == hour))
                    slots.Children.Add(EventRow(e, e.At(day)!.Value, false));
                var add = Plain(Dock(Rule(), right: Space(Ui.Icon("plus.circle", 14, Secondary), 8, 0, 3)),
                    () => Edit(new Entry { Start = day.AddHours(hour) }), $"在 {hour:00}:00 添加日程");
                add.Height = 28;
                add.HorizontalContentAlignment = HorizontalAlignment.Stretch;
                slots.Children.Add(add);
                body.Children.Add(Space(Dock(slots, left: Space(time, 0, 6, 12)), 0, 0, 0, 7));
            }
            var scroll = Ui.Scroll(body);
            int first = entries.Select(e => e.AllDay ? 0 : e.Start.Hour).DefaultIfEmpty(day == DateTime.Today ? DateTime.Now.Hour : 8).Min();
            scroll.Loaded += (_, _) => scroll.ScrollToVerticalOffset(Math.Max(0, first - 1) * 35);
            return scroll;
        }
        FrameworkElement Appointments()
        {
            var entries = On(activeDate).ToList();
            var header = Ui.Col(Dock(Caption(LabelDay(activeDate), 13, BodyInk, true), right: Caption($"{entries.Count} 项", 12, Secondary)),
                Space(Rule(), 0, 11, 0, 11));
            bool empty = entries.Count == 0 && mode != 2;
            var label = Ui.Row(Icon("plus", 14, Brushes.White), Space(Caption("添加日程", 13, Brushes.White, true), 6));
            label.HorizontalAlignment = HorizontalAlignment.Center;
            var gradient = new LinearGradientBrush(Ui.Brush("#DB4C5E").Color, AccentFill.Color, 90);
            var capsule = Tile(label, gradient, 17);
            capsule.Width = empty ? 132 : 176;
            capsule.Height = 34;
            capsule.Effect = new System.Windows.Media.Effects.DropShadowEffect { Color = AccentFill.Color, BlurRadius = 8, Opacity = .18, ShadowDepth = 2, Direction = 270 };
            var add = Space(Plain(capsule, () => Add(activeDate), "添加日程  ·  Ctrl + N"), 0, 11);
            add.HorizontalAlignment = HorizontalAlignment.Center;
            if (empty)
            {
                var copy = Caption("这一天还没有安排", 12, Secondary);
                copy.HorizontalAlignment = HorizontalAlignment.Center;
                var placeholder = Ui.Col(CalendarPageIcon(activeDate.Day), Space(copy, 0, 12), add);
                placeholder.VerticalAlignment = VerticalAlignment.Center;
                return Dock(placeholder, top: header);
            }
            var body = mode == 2 ? Timeline(entries) : Ui.Scroll(Ui.Col(entries.Select(e => EventRow(e, e.At(activeDate)!.Value, false)).ToArray()));
            return Dock(body, top: header, bottom: add);
        }
        FrameworkElement DateGrid(DateTime displayed)
        {
            if (mode == 0) return WrapDates(new MonthFlow(displayed, displayed, Cell));
            var row = new UniformGrid { Columns = 7 };
            for (int j = 0; j < 7; j++) row.Children.Add(Cell(Monday(displayed).AddDays(j), mode == 1, displayed));
            return WrapDates(row);
        }
        FrameworkElement WrapDates(FrameworkElement grid)
        {
            var weekHeader = Weekdays();
            foreach (TextBlock label in weekHeader.Children)
                if (label.Text is "六" or "日") label.Foreground = Accent;
            var layout = Dock(grid, top: weekHeader);
            return mode == 0 ? Dock(Tile(layout, Ui.Tone("#F8F8F7", "#29262E"), 15, new Thickness(9)),
                bottom: Space(Caption("滑动翻月 · 双击添加 · 拖动改期 · ✓ 已完成", 10.5, Secondary), 0, 9)) : layout;
        }
        void Refresh()
        {
            CancelDrag();
            bool full = mode == 0;
            month.Child = MonthLabel(activeDate, date => { ChooseDay(date); Refresh(); }, 17);
            zoom.Visibility = full ? Visibility.Visible : Visibility.Collapsed;
            zoom.Content = Ui.Row(Icon("expand", 15), Space(Caption(expandedWeek ? "收起选中周" : "展开选中周", 12, Secondary), 6));
            range.Text = mode == 1 ? $"{Monday(activeDate):MM/dd} – {Monday(activeDate).AddDays(6):MM/dd}" : "";
            host.Children.Clear();
            host.Children.Add(DateGrid(activeDate));
            agenda.Child = Appointments();
            surface.Children.Clear();
            surface.ColumnDefinitions.Clear();
            surface.RowDefinitions.Clear();
            Grid.SetRow(agenda, full ? 0 : 1);
            Grid.SetColumn(agenda, full ? 1 : 0);
            if (full)
            {
                surface.ColumnDefinitions.Add(new() { Width = new GridLength(.605, GridUnitType.Star) });
                surface.ColumnDefinitions.Add(new() { Width = new GridLength(.395, GridUnitType.Star), MinWidth = 236, MaxWidth = 336 });
                agenda.Margin = new Thickness(18, 0, 0, 0);
            }
            else
            {
                surface.RowDefinitions.Add(new() { Height = new GridLength(mode == 1 ? 106 : 68) });
                surface.RowDefinitions.Add(new() { Height = new GridLength(1, GridUnitType.Star) });
                agenda.Margin = new Thickness(0, 14, 0, 0);
            }
            surface.Children.Add(host);
            surface.Children.Add(agenda);
        }
        void UpdatePicker() => picker.Child = Ui.Segments(["月", "周", "日"], mode, i => { mode = i; Refresh(); });
        UpdatePicker();
        tools.Children.Add(zoom);
        tools.Children.Add(range);
        if (Connect.DraftEnabled) tools.Children.Add(Space(Plain(Ui.Icon("sparkles", 15, Accent), () => Connect.Draft(""), "从文字生成日程"), 12));
        var navigation = Dock(new Border(), left: Ui.Row(month, Space(Stepper("left", () => PageBy(-1)), 8),
            Space(Stepper("right", () => PageBy(1)), 8), Space(Chip("  今天  ", Today), 8)), right: tools);
        var page = Page("日历", picker, Dock(surface, top: Space(navigation, 0, 0, 0, 14)));
        // A precision touchpad can send many small wheel packets, including momentum.
        // Commit one page per burst when the pointer stays over the date pane.
        int amount = 0;
        long previous = 0;
        bool paged = false;
        void Wheel(int delta, bool vertical = false)
        {
            long now = Environment.TickCount64;
            if (now - previous > 165 || Math.Sign(amount) != Math.Sign(delta))
            {
                amount = 0;
                paged = false;
            }
            previous = now;
            amount += delta;
            if (paged || Math.Abs(amount) < 60) return;
            paged = true;
            PageBy(-Math.Sign(amount), vertical);
        }
        host.PreviewMouseWheel += (_, e) =>
        {
            if (Keyboard.Modifiers is ModifierKeys.Shift or ModifierKeys.None)
            {
                Wheel(e.Delta, Keyboard.Modifiers == ModifierKeys.None);
                e.Handled = true;
            }
        };
        HwndSource? source = null;
        IntPtr HorizontalWheel(IntPtr hwnd, int msg, IntPtr wp, IntPtr lp, ref bool handled)
        {
            if (msg == 0x020E && surface.IsMouseOver && Keyboard.Modifiers == ModifierKeys.None)
            {
                Wheel(-(short)(wp.ToInt64() >> 16));
                handled = true;
            }
            return IntPtr.Zero;
        }
        page.Loaded += (_, _) =>
        {
            source = PresentationSource.FromVisual(page) as HwndSource;
            source?.AddHook(HorizontalWheel);
        };
        page.Unloaded += (_, _) => source?.RemoveHook(HorizontalWheel);
        // WPF promotes the primary touch to mouse. Keep both paths on the same
        // gesture, and leave the agenda untouched until release.
        void CancelDrag()
        {
            if (pan == null) return;
            pan = null;
            slide = null;
            previewDirection = 0;
            if (host.Children.Count > 1) host.Children.RemoveAt(1);
            host.Children[0].Opacity = 1;
            host.Children[0].RenderTransform = Transform.Identity;
            if (host.IsMouseCaptured) host.ReleaseMouseCapture();
        }
        host.PreviewMouseLeftButtonDown += (_, e) =>
        {
            if (e.ClickCount != 1 || Keyboard.Modifiers != ModifierKeys.None || !Mouse.Capture(host, CaptureMode.SubTree)) return;
            if (host.Children.Count > 1) host.Children.RemoveAt(1);
            host.Children[0].Opacity = 1;
            pan = new CalendarDrag(e.GetPosition(host));
        };
        host.PreviewMouseMove += (_, e) =>
        {
            if (pan == null) return;
            if (e.LeftButton != MouseButtonState.Pressed) { CancelDrag(); return; }
            if (!pan.Move(e.GetPosition(host))) return;
            lastPick = null;
            e.Handled = true;
            if (!SystemParameters.ClientAreaAnimation) return;
            bool vertical = pan.Vertical == true;
            if (mode == 0 && vertical)
            {
                if (previewDirection != pan.Direction)
                {
                    previewDirection = pan.Direction;
                    if (host.Children.Count > 1) host.Children.RemoveAt(1);
                    var target = Destination(previewDirection);
                    slide = target == activeDate || previewDirection == 0 ? null : new MonthFlow(activeDate, target, Cell);
                    host.Children[0].Opacity = slide == null ? 1 : 0;
                    if (slide != null)
                    {
                        var layer = WrapDates(slide);
                        layer.IsHitTestVisible = false;
                        host.Children.Add(layer);
                    }
                }
                if (slide != null) slide.Progress = MonthProgress(pan.Distance);
                return;
            }
            if (mode == 2 && Monday(activeDate) == Monday(Destination(pan.Direction)))
            {
                if (host.Children.Count > 1) host.Children.RemoveAt(1);
                previewDirection = 0;
                host.Children[0].RenderTransform = Transform.Identity;
                return;
            }
            double span = vertical ? host.ActualHeight : host.ActualWidth;
            double shift = Math.Clamp(pan.Distance, -span, span);
            TranslateTransform Translation(double d) => new(vertical ? 0 : d, vertical ? d : 0);
            if (previewDirection != pan.Direction)
            {
                if (host.Children.Count > 1) host.Children.RemoveAt(1);
                previewDirection = pan.Direction;
                if (previewDirection != 0)
                {
                    var next = DateGrid(Destination(previewDirection));
                    next.IsHitTestVisible = false;
                    host.Children.Add(next);
                }
            }
            host.Children[0].RenderTransform = Translation(shift);
            if (host.Children.Count > 1) host.Children[1].RenderTransform = Translation(shift + previewDirection * span);
        };
        host.PreviewMouseLeftButtonUp += (_, e) =>
        {
            if (pan == null) return;
            bool dragged = pan.Move(e.GetPosition(host)), vertical = pan.Vertical == true;
            int commit = pan.Commit;
            double progress = slide?.Progress ?? 0;
            CancelDrag();
            e.Handled = dragged;
            if (commit != 0) PageBy(commit, vertical, progress);
        };
        host.LostMouseCapture += (_, _) => CancelDrag();
        page.PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape && pan != null) { CancelDrag(); e.Handled = true; return; }
            if (Keyboard.Modifiers != ModifierKeys.Control) return;
            switch (e.Key)
            {
                case Key.T: Today(); break;
                case Key.N: Add(activeDate); break;
                case Key.Left: PageBy(-1); break;
                case Key.Right: PageBy(1); break;
                default: return;
            }
            e.Handled = true;
        };
        refreshCalendar = Refresh;
        page.Unloaded += (_, _) => { if (refreshCalendar == Refresh) refreshCalendar = null; };
        Refresh();
        return page;
    }
}
