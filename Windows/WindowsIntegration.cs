using System.Runtime.InteropServices;
using System.Windows.Input;
using System.Windows.Interop;
using Microsoft.Win32;
using Forms = System.Windows.Forms;
using static Darling.Ui;

namespace Darling;

internal static partial class Hub
{
    [DllImport("user32.dll")] static extern bool RegisterHotKey(nint handle, int id, uint modifiers, uint code);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(nint handle, int id);
    [DllImport("user32.dll")] static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetWindowPos(nint handle, nint order, int x, int y, int w, int h, uint flags);
    [DllImport("user32.dll")] static extern int GetWindowLongW(nint handle, int index);
    [DllImport("user32.dll")] static extern int SetWindowLongW(nint handle, int index, int value);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(nint handle, out uint process);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(nint handle, System.Text.StringBuilder name, int length);
    [DllImport("user32.dll")] static extern nint MonitorFromPoint(System.Drawing.Point p, uint flags);
    [DllImport("shcore.dll")] static extern int GetDpiForMonitor(nint monitor, int type, out uint x, out uint y);
    [StructLayout(LayoutKind.Sequential)] struct NativeRect { public int L, T, R, B; }
    [DllImport("user32.dll")] static extern uint GetDpiForWindow(nint handle);
    [DllImport("user32.dll")] static extern bool AdjustWindowRectExForDpi(ref NativeRect rect, int style, bool menu, int extendedStyle, uint dpi);
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(nint hwnd, int attribute, ref int value, int size);
    internal static void UseSystemCaptions()
    {
        if (!Dark || SystemParameters.HighContrast) return;
        EventManager.RegisterClassHandler(typeof(Window), FrameworkElement.LoadedEvent, new RoutedEventHandler((sender, _) =>
        {
            if (sender is Window { WindowStyle: WindowStyle.SingleBorderWindow } window)
            {
                int dark = 1;
                // DWMWA_USE_IMMERSIVE_DARK_MODE. Unsupported builds retain their system default.
                DwmSetWindowAttribute(new WindowInteropHelper(window).Handle, 20, ref dark, sizeof(int));
            }
        }));
    }
    static void SizeWorkspace(nint handle)
    {
        // The dashboard dimensions describe the client area. Include the system's
        // actual caption and resize margins at this monitor's pixel density.
        var dpi = GetDpiForWindow(handle);
        var frame = new NativeRect();
        if (dpi == 0 || !AdjustWindowRectExForDpi(ref frame, GetWindowLongW(handle, -16), false, GetWindowLongW(handle, -20), dpi)) return;
        double dx = (frame.R - frame.L) * 96d / dpi, dy = (frame.B - frame.T) * 96d / dpi;
        var work = Work(Forms.Screen.FromHandle(handle));
        Main.MinWidth = Math.Min(850 + dx, work.Width);
        Main.MinHeight = Math.Min(565 + dy, work.Height);
        Main.Width = Math.Min(942 + dx, work.Width);
        Main.Height = Math.Min(618 + dy, work.Height);
    }
    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("A5CD92FF-29BE-454C-8D04-D82879FB3F1B")]
    interface IDesktops
    {
        [PreserveSig] int IsWindowOnCurrentVirtualDesktop(nint handle, out int current);
        [PreserveSig] int GetWindowDesktopId(nint handle, out Guid id);
        [PreserveSig] int MoveWindowToDesktop(nint handle, ref Guid id);
    }
    static IDesktops? desktops;
    static bool desktopsUnavailable;
    public static void FollowDesktop(Window window, bool force = false)
    {
        // Pointer movement can arrive hundreds of times per second. The
        // current virtual desktop is rechecked on the next regular tick.
        if ((!force && (dragging || !O.Desktops)) || Testing || desktopsUnavailable) return;
        var handle = new WindowInteropHelper(window).Handle;
        var active = GetForegroundWindow();
        if (active == 0 || handle == 0 || handle == active) return;
        try
        {
            desktops ??= (IDesktops)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("AA509086-5CA9-4C25-8F95-589D3C07B48A"), true)!)!;
            if (desktops.IsWindowOnCurrentVirtualDesktop(handle, out var here) == 0 && here == 0 &&
               desktops.GetWindowDesktopId(active, out var id) == 0 && id != Guid.Empty)
                desktops.MoveWindowToDesktop(handle, ref id);
        }
        catch (COMException) { desktops = null; }
        catch (Exception e) when (e is InvalidCastException or TypeLoadException) { desktopsUnavailable = true; }
    }
    [DllImport("user32.dll")] static extern bool IsZoomed(nint hwnd);
    [DllImport("user32.dll")] static extern bool IsIconic(nint hwnd);
    [DllImport("user32.dll")] static extern bool GetClientRect(nint hwnd, out NativeRect rect);
    [DllImport("user32.dll")] static extern bool ClientToScreen(nint hwnd, ref System.Drawing.Point p);
    [DllImport("user32.dll")] static extern nint GetWindow(nint hwnd, int command);
    [DllImport("user32.dll")] static extern nint WindowFromPoint(System.Drawing.Point point);
    static nint lastForeground;
    static void SetLevel(Window w, bool pinned, bool raise = false)
    {
        if (w.Topmost != pinned) w.Topmost = pinned;
        var h = new WindowInteropHelper(w).Handle;
        if (h == 0 || !w.IsVisible) return;
        const int topmost = 8;
        bool actual = (GetWindowLongW(h, -20) & topmost) != 0;
        // HWND_TOPMOST without activation. Repair a native demotion even
        // when WPF still has Topmost=true (Show Desktop, display changes).
        if (actual != pinned || pinned && raise)
            SetWindowPos(h, pinned ? -1 : -2, 0, 0, 0, 0, 0x13);
    }
    static void MaintainLevel()
    {
        if (pet == null || !pet.IsVisible || !visible || Presenting || ship != null) return;
        nint foreground = GetForegroundWindow();
        bool changed = lastForeground != foreground;
        lastForeground = foreground;
        if (O.Topmost && pet.WindowState == WindowState.Minimized) pet.WindowState = WindowState.Normal;
        bool raise = changed && orbit == null && !dragging;
        SetLevel(pet, O.Topmost, raise);
        if (badge?.IsVisible == true) SetLevel(badge, O.Topmost, raise);
        if (bubble?.IsVisible == true) SetLevel(bubble, O.Topmost, raise);
    }
    static bool CoversDisplay(nint win, System.Drawing.Rectangle display)
    {
        // A maximized / snapped app can have invisible resize borders beyond
        // the monitor. Only a borderless client occupying the display counts.
        if (IsZoomed(win) || IsIconic(win) || !GetClientRect(win, out var r)) return false;
        var pt = new System.Drawing.Point();
        if (!ClientToScreen(win, ref pt)) return false;
        return pt.X == display.Left && pt.Y == display.Top && r.R == display.Width && r.B == display.Height &&
            (GetWindowLongW(win, -16) & 0x00C00000) == 0;
    }
    public static bool Fullscreen()
    {
        if (Testing || !O.FullScreen) return false;
        var win = GetForegroundWindow();
        if (win == 0) return false;
        GetWindowThreadProcessId(win, out var pid);
        if (pid == Environment.ProcessId) return false;
        var name = new System.Text.StringBuilder(128);
        GetClassName(win, name, name.Capacity);
        if (name.ToString() is "Progman" or "WorkerW" or "Shell_TrayWnd") return false;
        var monitor = Forms.Screen.FromHandle(win);
        if (monitor.DeviceName != ScreenAt(PetBounds).DeviceName) return false;
        return CoversDisplay(win, monitor.Bounds);
    }
    static double Dpi(Forms.Screen screen)
    {
        var b = screen.Bounds;
        var m = MonitorFromPoint(new System.Drawing.Point(b.Left + 1, b.Top + 1), 2);
        return GetDpiForMonitor(m, 0, out var x, out _) == 0 && x != 0 ? x / 96d : 1;
    }
    static Rect Work(Forms.Screen s)
    {
        var r = s.WorkingArea; double f = Dpi(s);
        return new Rect(r.Left / f, r.Top / f, r.Width / f, r.Height / f);
    }
    static Forms.Screen ScreenAt(Rect r)
    {
        if (pet != null && r == PetBounds)
        {
            var handle = new WindowInteropHelper(pet).Handle;
            if (handle != 0 && pet.IsVisible) return Forms.Screen.FromHandle(handle);
            var saved = Forms.Screen.AllScreens.FirstOrDefault(s => s.DeviceName == O.Monitor);
            if (saved != null) return saved;
        }
        var p = new Point(r.Left + r.Width / 2, r.Top + r.Height / 2);
        foreach (var screen in Forms.Screen.AllScreens) if (Work(screen).Contains(p)) return screen;
        return Forms.Screen.PrimaryScreen!;
    }
    internal static double DisplayScale(Rect bounds) => Dpi(ScreenAt(bounds));
    public static Rect WorkArea(Rect bounds) => Work(ScreenAt(bounds));
    static Point PhysicalPointer()
    {
        var p = Forms.Cursor.Position; return new Point(p.X, p.Y);
    }
    static void MoveToMonitor(Forms.Screen screen)
    {
        // WPF's Left/Top are local to the target DPI. Move the HWND across
        // the physical seam first, so two screens with overlapping DIP
        // coordinates never cause a fictitious drag in the opposite direction.
        var h = new WindowInteropHelper(pet).Handle;
        if (h == 0 || Forms.Screen.FromHandle(h).DeviceName == screen.DeviceName) return;
        var r = screen.WorkingArea;
        SetWindowPos(h, 0, r.Left + r.Width / 2 - (int)(pet.Width * Dpi(screen) / 2),
            r.Top + r.Height / 2 - (int)(pet.Height * Dpi(screen) / 2), 0, 0, 0x15);
    }
    internal static void PassMouse(Window w, bool ignore)
    {
        var h = new WindowInteropHelper(w).Handle;
        if (h == 0) return;
        var s = GetWindowLongW(h, -20);
        int flags = ignore ? s | 32 : s & ~32;
        if (w == pet) flags |= 0x08000000 | 0x80; // WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW
        if (flags != s) SetWindowLongW(h, -20, flags);
    }
    static readonly string[] shortcuts = { "", "V", "J", "D", "C", "S" };
    static void Unregister()
    {
        if (!Testing) UnregisterHotKey(new WindowInteropHelper(Main).Handle, 33);
    }
    static void ChangeShortcut(string key)
    {
        if (Testing) return;
        Unregister();
        if (key != "" && (!shortcuts.Contains(key) || !RegisterHotKey(new WindowInteropHelper(Main).Handle, 33, 0x4007, key[0])))
        {
            key = ""; Info("快捷键已被占用，请在设置里换一个组合键。");
        }
        O.Shortcut = key; SaveOptions();
    }
    static nint HotKey(nint h, int message, nint w, nint l, ref bool handled)
    {
        if (message == 0x312 && w == 33 && !Presenting && O.Shortcut != "")
        {
            handled = true; Main.Dispatcher.BeginInvoke(() => { Cargo.Show(); Cargo.Paste(); });
        }
        return 0;
    }
    const string launchPath = @"Software\Microsoft\Windows\CurrentVersion\Run";
    static string launchCommand => "\"" + Environment.ProcessPath + "\" --background";
    static bool LoginEnabled()
    {
        if (Testing) return false;
        using var key = Registry.CurrentUser.OpenSubKey(launchPath);
        return key?.GetValue("02-Darling") as string == launchCommand;
    }
    static void Login(bool enabled)
    {
        if (Testing) return;
        try
        {
            using var key = Registry.CurrentUser.CreateSubKey(launchPath);
            if (enabled) key.SetValue("02-Darling", launchCommand);
            else key.DeleteValue("02-Darling", false);
        }
        catch (Exception e) { Info("登录启动设置失败。\n" + e.Message); Navigate("设置"); }
    }
    static DateTime traceUntil;
    static long lastPinch;
    static void Trace(string result)
    {
        if (DateTime.UtcNow >= traceUntil) return;
        try { File.AppendAllText(Path.Combine(Root, "gesture.log"), $"{DateTime.Now:HH:mm:ss}  {result}\n"); }
        catch (IOException) { traceUntil = DateTime.MinValue; }
        catch (UnauthorizedAccessException) { traceUntil = DateTime.MinValue; }
    }
    static void Pinch(int direction, bool resize)
    {
        if (Presenting || direction == 0) return;
        if (resize || !O.Pinch) { Trace("resize"); Resize(O.Height + direction * 10); return; }
        var now = Environment.TickCount64;
        var elapsed = now - lastPinch; lastPinch = now;
        if (elapsed < 350) return;
        if (direction > 0) { Trace("open"); Cargo.Show(); } else { Trace("close"); Cargo.Hide(); }
    }
    public static void HookPinch(FrameworkElement area)
    {
        // Windows precision touchpads often send Ctrl+wheel for pinch zoom.
        // Touch screens report cumulative scale through WPF manipulations.
        bool compact = area is Window && area != pet;
        area.PreviewMouseWheel += (_, e) =>
        {
            bool alt = Keyboard.Modifiers.HasFlag(ModifierKeys.Alt);
            if (!alt && !Keyboard.Modifiers.HasFlag(ModifierKeys.Control) && (O.Pinch || compact)) return;
            e.Handled = true;
            Pinch(Math.Sign(e.Delta), alt);
        };
        area.IsManipulationEnabled = true;
        double previous = 1;
        area.ManipulationStarting += (_, e) => { previous = 1; e.Mode = ManipulationModes.Scale; };
        area.ManipulationDelta += (_, e) =>
        {
            var scale = e.CumulativeManipulation.Scale.X;
            if (scale > 0 && double.IsFinite(scale) && Math.Abs(scale / previous - 1) > .09)
            {
                Pinch(Math.Sign(scale - previous), Keyboard.Modifiers.HasFlag(ModifierKeys.Alt)); previous = scale;
            }
            e.Handled = true;
        };
    }
}
