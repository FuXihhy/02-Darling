using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Shell;
using Forms = System.Windows.Forms;

namespace Darling;

internal static partial class Hub
{
    static void TrayClick(string label)
    {
        Assert(Testing && tray?.Visible == true, "QA tray icon visible");
        tray!.ContextMenuStrip!.Items.Cast<Forms.ToolStripItem>().Single(i => i.Text == label).PerformClick();
    }
    static void ShellChecks()
    {
        const int caption = 0x00C00000, systemMenu = 0x80000, resize = 0x40000, min = 0x20000, max = 0x10000;
        const int expected = caption | systemMenu | resize | min | max;
        var handle = Handle(Main);
        void Command(int code) { SendMessageW(handle, 0x0112, code, 0); Pump(); }
        const int minimize = 0xF020, maximize = 0xF030, restore = 0xF120, close = 0xF060;
        Assert(Testing && Main.WindowStyle == WindowStyle.SingleBorderWindow && WindowChrome.GetWindowChrome(Main) == null &&
            (GetWindowLongW(handle, -16) & expected) == expected, "system caption, menu, resize, minimize and maximize");
        Assert(pet.WindowStyle == WindowStyle.None && pet.AllowsTransparency && (GetWindowLongW(Handle(pet), -16) & caption) == 0,
            "transparent companion remains borderless");
        var client = (FrameworkElement)Main.Content;
        Assert(Math.Abs(client.ActualWidth - (Main.Width - Main.MinWidth + 850)) < 2 || Main.Width == Main.MinWidth, "client width");
        Assert(Math.Abs(client.ActualHeight - (Main.Height - Main.MinHeight + 565)) < 2 || Main.Height == Main.MinHeight, "client height");
        Console.WriteLine($"PASS native caption · WS_OVERLAPPEDWINDOW / borderless pet / client {client.ActualWidth:0.#} × {client.ActualHeight:0.#}");

        var screens = new[] { new Rect(0, 0, 1280, 700), new Rect(-1600, 52, 1600, 950), new Rect(-1024, -720, 800, 500) };
        foreach (var area in screens)
        {
            var frame = new WorkspaceFrame("unplugged", 5000, -4400, 1500, 42).Fit(area, 850, 565);
            Assert(area.Contains(frame) && frame.Top == area.Top && frame.Right == area.Right && frame.Height == Math.Min(565, area.Height),
                "restore in resized workspace");
        }
        var work = Work(Forms.Screen.FromHandle(handle));
        Main.Left = work.Left + Math.Min(43, Math.Max(0, work.Width - Main.Width));
        Main.Top = work.Top + Math.Min(38, Math.Max(0, work.Height - Main.Height));
        Main.Width = Math.Max(Main.MinWidth, Main.Width - 20);
        Main.Height = Math.Max(Main.MinHeight, Main.Height - 17);
        Pump(); RememberFrame();
        var expectedFrame = O.Workspace!;
        Save("qa-frame.json", O);
        Main.Left = work.Left; Main.Top = work.Top; Main.Width = Main.MinWidth; Main.Height = Main.MinHeight;
        Pump(); RestoreFrame(Load("qa-frame.json", new Options()).Workspace); Pump();
        var restored = expectedFrame.Fit(work, Main.MinWidth, Main.MinHeight);
        Assert(Math.Abs(Main.Left - restored.X) < 2 && Math.Abs(Main.Top - restored.Y) < 2 && Math.Abs(Main.ActualWidth - restored.Width) < 2 &&
            Math.Abs(Main.ActualHeight - restored.Height) < 2, "workspace position and size round trip");
        Console.WriteLine("PASS workspace placement · size and position round trip / small monitor / negative origin / clamping");

        var migrated = System.Text.Json.JsonSerializer.Deserialize<Options>("""{"Tray":true}""");
        Assert(migrated is { Tray: true, MinimizeToTray: true }, "older settings keep the permanent icon");
        Assert(!O.Tray && O.MinimizeToTray && tray?.Visible != true, "default temporary icon");
        Go("设置"); Pump();
        var settings = pageHost.Child;
        static IEnumerable<CheckBox> Switches(DependencyObject root)
        {
            if (root is CheckBox toggle) yield return toggle;
            foreach (var child in LogicalTreeHelper.GetChildren(root).OfType<DependencyObject>())
                foreach (var item in Switches(child)) yield return item;
        }
        void Toggle(string label)
        {
            var control = Switches(settings!).Single(t => t.Content as string == label);
            ((IToggleProvider)new CheckBoxAutomationPeer(control)).Toggle();
            Pump();
        }
        var normalFrame = O.Workspace;
        Command(minimize);
        Assert(O.Workspace == normalFrame, "minimize must preserve position");
        Assert(!Main.IsVisible && IsIconic(handle) && pet.IsVisible && tray?.Visible == true, "minimize to temporary tray");
        TrayClick("打开工作台"); Pump();
        Assert(Main.IsVisible && !IsIconic(handle) && tray?.Visible == false && pageHost.Child == settings, "restore original view");
        Command(maximize); Assert(IsZoomed(handle), "maximize");
        Command(minimize); Assert(!Main.IsVisible && tray?.Visible == true, "maximized to tray");
        Reopen(); Pump();
        Assert(Main.IsVisible && IsZoomed(handle) && tray?.Visible == false && pageHost.Child == settings, "reopen maximized view");
        Command(restore);
        const string always = "始终在系统托盘显示图标", temporary = "工作台最小化到系统托盘";
        Toggle(always);
        Assert(O.Tray && tray?.Visible == true, "always show");
        Command(close);
        Assert(!Main.IsVisible && pet.IsVisible && tray?.Visible == true, "system close keeps pet and permanent icon");
        TrayClick("打开工作台"); Pump();
        Assert(Main.IsVisible && pageHost.Child == settings, "reopen after system close");
        Command(minimize); Assert(!Main.IsVisible, "minimize with permanent icon");
        TrayClick("打开工作台"); Pump();
        Assert(Main.IsVisible && tray?.Visible == true && !IsZoomed(handle), "permanent icon survives restore");
        Toggle(temporary);
        Save("qa-shell.json", O);
        Assert(Load("qa-shell.json", new Options()) is { Tray: true, MinimizeToTray: false }, "independent settings persist");
        Command(minimize);
        Assert(Main.IsVisible && IsIconic(handle) && tray?.Visible == true, "taskbar with permanent icon");
        Command(restore); Toggle(always);
        Command(minimize);
        Assert(Main.IsVisible && IsIconic(handle) && tray?.Visible == false, "taskbar only");
        Command(restore); Toggle(temporary);
        Assert(O.MinimizeToTray && !O.Tray && Main.WindowState == WindowState.Normal, "original options restored");
        Command(minimize); Go("我的 02"); Pump();
        Assert(Main.IsVisible && current == "我的 02" && tray?.Visible == false, "direct navigation from tray");
        Console.WriteLine("PASS tray · both switches × four combinations / temporary icon / preserve page and maximization / reopen / direct navigation");
    }
    static void ShellQuit()
    {
        Main.WindowState = WindowState.Minimized;
        Pump();
        Assert(!Main.IsVisible, "exit while minimized to tray");
        TrayClick("退出 02 · Darling");
    }
}
