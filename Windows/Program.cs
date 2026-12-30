using System.Threading;
using System.Windows.Input;
using System.Windows.Threading;
using System.Windows.Interop;
using Microsoft.Win32;
using Forms = System.Windows.Forms;
using static Darling.Ui;

namespace Darling;

internal sealed class Options
{
    public int Height { get; set; } = 242;
    public double Orbit { get; set; } = .7;
    public double? Left { get; set; }
    public double? Top { get; set; }
    public string Edge { get; set; } = "";
    public string? Monitor { get; set; }
    public bool Topmost { get; set; } = true;
    public bool Tray { get; set; }
    public bool FullScreen { get; set; } = true;
    public bool Frozen { get; set; }
    public bool Snap { get; set; } = true;
    public bool Peek { get; set; } = true;
    public bool Hover { get; set; } = true;
    public bool Track { get; set; } = true;
    public bool Breathing { get; set; } = true;
    public bool Pinch { get; set; } = true;
    public bool Desktops { get; set; } = true;
    public string Shortcut { get; set; } = "";
    public int Pace { get; set; } = 2;
    public int Idle { get; set; } = 35;
    public HashSet<string> Favorites { get; set; } = new();
    public int Mode { get; set; }
    public bool Proactive { get; set; } = true;
    public int Frequency { get; set; } = 1;
    public int Temper { get; set; }
    public string Name { get; set; } = "";
    public bool Work { get; set; } = true;
    public int Schedule { get; set; } = 1;
    public int Days { get; set; } = 7;
}

internal static class Program
{
    [STAThread]
    public static int Main(string[] args)
    {
        bool smoke = args.Contains("--smoke-test");
        bool live = args.Contains("--desktop-test");
        bool test = smoke || live || args.Contains("--self-test");
        if (test)
        {
            Console.SetOut(new StreamWriter(Console.OpenStandardOutput(), new System.Text.UTF8Encoding(false)) { AutoFlush = true });
            Console.SetError(new StreamWriter(Console.OpenStandardError(), new System.Text.UTF8Encoding(false)) { AutoFlush = true });
        }
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        try
        {
            RegisterAppearance(app.Resources);
            app.Resources.MergedDictionaries.Add(new ResourceDictionary { Source = new Uri("/Darling;component/Theme.xaml", UriKind.Relative) });
            RegisterChrome();
            if (live) return Hub.DesktopTest();
            if (smoke) return Hub.Smoke();
            if (test) return Hub.Verify(args.Contains("--render"));
            using var single = new Mutex(true, @"Local\Darling.02.Windows", out bool created);
            using var activate = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\Darling.02.Activate");
            if (!created) { activate.Set(); return 0; }
            app.DispatcherUnhandledException += (_, e) =>
            {
                e.Handled = true;
                MessageBox.Show("操作未能完成。" + Environment.NewLine + e.Exception.Message, "02 · Darling", MessageBoxButton.OK, MessageBoxImage.Warning);
            };
            Hub.Start(args.Contains("--background"));
            var wait = ThreadPool.RegisterWaitForSingleObject(activate, (_, _) => app.Dispatcher.BeginInvoke(() => Hub.Go("我的 02")), null, -1, false);
            var result = app.Run();
            wait.Unregister(null);
            return result;
        }
        catch (Exception e)
        {
            if (test) Console.Error.WriteLine(e);
            else MessageBox.Show("启动失败，原有数据已保留。\n" + e.Message, "02 · Darling");
            return 1;
        }
    }
}

internal static partial class Hub
{
    public static Options O { get; private set; } = new();
    static readonly string[] pages = { "我的 02", "项目动态", "待办清单", "日历", "备忘录", "暂存舱", "设置" };
    static readonly string[] glyphs = ["heart", "waveform.path.ecg", "checklist", "calendar", "book.closed", "shippingbox", "gearshape"];
    static readonly Dictionary<string, Button> nav = new();
    static readonly Border pageHost = new();
    static string current = "我的 02";
    static Forms.NotifyIcon? tray;
    static Button focusButton = null!, soundButton = null!, resumeButton = null!, transferButton = null!;
    static DispatcherTimer? pulse, levelTimer, saveDelay;
    static bool quitting;
    static DateTime cleanupAt = DateTime.MinValue;
    static int seconds;
    public static void SaveOptions()
    {
        saveDelay?.Stop();
        saveDelay = Every(350, () => { saveDelay?.Stop(); Save("desktop.json", O); });
    }
    static void SetTray()
    {
        if (Testing) return;
        if (tray == null)
        {
            tray = new Forms.NotifyIcon { Text = "02 · Darling", Icon = System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!) };
            tray.DoubleClick += (_, _) => Go("我的 02");
            var menu = new Forms.ContextMenuStrip();
            menu.Opening += (_, _) =>
            {
                menu.Items.Clear();
                void Add(string title, Action click) => menu.Items.Add(title, null, (_, _) => Main.Dispatcher.BeginInvoke(click));
                Add("打开工作台", () => Go("我的 02"));
                if (Presenting) Add("结束演示隐藏", () => Present(false));
                else
                {
                    Add(visible ? "隐藏 02" : "召回 02", () => Visible(!visible));
                    Add("新建桌面便签", Planner.Sticky);
                    Add("暂存舱", Cargo.Show);
                    if (ChatEnabled) Add("和 02 聊天", Connect.Chat);
                    if (Sound.Playing) Add("停止所有声音", Sound.Stop);
                }
                Add("设置", () => Go("设置"));
                Add("退出 02 · Darling", Quit);
            };
            tray.ContextMenuStrip = menu;
        }
        tray.Visible = O.Tray;
    }
    static void CreateMain()
    {
        var area = SystemParameters.WorkArea;
        Main = new Window
        {
            Title = "02 · Darling",
            WindowStartupLocation = WindowStartupLocation.CenterScreen,
            Width = Math.Min(942, area.Width),
            Height = Math.Min(654, area.Height),
            MinWidth = Math.Min(850, area.Width),
            MinHeight = Math.Min(601, area.Height)
        };
        Application.Current.MainWindow = Main;
        var brand = Text("Darling", 24, Ink, true);
        brand.FontFamily = new FontFamily("Georgia"); brand.FontStyle = FontStyles.Italic; brand.FontWeight = FontWeights.Bold;
        brand.Margin = new Thickness(8, 0, 0, 0);
        var mark = Text("C O D E   ·   0 0 2", 10.5, Muted, true);
        mark.FontFamily = new FontFamily("Consolas"); mark.Margin = new Thickness(0, 3, 0, 0);
        var header = Col(Row(Icon("heart.fill", 16, Red), brand), mark);
        header.Margin = new Thickness(12, 16, 0, 29);
        var sidebar = new DockPanel { Margin = new Thickness(14, 18, 14, 18) };
        var links = Col(header);
        var footer = Col();
        foreach (var (name, i) in pages.Select((name, i) => (name, i)))
        {
            var button = Link("", () => Go(name)); button.Tag = glyphs[i];
            System.Windows.Automation.AutomationProperties.SetName(button, name);
            button.Height = 38; button.Margin = new Thickness(0, 2.5, 0, 2.5);
            button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            button.VerticalContentAlignment = VerticalAlignment.Stretch;
            nav.Add(name, button);
            if (i == 2) links.Children.Add(Rule(10, 6));
            if (i < 6) links.Children.Add(button);
        }
        soundButton = Link("", Sound.Open); focusButton = Link("", Sound.Focus);
        foreach (var b in new[] { soundButton, focusButton }) { b.Height = 28; b.Margin = new Thickness(5, 0, 5, 0); }
        UpdateFoot();
        resumeButton = Btn("结束演示隐藏", () => Present(false), true);
        resumeButton.Visibility = Visibility.Collapsed;
        transferButton = Link("", Cargo.ReturnToTransfer);
        transferButton.Visibility = Visibility.Collapsed;
        footer.Children.Add(transferButton); footer.Children.Add(resumeButton); footer.Children.Add(nav["设置"]);
        footer.Children.Add(Rule(0, 12));
        focusButton.HorizontalAlignment = HorizontalAlignment.Right;
        soundButton.HorizontalAlignment = HorizontalAlignment.Left;
        footer.Children.Add(Beside(soundButton, focusButton));
        DockPanel.SetDock(footer, Dock.Bottom); sidebar.Children.Add(footer); sidebar.Children.Add(links);
        var root = new DockPanel { Background = Paper };
        var rail = new Border { Child = sidebar, Width = 180, Background = Tone("#F7F4F0", "#252226"), BorderBrush = Tone("#C9C6C5", "#464249"), BorderThickness = new Thickness(0, 0, 1, 0) };
        DockPanel.SetDock(rail, Dock.Left);
        root.Children.Add(rail); root.Children.Add(pageHost); pageHost.ClipToBounds = true;
        Main.Content = root;
        Main.Closing += (_, e) => { if (!quitting) { e.Cancel = true; Main.Hide(); } };
        Main.PreviewKeyDown += (_, e) =>
        {
            var m = Keyboard.Modifiers;
            Action? click = (m, e.Key) switch
            {
                (ModifierKeys.Control, Key.J) => Cargo.Show,
                (ModifierKeys.Shift | ModifierKeys.Control, Key.N) => Planner.Sticky,
                (ModifierKeys.Control, Key.OemComma) => () => Go("设置"),
                (ModifierKeys.Control, Key.W) => Main.Hide,
                (ModifierKeys.Control, Key.Q) => Quit,
                _ => null
            };
            if (click != null) { e.Handled = true; if (Presenting && e.Key is Key.J or Key.N) Present(false); click(); }
        };
        var handle = new WindowInteropHelper(Main).EnsureHandle();
        HwndSource.FromHwnd(handle)?.AddHook(HotKey);
    }
    static Border Rule(double x = 0, double y = 0) => new() { Height = 1, Margin = new Thickness(x, y, x, y), Background = Tone("#21000000", "#29FFFFFF") };
    internal static Button SoundAnchor(bool focus) => focus ? focusButton : soundButton;
    static void UpdateFoot()
    {
        void Assign(Button b, string key, string title)
        {
            if (b.Tag as string == key + title) return;
            b.Tag = key + title;
            b.Content = Caption(key, title, 14, Ink, 12);
            System.Windows.Automation.AutomationProperties.SetName(b, title);
        }
        Assign(soundButton, Sound.Playing ? "waveform" : "headphones", Sound.Playing ? "播放中" : "声音");
        Assign(focusButton, Sound.Label == "已完成" ? "checkmark.circle" : !Sound.Focusing && Sound.Label != "专注" ? "pause.circle" : "timer", Sound.Label);
    }
    static void Navigate(string page)
    {
        current = page;
        foreach (var (name, button) in nav)
        {
            bool sel = name == page;
            var color = sel ? (Dark ? Ink : Red) : Tone("#414041", "#DAD6DD");
            var icon = Icon((string)button.Tag, 18, color);
            icon.Margin = new Thickness(13, 0, 12, 0);
            button.Content = new Border { Child = Row(icon, Text(name, 14, color, sel)), CornerRadius = new CornerRadius(10), Background = sel ? Tone("#F2E1DF", "#6D2A37") : Brushes.Transparent };
        }
        preview = null;
        pageHost.Child = page switch
        {
            "项目动态" => Connect.Jobs(),
            "待办清单" => Planner.Todos(),
            "日历" => Planner.Calendar(),
            "备忘录" => Planner.Notes(),
            "暂存舱" => Cargo.Page(),
            "设置" => Preferences(),
            _ => Home()
        };
    }
    public static void Go(string page)
    {
        if (quitting) return;
        CloseOrbit();
        Navigate(page);
        if (!Main.IsVisible) Main.Show();
        if (!Testing) StartAnimation();
        if (Main.WindowState == WindowState.Minimized) Main.WindowState = WindowState.Normal;
        if (!Testing) { FollowDesktop(Main, true); Main.Activate(); }
    }
    public static void Start(bool background)
    {
        Directory.CreateDirectory(Root);
        O = Load("desktop.json", new Options());
        if (O.Favorites == null || O.Name == null || O.Shortcut == null || O.Edge == null || O.Mode is < 0 or > 2 || O.Schedule is < 0 or > 2 ||
           O.Frequency is < 0 or > 2 || O.Temper is < 0 or > 3 || O.Pace is < 0 or > 2 || O.Days is not (0 or 1 or 3 or 7))
            throw new InvalidDataException("desktop.json 设置有误，请先检查或备份该文件。");
        O.Height = Math.Clamp(O.Height, 120, 520); O.Orbit = Math.Clamp(O.Orbit, .55, 1.2); O.Idle = Math.Clamp(O.Idle, 15, 180);
        CreateMain();
        PreparePet();
        if (Testing) { Main.ShowActivated = false; Main.ShowInTaskbar = false; Main.Opacity = pet.Opacity = 0; }
        SetTray(); Sound.Restore(); ResetMemory(); Planner.Restore(); Connect.Restore();
        ChangeShortcut(O.Shortcut);
        Application.Current.SessionEnding += (_, _) => { quitting = true; Finish(); };
        SystemEvents.PowerModeChanged += (_, e) => Main.Dispatcher.BeginInvoke(() =>
        {
            if (e.Mode == PowerModes.Suspend) { Planner.Sleeping(true); Sound.Stop(); }
            if (e.Mode == PowerModes.Resume) { Planner.Sleeping(false); cleanupAt = DateTime.MinValue; Tick(); }
        });
        SystemEvents.SessionSwitch += (_, e) => Main.Dispatcher.BeginInvoke(() =>
        {
            if (e.Reason == SessionSwitchReason.SessionLock) { Planner.Locked(true); Sound.Stop(); }
            if (e.Reason == SessionSwitchReason.SessionUnlock) { Planner.Locked(false); Tick(); }
        });
        SystemEvents.DisplaySettingsChanged += (_, _) => Main.Dispatcher.BeginInvoke(() => Position(false));
        if (!background) Go("我的 02");
        pulse = Every(1000, Tick);
        levelTimer = Every(200, MaintainLevel);
        Tick(); StartAnimation();
    }
    static void Tick()
    {
        if (quitting) return;
        if (seconds++ % 5 == 0) { Planner.Tick(); SweepMemory(); }
        Connect.Tick();
        if (DateTime.UtcNow >= cleanupAt) { cleanupAt = DateTime.UtcNow.AddHours(1); Cargo.Cleanup(); }
        transferButton.Content = Cargo.TransferLabel;
        transferButton.Visibility = Cargo.TransferLabel == null ? Visibility.Collapsed : Visibility.Visible;
        Sound.Tick(); UpdateFoot();
        SyncPet(); Proactive();
    }
    static void Present(bool hidden)
    {
        Presenting = hidden;
        if (hidden) { EndFlight(); Sound.Stop(); Sound.CloseTools(); CloseOrbit(); bubble?.Hide(); }
        Connect.SetHidden(hidden); Planner.SetHidden(hidden); Cargo.SetHidden(hidden);
        resumeButton.Visibility = hidden ? Visibility.Visible : Visibility.Collapsed;
        SyncPet(); Navigate(current);
    }
    static bool finished;
    static void Finish()
    {
        if (finished) return;
        Save("desktop.json", O); Planner.Shutdown();
        StopAnimation(); levelTimer?.Stop(); pulse?.Stop(); saveDelay?.Stop();
        Unregister(); tray?.Dispose(); Sound.Stop();
        Connect.Shutdown();
        finished = true;
    }
    static async void Quit()
    {
        if (quitting) return;
        quitting = true; Main.IsEnabled = false;
        try { await Cargo.Flush(); Finish(); Application.Current.Shutdown(); }
        catch (Exception e) { quitting = false; Main.IsEnabled = true; Cargo.Cleanup(); Info("退出前保存失败，请检查本地存储。\n" + e.Message); }
    }
}
