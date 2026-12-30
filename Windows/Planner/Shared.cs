using System.Diagnostics;
using System.Globalization;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using Microsoft.Win32;

namespace Darling;

internal static partial class Planner
{
    private static readonly string[] CategoryColors = ["#C83F50", "#B26921", "#128273", "#6354B7"];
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
    private static FrameworkElement Page(string title, UIElement actions, UIElement body, UIElement? footer = null)
    {
        var header = Dock(Line(title, true, Ui.Ink, 24), right: actions);
        header.Margin = new Thickness(0, 0, 0, 12);
        var panel = Dock(blocked ? Ui.Text(error!, 15, Ui.Red) : body, top: header, bottom: footer);
        header.IsEnabled = !blocked;
        panel.Margin = new Thickness(20, 16, 20, 16);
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
        if (IsJob(text)) return text;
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

    private static void DrawReminders()
    {
        if (quitting || hidden || blocked || Hub.Testing || locked || sleeping) return;
        var cards = book.Events.SelectMany(e => e.Pending.Where(n => n.SnoozeUtc == null)
            .Select(n => (e, n))).OrderByDescending(x => x.n.FireUtc).ToList();
        if (cards.Count == 0) { reminder?.Hide(); return; }
        var area = SystemParameters.WorkArea;
        if (reminder == null)
        {
            reminder = new Window
            {
                Title = "02  ·  日程提醒",
                ShowActivated = false,
                Topmost = true,
                ResizeMode = ResizeMode.NoResize,
                Width = Math.Min(418, area.Width),
                Background = Ui.Paper,
                FontFamily = new FontFamily("Microsoft YaHei UI")
            };
            reminder.Closing += (_, args) =>
            {
                if (quitting) return;
                args.Cancel = true;
                foreach (var (e, n) in cardsSnapshot) e.Pending.Remove(n);
                reminder.Hide();
                Save();
            };
        }
        cardsSnapshot = cards;
        int missed = cards.Count(c => c.n.Missed);
        var list = Ui.Col();
        void Submit() { Save(); DrawReminders(); }
        foreach (var (e, n) in cards.Take(80))
        {
            void Read() { e.Pending.Remove(n); Submit(); }
            void Snooze(int minutes)
            {
                if (e.Pending.Remove(n)) e.Pending.Add(n with { SnoozeUtc = DateTime.UtcNow.AddMinutes(minutes) });
                Submit();
            }
            string clock = e.AllDay ? "全天" : n.When.ToString("HH:mm");
            string hint = n.Lead == null ? "稍后提醒" : n.Lead == 0 ? "准时提醒" : "提前 " + LeadName(n.Lead.Value);
            var actions = Ui.Wrap(Small("5 分钟后", () => Snooze(5)), Small("10 分钟后", () => Snooze(10)),
                Small("日历", () => { Read(); GoDay(n.When); }), Small("知道了", Read, primary: true));
            if (e.NoteId is Guid id) actions.Children.Add(Small("备忘", () => { Read(); GoNote(id); }));
            if (e.Link is string link) actions.Children.Add(Small("资料", () => { Read(); Open(link); }));
            list.Children.Add(Ui.Card(Ui.Col(Line($"{LabelDay(n.When)}  {clock}", true, ColorOf(e)),
                Line(e.Title, true, Ui.Ink, 16), Line((n.Missed ? "错过的提醒  ·  " : "") + hint, color: Ui.Muted, size: 12), actions), 8));
        }
        if (cards.Count > 80) list.Children.Add(Label($"还有 {cards.Count - 80} 项，处理后依次显示"));
        var all = Small("全部知道了", () => { foreach (var (e, n) in cards) e.Pending.Remove(n); Submit(); });
        var header = Dock(Line(missed > 0 ? $"有 {missed} 项错过的提醒" : $"日程提醒  ·  {cards.Count}", true), right: all);
        var panel = Dock(Ui.Scroll(list), top: header, bottom: Label("确认或关闭窗口仅清除提醒，不会标为完成。"));
        panel.Margin = new Thickness(10);
        reminder.Height = Math.Min(area.Height * .82, 151 + Math.Min(cards.Count, 4) * 165);
        reminder.Left = area.Right - reminder.Width - 14;
        reminder.Top = area.Bottom - reminder.Height - 14;
        reminder.Content = panel;
        if (!reminder.IsVisible) reminder.Show();
    }
    private static List<(Entry, Notice)> cardsSnapshot = [];
}
