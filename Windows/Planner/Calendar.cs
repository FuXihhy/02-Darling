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
    private static void ChangePage(int delta)
    {
        var next = mode == 0 ? activeDate.AddMonths(delta) : activeDate.AddDays(delta * (mode == 1 ? 7 : 1));
        if (next.Year is < 2 or > 9998) return;
        if (mode == 0)
            activeDate = next.AddDays(Math.Min(preferredDay, DateTime.DaysInMonth(next.Year, next.Month)) - next.Day);
        else ChooseDay(next);
    }
    private static DateTime Monday(DateTime day) => day.Date.AddDays(-(((int)day.DayOfWeek + 6) % 7));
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
    private static FrameworkElement EventRow(Entry e, DateTime when, bool agenda, Action? toggle = null)
    {
        bool done = e.IsDone(when);
        var check = Small(done ? "✓" : "○", toggle ?? (() => Toggle(e, when)), done ? "恢复本次" : "完成本次");
        check.Foreground = done ? Ui.Brush("#228153") : ColorOf(e);
        check.FontSize = 17;
        check.Background = Brushes.Transparent;
        string clock = e.AllDay ? "全天" : when.ToString("HH:mm");
        string detail = clock + (e.Task ? "  ·  待办" : "") + (e.Cycle > 0 ? "  ·  " + Cycles[e.Cycle] : "") +
            (e.Offsets.Count > 0 ? "  ·  提醒" : "");
        var text = Line(e.Title, !done, done ? Ui.Muted : Ui.Ink);
        if (done) text.TextDecorations = TextDecorations.Strikethrough;
        var open = Ui.Col(text, Line(detail, color: ColorOf(e), size: 12));
        open.Background = Brushes.Transparent;
        open.Cursor = Cursors.Hand;
        open.MouseLeftButtonUp += (_, _) => { if (agenda) GoDay(when); else Edit(e); };
        var actions = Ui.Row();
        if (e.Link is string link) actions.Children.Add(Small("↗", () => Open(link), link));
        if (e.NoteId is Guid id) actions.Children.Add(Small("记", () => GoNote(id), "查看原备忘"));
        var row = Ui.Card(Dock(open, left: check, right: actions), 5);
        row.BorderBrush = ColorOf(e);
        row.BorderThickness = new Thickness(3, 0, 0, 0);
        row.CornerRadius = new CornerRadius(4, 9, 9, 4);
        row.Background = Ui.Brush(done ? "#F7F5F3" : "#FFFAF6");
        var options = new List<MenuItem> { Option("编辑", () => Edit(e)) };
        if (e.Cycle == 0)
        {
            Drag(row, "Darling.Event", e.Id);
            options.Add(Option("移到今天", () => MoveEvent(e, DateTime.Today)));
            options.Add(Option("移到明天", () => MoveEvent(e, DateTime.Today.AddDays(1))));
            options.Add(Option("推迟一周", () => MoveEvent(e, when.AddDays(7))));
        }
        options.Add(Option("删除日程", () => DeleteEvent(e)));
        Menu(row, options.ToArray());
        return row;
    }
    private static void MoveEvent(Entry e, DateTime day)
    {
        if (e.Cycle != 0 || day.Date == e.Start.Date || day.Year is < 2 or > 9998) return;
        e.Prepare(day.Date + e.Start.TimeOfDay, 0, e.AllDay, new(e.Offsets), DateTime.UtcNow);
        ChooseDay(day);
        Save();
        DrawReminders();
        refreshCalendar?.Invoke();
        refreshTasks?.Invoke();
    }
    public static FrameworkElement Calendar()
    {
        var modes = Choice(["月视图", "周视图", "日视图"], mode, 100);
        var date = new DatePicker
        {
            FirstDayOfWeek = DayOfWeek.Monday,
            Width = 145,
            Margin = new Thickness(5),
            DisplayDateStart = new DateTime(2, 1, 1),
            DisplayDateEnd = new DateTime(9998, 12, 31),
            VerticalAlignment = VerticalAlignment.Center
        };
        var host = new ContentControl
        {
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            VerticalContentAlignment = VerticalAlignment.Stretch
        };
        var right = new ContentControl
        {
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            VerticalContentAlignment = VerticalAlignment.Stretch
        };
        var zoom = Small("展开选中周", () => { expandedWeek = !expandedWeek; refreshCalendar?.Invoke(); });
        void Add(DateTime day, bool task = false)
        {
            if (day.Year is < 2 or > 9998) return;
            Edit(new Entry { Start = DefaultTime(day, DateTime.Now), Task = task });
        }
        void PageBy(int delta) { ChangePage(delta); Refresh(); }
        void Today() { ChooseDay(DateTime.Today); Refresh(); }
        FrameworkElement Cell(DateTime day, bool detail)
        {
            bool selected = day == activeDate;
            var entries = On(day).ToList();
            var text = Line(day.Day.ToString(), selected || day == DateTime.Today,
                selected ? Brushes.White : day == DateTime.Today ? Ui.Red : day.Month == activeDate.Month ? Ui.Ink : Ui.Muted, 16);
            text.HorizontalAlignment = HorizontalAlignment.Center;
            var dots = Ui.Row();
            dots.HorizontalAlignment = HorizontalAlignment.Center;
            foreach (var e in entries.Take(3))
            {
                var mark = Ui.Text(e.IsDone(day) ? "✓" : "●", 10, selected ? Brushes.White : ColorOf(e), true);
                mark.Margin = new Thickness(1, 0, 1, 0);
                dots.Children.Add(mark);
            }
            if (entries.Count > 3) dots.Children.Add(Ui.Text("+", 11, selected ? Brushes.White : Ui.Red));
            var content = Ui.Col(text, dots);
            if (detail && entries.Count > 0)
            {
                foreach (var entry in entries.Take(2))
                {
                    var summary = Line(entry.Title, color: selected ? Brushes.White : ColorOf(entry), size: 10);
                    summary.Margin = new Thickness(2, 0, 2, 0);
                    summary.HorizontalAlignment = HorizontalAlignment.Center;
                    if (entry.IsDone(day)) summary.TextDecorations = TextDecorations.Strikethrough;
                    content.Children.Add(summary);
                }
            }
            content.VerticalAlignment = VerticalAlignment.Center;
            var cell = new Border
            {
                Child = content,
                Margin = new Thickness(2),
                CornerRadius = new CornerRadius(9),
                Cursor = Cursors.Hand,
                Background = selected ? Ui.Red : day == DateTime.Today ? Ui.Pale : Brushes.Transparent,
                ToolTip = LabelDay(day) + string.Concat(entries.Select(e => "\n" + (e.IsDone(day) ? "✓  " : "") + e.Title)),
                AllowDrop = true,
                ClipToBounds = true
            };
            cell.Drop += (_, args) =>
            {
                if (args.Data.GetData("Darling.Event") is Guid id && book.Events.FirstOrDefault(e => e.Id == id) is Entry moved)
                    MoveEvent(moved, day);
            };
            cell.MouseLeftButtonDown += (_, args) =>
            {
                if (args.ClickCount == 2) { ChooseDay(day); args.Handled = true; Add(day); }
            };
            cell.MouseLeftButtonUp += (_, _) => { ChooseDay(day); Refresh(); };
            Menu(cell, Option("添加日程", () => Add(day)), Option("添加待办", () => Add(day, true)),
                Option("查看当天时间轴", () => { ChooseDay(day); modes.SelectedIndex = 2; Refresh(); }));
            return cell;
        }
        FrameworkElement Timeline(IEnumerable<DateTime> days)
        {
            var body = Ui.Col();
            foreach (var day in days)
            {
                var events = On(day).ToList();
                var label = Small(LabelDay(day), () => { ChooseDay(day); Refresh(); }, primary: day == activeDate);
                body.Children.Add(Dock(label, right: Small("＋", () => Add(day))));
                foreach (var e in events.Where(e => mode != 2 || e.AllDay)) body.Children.Add(EventRow(e, e.At(day)!.Value, false));
                if (mode == 2)
                {
                    foreach (int hour in Enumerable.Range(0, 24))
                    {
                        var add = Small($"{hour:00}:00      ＋", () => Edit(new Entry { Start = day.AddHours(hour) }));
                        add.HorizontalContentAlignment = HorizontalAlignment.Left;
                        add.Foreground = Ui.Muted;
                        add.Background = Brushes.Transparent;
                        var slots = Ui.Col();
                        foreach (var e in events.Where(e => !e.AllDay && e.Start.Hour == hour))
                            slots.Children.Add(EventRow(e, e.At(day)!.Value, false));
                        body.Children.Add(Dock(slots, left: add));
                    }
                }
            }
            return Ui.Scroll(body);
        }
        void Refresh()
        {
            date.SelectedDate = activeDate;
            zoom.Visibility = mode == 0 ? Visibility.Visible : Visibility.Collapsed;
            zoom.Content = expandedWeek ? "收起选中周" : "展开选中周";
            if (mode == 2) host.Content = Timeline([activeDate]);
            else
            {
                bool full = mode == 0;
                DateTime first = full ? new DateTime(activeDate.Year, activeDate.Month, 1) : activeDate;
                DateTime start = Monday(first);
                int weeks = full ? ((first - start).Days + DateTime.DaysInMonth(first.Year, first.Month) + 6) / 7 : 1;
                var weekdays = new UniformGrid { Columns = 7 };
                foreach (var name in "一二三四五六日")
                {
                    var dayName = Label(name.ToString());
                    dayName.HorizontalAlignment = HorizontalAlignment.Center;
                    weekdays.Children.Add(dayName);
                }
                var grid = new Grid();
                var days = Enumerable.Range(0, weeks * 7).Select(i => start.AddDays(i)).ToList();
                for (var i = 0; i < weeks; i++)
                {
                    bool expanded = !full || expandedWeek && start.AddDays(i * 7) == Monday(activeDate);
                    grid.RowDefinitions.Add(new() { Height = new GridLength(expanded ? 1.85 : 1, GridUnitType.Star) });
                    var row = new UniformGrid { Columns = 7 };
                    Grid.SetRow(row, i);
                    foreach (var day in days.Skip(7 * i).Take(7)) row.Children.Add(Cell(day, expanded));
                    grid.Children.Add(row);
                }
                if (!full) grid.Height = 90;
                host.Content = full ? Dock(grid, top: weekdays) : Dock(Timeline(days), top: Ui.Col(weekdays, grid));
            }
            var entries = On(activeDate).ToList();
            var rows = Ui.Col();
            foreach (var e in entries) rows.Children.Add(EventRow(e, e.At(activeDate)!.Value, false));
            if (rows.Children.Count == 0)
            {
                var empty = Ui.Text("这一天还没有安排", 14, Ui.Muted);
                empty.Margin = new Thickness(5, 24, 0, 16);
                rows.Children.Add(empty);
            }
            right.Content = Dock(Ui.Scroll(rows), top: Line(LabelDay(activeDate), true, Ui.Ink, 16),
                bottom: Ui.Btn("＋ 添加日程", () => Add(activeDate), true));
        }
        date.SelectedDateChanged += (_, _) => { if (date.SelectedDate is DateTime d && d != activeDate) { ChooseDay(d); Refresh(); } };
        modes.SelectionChanged += (_, _) => { mode = modes.SelectedIndex; Refresh(); };
        var nav = Ui.Row(modes, Small("‹", () => PageBy(-1)), date, Small("›", () => PageBy(1)), Small("今天", Today, "Ctrl + T"));
        var tools = Ui.Row(zoom);
        if (Connect.DraftEnabled) tools.Children.Add(Small("从文字生成日程", () => Connect.Draft("")));
        var page = Page("日历", nav, Split(Ui.Card(host, 8), Ui.Card(right, 10), .59),
            Dock(Line("双击添加  ·  拖动改期  ·  滚动翻页", color: Ui.Muted, size: 12), right: tools));
        // A precision touchpad can send many small wheel packets, including momentum.
        // Commit one page per burst when the pointer stays over the date pane.
        int amount = 0;
        long previous = 0;
        bool paged = false;
        void Wheel(int delta)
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
            PageBy(-Math.Sign(amount));
        }
        host.PreviewMouseWheel += (_, e) =>
        {
            if (Keyboard.Modifiers == ModifierKeys.Shift || (mode == 0 && Keyboard.Modifiers == ModifierKeys.None))
            {
                Wheel(e.Delta);
                e.Handled = true;
            }
        };
        HwndSource? source = null;
        IntPtr HorizontalWheel(IntPtr hwnd, int msg, IntPtr wp, IntPtr lp, ref bool handled)
        {
            if (msg == 0x020E && host.IsMouseOver && Keyboard.Modifiers == ModifierKeys.None)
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
        Point? touch = null;
        host.PreviewTouchDown += (_, e) => { touch = e.GetTouchPoint(host).Position; };
        host.PreviewTouchUp += (_, e) =>
        {
            if (touch == null) return;
            var delta = e.GetTouchPoint(host).Position - touch.Value;
            touch = null;
            if (delta.Length < 40 || (Math.Abs(delta.X) < Math.Abs(delta.Y) && mode != 0)) return;
            PageBy(-Math.Sign(Math.Abs(delta.X) > Math.Abs(delta.Y) ? delta.X : delta.Y));
            e.Handled = true;
        };
        page.PreviewKeyDown += (_, e) =>
        {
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
