using System.Diagnostics;
using System.Globalization;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using Microsoft.Win32;

namespace Darling;

internal static partial class Planner
{
    private static readonly string[] CategoryColors = Ui.Dark
        ? ["#C83F50", "#FF9F0A", "#40C8E0", "#5E5CE6"]
        : ["#C83F50", "#FF9500", "#30B0C7", "#5856D6"];
    private static SolidColorBrush ColorOf(Entry e) => Ui.Brush(CategoryColors[e.Category]);
    private static TextBlock Label(string text) => new()
    {
        Text = text,
        FontSize = 13,
        Foreground = Ui.Muted,
        VerticalAlignment = VerticalAlignment.Center,
        Margin = new Thickness(5, 6, 6, 6)
    };
    private static TextBlock Line(string text, bool emph = false, Brush? color = null, int size = 14) => new()
    {
        Text = text,
        ToolTip = text,
        TextTrimming = TextTrimming.CharacterEllipsis,
        FontSize = size,
        FontWeight = emph ? FontWeights.SemiBold : FontWeights.Normal,
        Foreground = color ?? Ui.Ink,
        VerticalAlignment = VerticalAlignment.Center,
        Margin = new Thickness(4, 3, 4, 3)
    };
    private static Button Small(string text, Action action, string? tip = null, bool primary = false)
    {
        var btn = Ui.Btn(text, action, primary);
        btn.ToolTip = tip;
        btn.FontSize = 12.5;
        btn.Padding = new Thickness(8, 4, 8, 4);
        btn.VerticalAlignment = VerticalAlignment.Center;
        return btn;
    }
    private static ComboBox Choice(IEnumerable<string> items, int selected = 0, double width = double.NaN)
    {
        return new ComboBox
        {
            ItemsSource = items.ToList(),
            SelectedIndex = selected,
            Width = width,
            Margin = new Thickness(3),
            VerticalAlignment = VerticalAlignment.Center,
            Padding = new Thickness(7, 5, 7, 5)
        };
    }
    private static DockPanel Dock(UIElement fill, UIElement? left = null, UIElement? right = null,
        UIElement? top = null, UIElement? bottom = null)
    {
        var group = new DockPanel();
        void Add(UIElement? element, System.Windows.Controls.Dock direction)
        {
            if (element == null) return;
            DockPanel.SetDock(element, direction);
            group.Children.Add(element);
        }
        Add(top, System.Windows.Controls.Dock.Top);
        Add(bottom, System.Windows.Controls.Dock.Bottom);
        Add(left, System.Windows.Controls.Dock.Left);
        Add(right, System.Windows.Controls.Dock.Right);
        group.Children.Add(fill);
        return group;
    }
    private static FrameworkElement Page(string title, UIElement actions, UIElement body, UIElement? footer = null, UIElement? badge = null)
    {
        var header = Dock(Ui.Row(Caption(title, 21, BodyInk, true), new Border { Child = badge, Margin = new Thickness(12, 0, 0, 0) }), right: actions);
        header.Margin = new Thickness(0, 0, 0, 14);
        var panel = Dock(blocked ? Ui.Text(error!, 15, Ui.Red) : body, top: header, bottom: footer);
        header.IsEnabled = !blocked;
        panel.Margin = new Thickness(24);
        panel.Focusable = true;
        panel.Loaded += (_, _) => { if (!panel.IsKeyboardFocusWithin) panel.Focus(); };
        return panel;
    }
    private static Grid Split(UIElement first, UIElement second, double share = 0.55)
    {
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new() { Width = new GridLength(share, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new() { Width = new GridLength(1 - share, GridUnitType.Star) });
        grid.Children.Add(first);
        Grid.SetColumn(second, 1);
        grid.Children.Add(second);
        return grid;
    }
    private static Window Dialog(string title, double width, double height)
    {
        Window? owner = Application.Current?.Windows.Cast<Window>().FirstOrDefault(w => w.IsActive);
        return new Window
        {
            Owner = owner,
            Width = Math.Min(width, SystemParameters.WorkArea.Width),
            Height = Math.Min(height, SystemParameters.WorkArea.Height),
            WindowStartupLocation = owner == null ? WindowStartupLocation.CenterScreen : WindowStartupLocation.CenterOwner,
            Background = Ui.Paper,
            Title = title + "    ·    02",
            ShowInTaskbar = false,
            FontFamily = new("Microsoft YaHei UI")
        };
    }
    private static MenuItem Option(string title, Action click)
    {
        var item = new MenuItem { Header = title };
        item.Click += (_, _) => click();
        return item;
    }
    private static void Menu(UIElement source, params MenuItem[] options)
    {
        if (source is not FrameworkElement element) return;
        element.ContextMenu = new ContextMenu();
        foreach (var item in options) element.ContextMenu.Items.Add(item);
    }
    private static bool IsJob(string? link) => link is "darling-job://antigravity"
        || link?.StartsWith("codex://threads/", StringComparison.OrdinalIgnoreCase) == true;
    private static string? Link(string value)
    {
        string text = value.Trim();
        if (IsJob(text)) return text == Job.AgyLink || Job.Valid(text["codex://threads/".Length..]) ? text : null;
        if (!Uri.TryCreate(text, UriKind.Absolute, out var uri)) return null;
        if (uri.IsFile && !uri.IsUnc && Path.IsPathFullyQualified(uri.LocalPath)) return uri.LocalPath;
        if (uri.Scheme is "https" or "http" && !string.IsNullOrEmpty(uri.Host)) return uri.AbsoluteUri;
        return null;
    }
    private static void Open(string link)
    {
        try
        {
            if (Link(link) is not string target) throw new ArgumentException();
            if (IsJob(target)) { Connect.OpenJob(target); return; }
            if (Path.IsPathFullyQualified(target) && !target.StartsWith("http", StringComparison.OrdinalIgnoreCase))
            {
                if (!File.Exists(target) && !Directory.Exists(target)) throw new FileNotFoundException();
                // Shell associations can execute scripts or shortcuts. Reveal unfamiliar types.
                if (!Directory.Exists(target) && Path.GetExtension(target).ToLowerInvariant() is not
                    (".txt" or ".pdf" or ".png" or ".jpg" or ".jpeg" or ".gif" or ".webp" or ".md"
                    or ".docx" or ".xlsx" or ".pptx" or ".mp4" or ".mp3" or ".wav"))
                {
                    Process.Start(new ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"))
                    { Arguments = "/select,\"" + target + "\"" });
                    return;
                }
            }
            Process.Start(new ProcessStartInfo(target) { UseShellExecute = true });
        }
        catch { Ui.Info("未能打开资料，请检查文件路径或链接。"); }
    }
    private static string? ChooseFolder()
    {
        var picker = new OpenFolderDialog { Title = "选择关联文件夹" };
        return picker.ShowDialog() == true ? picker.FolderName : null;
    }
    private static string? ChooseFile()
    {
        var picker = new OpenFileDialog { CheckFileExists = true, Title = "选择关联资料" };
        return picker.ShowDialog() == true ? picker.FileName : null;
    }
    private static string LabelDay(DateTime day)
    {
        string prefix = (day.Date - DateTime.Today).Days switch
        {
            0 => "今天  ",
            1 => "明天  ",
            2 => "后天  ",
            -1 => "昨天  ",
            -2 => "前天  ",
            _ => ""
        };
        return prefix + day.ToString(day.Year == DateTime.Today.Year ? "M月d日 ddd" : "yyyy年M月d日 ddd",
            CultureInfo.GetCultureInfo("zh-CN"));
    }
    private static string LeadName(int m) => m switch
    {
        0 => "准时",
        1440 => "前一天",
        _ when m % 1440 == 0 => $"{m / 1440} 天",
        _ when m % 60 == 0 => $"{m / 60} 小时",
        _ => $"{m} 分钟"
    };
    private static DateTime lastDay;
    private static bool hidden, locked, sleeping;
    public static void Locked(bool value) { locked = value; SuspendChanged(); }
    public static void Sleeping(bool value) { sleeping = value; SuspendChanged(); }
    private static void SuspendChanged()
    {
        if (locked || sleeping)
        {
            reminder?.Hide();
            if (dirty) Save();
        }
        else { lastPoll = null; Tick(); }
    }
    private static Window? reminder;
    public static List<(DateTime When, string Title, bool Done)> Upcoming(DateTime day)
    {
        var now = DateTime.UtcNow;
        return On(day).Where(e => !e.AllDay && e.Offsets.Count > 0 && !e.Pending.Any(n => n.When.Date == day.Date)
            && !e.Offsets.Any(m => e.Delivered.Contains(Token(day, m)) ||
                Math.Abs((Trigger(e.At(day)!.Value, m) - now).TotalMinutes) <= 10))
            .Select(e => (e.At(day)!.Value, IsJob(e.Link) ? "项目提醒" : Shorten(e.Title, 50), e.IsDone(day))).ToList();
    }
    public static void SetHidden(bool value)
    {
        hidden = value;
        foreach (var pin in pins.Values.ToList())
        {
            if (value) pin.Hide(); else pin.Show();
        }
        if (value) reminder?.Hide();
        else { lastPoll = null; Tick(); }
    }
    public static void Tick()
    {
        if (blocked || hidden || quitting || locked || sleeping) return;
        var utc = DateTime.UtcNow;
        bool resumed = lastPoll == null || utc - lastPoll > TimeSpan.FromSeconds(45);
        foreach (var pin in pins.Values)
        {
            Hub.FollowDesktop(pin);
            if (!pin.IsLoaded || pin.WindowState != WindowState.Normal) continue;
            var area = Hub.WorkArea(new Rect(pin.Left, pin.Top, pin.ActualWidth, pin.ActualHeight));
            if (area.Bottom - pin.Top < 42 || pin.Top < area.Top || area.Right - pin.Left < 60 || pin.Left + pin.Width < area.Left + 60)
            {
                pin.Left = Math.Clamp(pin.Left, area.Left, Math.Max(area.Left, area.Right - pin.Width));
                pin.Top = Math.Clamp(pin.Top, area.Top, Math.Max(area.Top, area.Bottom - pin.Height));
            }
        }
        if (reminder?.IsVisible == true) Hub.FollowDesktop(reminder);
        bool refresh = resumed || lastDay != DateTime.Today || dirty;
        if (lastDay != DateTime.Today)
        {
            lastDay = DateTime.Today;
            refreshTasks?.Invoke();
            refreshCalendar?.Invoke();
        }
        foreach (var e in book.Events) if (e.Collect(utc, lastPoll, resumed)) dirty = refresh = true;
        lastPoll = utc;
        if (dirty && !Save()) return;
        if (refresh) DrawReminders();
    }

    private static readonly HashSet<Notice> restoredNotices = [];
    private static List<(Entry, Notice)> cardsSnapshot = [];
    private static void DrawReminders()
    {
        if (quitting || hidden || blocked || Hub.Testing || locked || sleeping) return;
        var cards = book.Events.SelectMany(e => e.Pending.Where(n => n.SnoozeUtc == null)
            .Select(n => (e, n))).OrderByDescending(x => x.n.FireUtc).ToList();
        if (cards.Count == 0) { reminder?.Hide(); return; }
        var area = reminder == null ? SystemParameters.WorkArea :
            Hub.WorkArea(new Rect(reminder.Left, reminder.Top, reminder.Width, reminder.Height));
        double right = reminder == null ? area.Right - 18 : reminder.Left + reminder.Width;
        double top = reminder == null ? area.Top + 18 : reminder.Top;
        if (reminder == null)
        {
            reminder = new Window
            {
                Title = "02  ·  日程提醒",
                ShowActivated = false,
                ShowInTaskbar = false,
                WindowStyle = WindowStyle.None,
                ResizeMode = ResizeMode.NoResize,
                AllowsTransparency = true,
                Background = Brushes.Transparent,
                FontFamily = new FontFamily("Microsoft YaHei UI")
            };
            reminder.MouseLeftButtonDown += (_, args) =>
            {
                if (args.ButtonState == MouseButtonState.Pressed && !args.Handled) reminder.DragMove();
            };
            reminder.Closing += (_, args) =>
            {
                if (quitting) return;
                args.Cancel = true;
                foreach (var (entry, n) in cardsSnapshot) entry.Pending.Remove(n);
                reminder.Hide();
                Save();
            };
        }
        cardsSnapshot = cards;
        bool single = cards.Count == 1;
        reminder.Width = Math.Min(single ? 388 : 416, area.Width - 24);
        var title = Caption(cards[0].e.Title, 18, BodyInk, true);
        title.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
        reminder.Height = Math.Min(single ? title.DesiredSize.Width > reminder.Width - 32 ? 182 : 164 :
            76 + 136 * Math.Min(cards.Count, 3), area.Height - 24);
        reminder.Left = Math.Clamp(right - reminder.Width, area.Left, area.Right - reminder.Width);
        reminder.Top = Math.Clamp(top, area.Top, area.Bottom - reminder.Height);
        reminder.Content = ReminderCard(cards);
        if (!reminder.IsVisible) reminder.Show();
    }
    private static Border ReminderCard(List<(Entry e, Notice n)> cards)
    {
        int missed = cards.Count(c => c.n.Missed);
        bool single = cards.Count == 1;
        var red = Ui.Tone("#B22640", "#FF94A3");
        var grey = Ui.Tone("#484848", "#EFEFF0");
        string heading = missed == cards.Count ? "错过的提醒" : !single ? "提醒汇总" :
            restoredNotices.Contains(cards[0].n) ? "待确认的提醒" : "日历提醒";
        var label = Ui.Row(Icon("bell.fill", 15, red), Space(Caption(heading, 14, red, true), 8));
        var links = Ui.Row();
        var list = Ui.Col();
        void Submit() { Save(); DrawReminders(); }
        if (!single)
        {
            label.Children.Add(Space(Tile(Caption($"{cards.Count} 项", 12, grey, true), Ui.Brush("#1AC83F50"), 11, new Thickness(7, 2, 7, 2)), 7));
            links.Children.Add(ActionText("全部知道了", () => { foreach (var (e, n) in cards) e.Pending.Remove(n); Submit(); }));
        }
        var header = Dock(label, right: links);
        header.Height = 24;
        FrameworkElement body = new Border();
        foreach (var (e, n) in cards.Take(80))
        {
            void Read() { e.Pending.Remove(n); Submit(); }
            void Snooze(int minutes)
            {
                if (e.Pending.Remove(n)) e.Pending.Add(n with { SnoozeUtc = DateTime.UtcNow.AddMinutes(minutes) });
                Submit();
            }
            var jump = single ? links : Ui.Row();
            if (e.NoteId is Guid note) jump.Children.Add(Space(ActionText("备忘", () => { Read(); GoNote(note); }), 0, 0, 5));
            if (e.Link is string link) jump.Children.Add(Space(ActionText("资料", () => { Read(); Open(link); }), 0, 0, 5));
            jump.Children.Add(ActionText("日历", () => { Read(); GoDay(n.When); }));
            string day = (n.When.Date - DateTime.Today).Days switch { -2 => "前天", -1 => "昨天", 0 => "今天", 1 => "明天", 2 => "后天", _ => "" };
            var relative = Ui.Row();
            if (day.Length > 0) relative.Children.Add(Space(Tile(Caption(day, 14, red, true), Ui.Tone("#1AB22640", "#1AFF94A3"), 6, new Thickness(7, 1, 7, 1)), 0, 0, 8));
            relative.Children.Add(Space(Caption(e.AllDay ? "全天" : n.When.ToString("HH:mm"), 16, grey, true), 0, 0, 8));
            var date = Caption(n.When.ToString(n.When.Year == DateTime.Today.Year ? "M月d日 ddd" : "yyyy年M月d日 ddd", CultureInfo.GetCultureInfo("zh-CN")), 12, Secondary);
            var when = Dock(date, left: relative, right: single ? null : jump);
            string hint = n.Missed ? $"原提醒  {n.FireUtc.ToLocalTime():M月d日 HH:mm}" :
                restoredNotices.Contains(n) ? "上次未确认" : n.Lead switch
                {
                    null => "稍后提醒",
                    0 => "准时提醒",
                    1440 => "提前一天",
                    _ => "提前 " + LeadName(n.Lead.Value)
                };
            var buttons = Ui.Row();
            foreach (int minutes in new[] { 5, 10 })
            {
                var delay = Plain(Caption($"{minutes} 分钟后", 12.5, grey), () => Snooze(minutes), $"{minutes} 分钟后", 12);
                delay.Background = Ui.Tone("#14000000", "#18FFFFFF");
                delay.Height = 24;
                buttons.Children.Add(Space(delay, 0, 0, 8));
            }
            var done = Plain(Caption("知道了", 13, Brushes.White, true), Read, "知道了", 12);
            done.Background = AccentFill;
            done.Height = 24;
            var actions = Dock(new Border(), left: buttons, right: done);
            var title = Caption(e.Title, single ? 18 : 15, grey, true);
            title.ToolTip = e.Title;
            title.TextWrapping = TextWrapping.Wrap;
            title.MaxHeight = single ? 47 : 40;
            var row = Dock(Ui.Col(when, Space(title, 0, 3, 0, 3), Caption(hint, 10.5, Secondary)), bottom: actions);
            if (single) body = Space(row, 15, 0, 15, 13);
            else
            {
                var item = Tile(row, Ui.Tone("#CEFFFFFF", "#CE302D34"), 12, new Thickness(12, 9, 12, 9));
                item.Height = 130;
                list.Children.Add(Space(item, 0, 0, 0, 6));
            }
        }
        if (!single)
        {
            if (cards.Count > 80) list.Children.Add(Label($"还有 {cards.Count - 80} 项，处理后依次显示"));
            var footer = Caption("按提醒时间从近到远排列，确认不会将日程标为完成。", 10.5, Secondary);
            footer.Height = 32;
            body = Dock(Space(Ui.Scroll(list), 9, 0, 9), bottom: Space(footer, 15));
        }
        var panel = Tile(Dock(body, top: Space(header, 15, 11, 12, 8)), Ui.Tone("#F9EEEEEE", "#F9242227"), 18);
        panel.BorderBrush = Ui.Brush("#30C83F50");
        panel.BorderThickness = new Thickness(1);
        return panel;
    }
}
