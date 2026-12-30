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
        bool test = smoke || args.Contains("--self-test");
        if (test)
        {
            Console.SetOut(new StreamWriter(Console.OpenStandardOutput(), new System.Text.UTF8Encoding(false)) { AutoFlush = true });
            Console.SetError(new StreamWriter(Console.OpenStandardError(), new System.Text.UTF8Encoding(false)) { AutoFlush = true });
        }
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        try
        {
            app.Resources.MergedDictionaries.Add(new ResourceDictionary { Source = new Uri("/Darling;component/Theme.xaml", UriKind.Relative) });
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
    static readonly string[] glyphs = { "\uEB51", "\uE9D9", "\uE9D5", "\uE787", "\uE70B", "\uE7B8", "\uE713" };
    static readonly Dictionary<string, Button> nav = new();
    static readonly Border pageHost = new();
    static string current = "我的 02";
    static Forms.NotifyIcon? tray;
    static Button focusButton = null!, soundButton = null!, resumeButton = null!, transferButton = null!;
    static DispatcherTimer? pulse, frames, saveDelay;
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
            Width = Math.Min(1060, area.Width),
            Height = Math.Min(740, area.Height),
            MinWidth = Math.Min(890, area.Width),
            MinHeight = Math.Min(590, area.Height)
        };
        Application.Current.MainWindow = Main;
        var brand = Text("♥ Darling", 23, Red, true); brand.TextWrapping = TextWrapping.NoWrap;
        brand.FontFamily = new FontFamily("Georgia"); brand.FontStyle = FontStyles.Italic;
        var mark = Text("C O D E    ·    0 0 2", 10, Muted, true);
        mark.Margin = new Thickness(2, 5, 0, 0);
        var header = Col(brand, mark); header.Margin = new Thickness(12, 10, 0, 30);
        var sidebar = new DockPanel { Margin = new Thickness(13, 18, 13, 14) };
        var links = Col(header);
        var footer = Col();
        foreach (var (name, i) in pages.Select((name, i) => (name, i)))
        {
            var icon = Text(glyphs[i], 17); icon.FontFamily = new FontFamily("Segoe MDL2 Assets"); icon.Width = 32;
            var label = Text(name, 14);
            var button = Btn("", () => Go(name)); button.Content = Row(icon, label);
            button.HorizontalContentAlignment = HorizontalAlignment.Left;
            button.Height = 41; button.Padding = new Thickness(13, 0, 0, 0);
            nav.Add(name, button);
            if (i == 2) links.Children.Add(new Separator { Margin = new Thickness(8, 9, 8, 9), Opacity = .25 });
            if (i < 6) links.Children.Add(button);
        }
        soundButton = Btn("声音", Sound.Open); focusButton = Btn("专注", Sound.Focus);
        foreach (var b in new[] { soundButton, focusButton }) { b.FontSize = 13; b.Padding = new Thickness(7); b.MinWidth = 56; }
        resumeButton = Btn("结束演示隐藏", () => Present(false), true);
        resumeButton.Visibility = Visibility.Collapsed;
        transferButton = Btn("", Cargo.ReturnToTransfer);
        transferButton.Visibility = Visibility.Collapsed;
        footer.Children.Add(transferButton); footer.Children.Add(resumeButton); footer.Children.Add(nav["设置"]);
        footer.Children.Add(new Separator { Margin = new Thickness(9), Opacity = .3 });
        var tools = Row(soundButton, focusButton); tools.HorizontalAlignment = HorizontalAlignment.Center; footer.Children.Add(tools);
        DockPanel.SetDock(footer, Dock.Bottom); sidebar.Children.Add(footer); sidebar.Children.Add(links);
        var root = new DockPanel { Background = Paper };
        var rail = new Border { Child = sidebar, Width = 182, Background = Brush("#F7F3EF"), BorderBrush = Brush("#EAE3DE"), BorderThickness = new Thickness(0, 0, 1, 0) };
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
    static void Navigate(string page)
    {
        current = page;
        foreach (var pair in nav)
        {
            bool sel = pair.Key == page;
            pair.Value.Background = sel ? Brush("#F5DEDE") : Brushes.Transparent;
            foreach (TextBlock t in ((StackPanel)pair.Value.Content).Children)
            {
                t.Foreground = sel ? Red : Ink; t.FontWeight = sel ? FontWeights.SemiBold : FontWeights.Normal;
            }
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
        frames = Every(33, Frame); pulse = Every(1000, Tick); Tick();
    }
    static void Tick()
    {
        if (quitting) return;
        if (seconds++ % 5 == 0) { Planner.Tick(); SweepMemory(); }
        Connect.Tick();
        if (DateTime.UtcNow >= cleanupAt) { cleanupAt = DateTime.UtcNow.AddHours(1); Cargo.Cleanup(); }
        transferButton.Content = Cargo.TransferLabel;
        transferButton.Visibility = Cargo.TransferLabel == null ? Visibility.Collapsed : Visibility.Visible;
        Sound.Tick(); focusButton.Content = Sound.Label; soundButton.Content = Sound.Playing ? "播放中" : "声音";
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
        frames?.Stop(); pulse?.Stop(); saveDelay?.Stop();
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
