using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Controls.Primitives;
using static System.Math;
using static Darling.Ui;

namespace Darling;

internal static partial class Hub
{
    [DllImport("user32.dll")] static extern nint SendMessageW(nint hwnd, int message, nint state, nint packed);
    internal static bool NonInteractive(Window w) => (GetWindowLongW(Handle(w), -20) & 32) != 0;
    static nint Handle(Window w) => new WindowInteropHelper(w).Handle;
    static void MoveOverPet(Point local, int state = 0)
    {
        var v = HwndSource.FromHwnd(Handle(pet))!.CompositionTarget!.TransformToDevice.Transform(local);
        var xy = ((int)Round(v.X) & 0xffff) | ((int)Round(v.Y) << 16);
        SendMessageW(Handle(pet), 0x200, state, xy);
    }
    static void Gesture(bool reverse = false, bool held = false, bool torso = false, bool oneWay = false)
    {
        var mid = actor.HeadTransform().Transform(new Point(reverse ? 552 : 489, torso ? 841 : 263));
        double unit = actor.StrokeDistance;
        var points = oneWay ? new[] { -.5, 0, .5, .7 } : new[] { -.42, -.20, .08, .4, .10, -.39 };
        foreach (double x in points) MoveOverPet(mid + new Vector((reverse ? -1 : 1) * x * unit, 0), held ? 1 : 0);
    }
    static void InteractionChecks(bool write)
    {
        void Reset()
        {
            Play(""); handoff.Reset(); blinkAt = Time + 10; blinkStart = -1; direct.Clear(); ignoreUntil = 0;
            Pump(); Frame(); Pump();
        }
        Go("我的 02"); Reset();
        Assert(Dark == Environment.GetCommandLineArgs().Contains("--dark") && Main.Background == Paper &&
            (Ink.Color.R > Paper.Color.R) == Dark, "window, text and system palette");
        bool? toggled = null;
        var toggle = Switch("桌宠置顶", true, state => toggled = state);
        var peer = new System.Windows.Automation.Peers.CheckBoxAutomationPeer(toggle);
        ((System.Windows.Automation.Provider.IToggleProvider)peer).Toggle();
        Assert(toggled == false && toggle.IsChecked == false, "accessible switch writes preference");
        toggle.IsChecked = true;
        Assert(toggled == false, "view refresh leaves preference unchanged");
        Console.WriteLine("PASS palette and switches · " + (Dark ? "dark" : "light"));
        Assert(heightLabel?.Text == "242 pt" && cells.Count == 18, "Mac size picker and complete gallery");
        Assert(nav["我的 02"].ActualHeight >= 37 && heightSlider!.Template.FindName("PART_Track", heightSlider) is Track, "sidebar and custom slider");
        Assert(cells.Values.All(v => v.cell.ActualHeight is >= 25 and <= 37), "action heights at launch");
        Assert(!cells.Values.Any(v => v.cell.TransformToAncestor(pageHost).TransformBounds(new Rect(v.cell.RenderSize)).Bottom > pageHost.ActualHeight - 136), "unobscured last gallery row");
        Capture((FrameworkElement)Main.Content, "我的 02", write);
        Capture((FrameworkElement)VisualTreeHelper.GetChild(Main, 0), "dashboard", write);
        var initialWidth = Main.Width; var initialHeight = Main.Height;
        Main.Width = Main.MinWidth; Main.Height = Main.MinHeight; Pump();
        Assert(cells.Values.All(v => v.cell.ActualHeight is >= 25 and <= 37), "compact action heights");
        Assert(playButton!.TranslatePoint(new Point(), pageHost).Y + playButton.ActualHeight < pageHost.ActualHeight - 105, "compact playback controls");
        Capture((FrameworkElement)Main.Content, "compact", write);
        Main.Width = initialWidth; Main.Height = initialHeight; Pump();
        minus!.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent)); Assert(O.Height == 232, "shrink by ten");
        plus!.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent)); Assert(O.Height == 242, "grow by ten");
        Point OnFace(int y) => actor.HeadTransform().Transform(new Point(480, y));
        Assert(TapAction(OnFace(240), 1, 2) == "shy" && TapAction(OnFace(420), 1, 4) == "wink" &&
            TapAction(OnFace(420), 1, 4.8) == "pout", "tap regions and repeat");
        Assert(TapAction(actor.HeadTransform().Transform(new Point(741, 581)), 1, 7) == "sweet", "tap candy");
        var work = new Rect(0, 0, 1200, 800); var near = new Rect(996, 70, 200, 200);
        Assert(PeekTarget(near, work, new Vector(7, 0), "") == "right" && PeekTarget(near, work, new Vector(-30, 0), "right") == "" &&
            PeekTarget(near, work, new Vector(-2, 35), "") == "", "enter edge by frame, deliberate direction, pull back");
        var nearTop = new Rect(300, 6, 200, 200);
        Assert(PeekTarget(nearTop, work, new Vector(0, -12), "") == "top" &&
            PeekTarget(nearTop, work, new Vector(20, 3), "top") == "top" &&
            PeekTarget(nearTop, work, new Vector(0, 20), "top") == "", "dock, slide and release along top");
        var input = new HeadStroke();
        Assert(!input.Move(10, 0, 28) && !input.Move(31, .1, 28) && !input.Move(17, .9, 28), "expired reversal");
        foreach (int height in new[] { 120, 160, 242, 360, 480, 520 })
        {
            Resize(height); Reset();
            Assert(Abs(actor.StrokeDistance - Clamp(height * 28d / 242, 14, 52)) < .5, "scaled distance");
            Gesture(oneWay: true); Assert(action == "", "no one-way pat");
            direct.Clear(); Gesture(held: true); Assert(action == "", "no drag pat");
            Gesture(torso: true); Assert(action == "", "no torso pat");
            pass = true; Gesture(); pass = false; Assert(action == "", "no click-through pat");
            Gesture(); Assert(action == "pat" && patSide < 0, $"left finish at {height}, got {action}");
            var first = began; Gesture(true); Assert(first == began, "no restarted reaction");
            Reset(); Gesture(true); Assert(action == "pat" && patSide > 0, $"right finish at {height}, got {action} {patSide}");
        }
        Resize(242); Reset();
        var centre = preview!.HeadTransform().Transform(new Point(505, 245));
        foreach (double x in new[] { -.4, .4, -.3 }) Stroke(preview, inRoom, centre + new Vector(x * preview.StrokeDistance, 0), false);
        Assert(action == "pat", "preview sweep");
        began = Time - .66; Frame(); Pump();
        Capture((FrameworkElement)Main.Content, "head-stroke", write);
        foreach (string edge in new[] { "left", "right", "top", "bottom" })
        {
            O.Edge = edge; SizePet(); Reset(); Gesture();
            Assert(action == "pat", "pat on " + edge);
        }
        O.Edge = ""; Position(true); Reset();
        foreach (bool lying in new[] { true, false })
        {
            Reset(); Begin("sleepy"); bed = lying; began = Time - 5;
            Frame(); Pump(); Gesture();
            Assert(Waking && next.SequenceEqual(new[] { "pat" }), "wake with queued pat " + lying);
            began -= 4; Frame(); Pump(); Assert(action == "pat", "pat after wake");
        }
        Reset(); playlist = true; Gesture(); Assert(action == "", "playlist protection"); Reset();
        Play("hop"); began = Time - .46; Frame();
        var peak = actor.Pose!.left.lift;
        Play("shy"); Frame();
        if (SystemParameters.ClientAreaAnimation) Assert(peak > 100 && Abs(actor.Pose!.left.lift - peak) < 25, "interrupted hop starts at painted pose");
        Reset(); Begin("sleepy"); bed = false; began = Time - 5; Frame();
        Play("lifted"); began = Time - 1; Frame();
        Assert(actor.Pose!.lids > .9, "sleep preserved on pickup");
        Play("land"); Frame(); Assert(next.Count == 1 && actor.Pose!.lids > .9, "sleep preserved through landing");
        Reset(); var standing = PetBounds; Play("runLeft"); began = Time - 1.5; Frame();
        Assert(PetBounds == standing && actor.Pose!.turn > .99, "turn left without changing saved position"); Reset();
        EdgeChecks(write);
        OrbitChecks();
        SpeechChecks();
        Console.WriteLine("PASS mouse messages · 6 sizes × 2 directions / 4 edges / both sleep poses / preview / drag / one-way / body / pass / queue");
    }

    // A separate, opt-in test uses real HWNDs on the current monitor. It never
    // repositions the user's pointer or sends input to another application.
    public static int DesktopTest()
    {
        Testing = true;
        Root = Directory.CreateTempSubdirectory("Darling-qa-").FullName;
        Start(true);
        var occluder = new Window { Title = "Darling QA", Width = 240, Height = 302, Background = Ui.Paper, ShowActivated = false, ShowInTaskbar = false, Opacity = .02 };
        async void Check()
        {
            try
            {
                pet.Opacity = 1; pet.Left = SystemParameters.WorkArea.Left + 55; pet.Top = SystemParameters.WorkArea.Top + 60;
                occluder.Left = pet.Left; occluder.Top = pet.Top;
                occluder.Show();
                await Task.Delay(240);
                bool Above(nint a, nint b)
                {
                    for (var h = GetWindow(b, 3); h != 0; h = GetWindow(h, 3)) if (h == a) return true;
                    return false;
                }
                nint h = Handle(pet), other = Handle(occluder);
                Assert(Above(h, other) && (GetWindowLongW(h, -20) & 8) != 0, "initial pinned layer");
                for (int i = 0; i < 3; i++)
                {
                    occluder.WindowState = WindowState.Minimized; await Task.Delay(55);
                    occluder.WindowState = WindowState.Normal;
                    SetWindowPos(other, 0, 0, 0, 0, 0, 0x13);
                    await Task.Delay(90);
                    Assert(Above(h, other), "ordinary window restored over pet");
                }
                O.Topmost = false; SyncPet(); Assert((GetWindowLongW(h, -20) & 8) == 0, "unpin");
                O.Topmost = true; SyncPet();
                SetWindowPos(h, -2, 0, 0, 0, 0, 0x13); await Task.Delay(390);
                Assert(Above(h, other) && (GetWindowLongW(h, -20) & 8) != 0, "repair OS demotion");
                var centre = actor.PointToScreen(actor.HeadTransform().Transform(new Point(500, 272)));
                Assert(WindowFromPoint(new System.Drawing.Point((int)centre.X, (int)centre.Y)) == h, "actual hit window at forehead");
                occluder.WindowState = WindowState.Maximized;
                await Task.Delay(160);
                Assert(!CoversDisplay(other, System.Windows.Forms.Screen.FromHandle(other).Bounds) && Above(h, other), "maximized window retains pet");
                Main.Opacity = .95; Go("我的 02"); await Task.Delay(320);
                Assert(Above(h, Handle(Main)), "dashboard below pet");
                int confirmed = 0;
                foreach (var win in new[] { occluder, Main, occluder, Main })
                {
                    win.Activate(); await Task.Delay(230);
                    if (GetForegroundWindow() == Handle(win)) confirmed++;
                    Assert(Above(h, Handle(win)), "switching foreground retains layer");
                }
                Console.WriteLine($"Foreground switches confirmed by OS: {confirmed}/4 · DPI {VisualTreeHelper.GetDpi(actor).PixelsPerInchX:F0}");
                Assert(confirmed == 4, "Windows did not authorize every foreground switch. Repeat on an unlocked interactive desktop.");
                occluder.Close();
                Console.WriteLine("PASS HWND · overlapping window, minimize/restore × 3, pin toggle, native demotion recovery, live hit test");
                Gesture(); Assert(action == "pat", "live window sweep");
                await Task.Delay(230);
                var ticks = new List<double>();
                void Record() => ticks.Add(Time);
                actor.Painted += Record;
                await Task.Delay(1300);
                Play("sweet"); await Task.Delay(3150);
                actor.Painted -= Record;
                var gaps = ticks.Zip(ticks.Skip(1), (a, b) => (b - a) * 1000).Order().ToArray();
                Assert(gaps.Length > 0, "live drawing");
                var fps = gaps.Length / (ticks[^1] - ticks[0]);
                Console.WriteLine($"Painted {ticks.Count} frames · {fps:F1} fps · median {gaps[gaps.Length / 2]:F1} ms · p95 {gaps[(int)(gaps.Length * .95)]:F1} ms · max {gaps[^1]:F1} ms · >50ms {gaps.Count(x => x > 50)} · tier {RenderCapability.Tier >> 16}");
                Assert(fps > 40 && gaps[(int)(gaps.Length * .95)] < 40, "rendering cadence");
                Console.WriteLine("PASS live animation");
                var before = PetBounds;
                Play("runLeft");
                ticks.Clear(); actor.Painted += Record;
                await Task.Delay(1050);
                actor.Painted -= Record;
                var turn = ticks.Zip(ticks.Skip(1), (a, b) => (b - a) * 1000).Order().ToArray();
                Assert(ticks.Count > 25 && before == PetBounds && actor.Pose!.turn > .95, "live head turn and stable position");
                Console.WriteLine($"PASS turn · {ticks.Count} frames · p95 {turn[(int)(turn.Length * .95)]:F1} ms · max {turn[^1]:F1} ms");
                await CheckLiveCarry();
                await CheckPanels();
                await CheckClicks();
                Main.Hide();
                Quit();
            }
            catch (Exception e) { Console.Error.WriteLine(e); quitting = true; Application.Current.Shutdown(1); }
        }
        Main.Dispatcher.BeginInvoke(System.Windows.Threading.DispatcherPriority.ApplicationIdle, Check);
        int code = Application.Current.Run();
        if (Environment.GetCommandLineArgs().Contains("--render")) Console.WriteLine(Root);
        else RemoveTestData();
        return code;
    }
}
