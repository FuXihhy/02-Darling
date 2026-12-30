using System.Diagnostics;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Shapes;
using static System.Math;
using static Darling.Ui;

namespace Darling;

internal static partial class Hub
{
    static readonly Dictionary<string, (string Label, double Duration)> gallery = new()
    {
        ["sweet"] = ("转转糖", 3.2),
        ["wink"] = ("眨单眼", .68),
        ["tilt"] = ("侧耳听", 2.3),
        ["pout"] = ("鼓脸", 2.3),
        ["shy"] = ("脸红", 2.3),
        ["nod"] = ("点点头", 1.2),
        ["runLeft"] = ("向左跑", 4.45),
        ["run"] = ("向右跑", 4.45),
        ["sleepy"] = ("打盹", 37.4),
        ["cheer"] = ("庆祝", 1.36),
        ["music"] = ("听音乐", 6.6),
        ["stars"] = ("看流星", 5.2),
        ["hop"] = ("小跳", .95),
        ["pat"] = ("摸摸头", 1.5),
        ["taste"] = ("尝尝糖", 3.45),
        ["tiptoe"] = ("踮脚张望", 3.85),
        ["sneeze"] = ("打喷嚏", 2.65),
        ["butterfly"] = ("追蝴蝶", 5.6)
    };
    static double Duration(string key) => gallery.TryGetValue(key, out var item) ? item.Duration : key switch
    {
        "lifted" => 3600,
        "land" => .39,
        "wake" => 2.65,
        "grumpyWake" => 2.95,
        _ => 2.3
    };
    static Window pet = null!;
    static Window? bubble, badge, orbit;
    static Portrait actor = null!;
    static Portrait? preview;
    static bool visible = true, pass, dragging, bed, playlist, onlyFavorites;
    static Point? pressed, hoverOrigin;
    static Point grab;
    static double grip, trail, patSide = 1;
    static readonly Stopwatch clock = Stopwatch.StartNew();
    static double Time => clock.Elapsed.TotalSeconds;
    static double began, idleAt = 24, blinkAt = 2.7, blinkStart = -1, bubbleEnd, hoverAt, canHover;
    static bool greeted;
    static string action = "";
    static readonly Queue<string> next = new();
    static Point look;
    static Motion? leaving, lastPoseDrawn;
    static double handoffDuration;
    static string lastAuto = "";
    static TextBlock? statusText;

    public static bool PetVisible => visible && pet?.IsVisible == true;
    public static Rect PetBounds => pet == null ? new Rect(80, 80, 170, 242) : new Rect(pet.Left, pet.Top, pet.Width, pet.Height);
    static Window Overlay(UIElement child, bool active = false) => new()
    {
        Title = "02 · Darling",
        Content = child,
        AllowsTransparency = true,
        WindowStyle = WindowStyle.None,
        Background = Brushes.Transparent,
        Topmost = O.Topmost,
        ShowActivated = active,
        ShowInTaskbar = false,
        ResizeMode = ResizeMode.NoResize,
        SizeToContent = SizeToContent.WidthAndHeight
    };
    static void PreparePet()
    {
        actor = new Portrait();
        pet = Overlay(actor); pet.SizeToContent = SizeToContent.Manual;
        pet.AllowDrop = true; WireDrop(pet); HookPinch(actor);
        Position(O.Left == null || O.Top == null);
        pet.Closing += (_, e) => { if (!quitting) { e.Cancel = true; Visible(false); } };
        int clicks = 0, generation = 0;
        void Lift()
        {
            if (dragging || O.Frozen || pressed == null) return;
            dragging = true; Play("lifted");
        }
        pet.MouseLeftButtonDown += (_, e) =>
        {
            int turn = ++generation;
            InterruptPointer();
            if (orbit != null) { CloseOrbit(); return; }
            bubble?.Hide();
            clicks = e.ClickCount;
            pressed = PhysicalPointer(); grab = e.GetPosition(actor);
            grip = actor.Landmark(grab).Y;
            pet.CaptureMouse(); e.Handled = true;
            if (clicks != 2) Later(290, () => { if (turn == generation && pet.IsMouseCaptured && pressed != null) Lift(); });
        };
        pet.MouseMove += (_, e) =>
        {
            if (pressed == null || O.Frozen || e.LeftButton != MouseButtonState.Pressed) return;
            var physical = PhysicalPointer();
            var target = System.Windows.Forms.Screen.FromPoint(new System.Drawing.Point((int)physical.X, (int)physical.Y));
            var factor = Dpi(target);
            var p = new Point(physical.X / factor, physical.Y / factor); var delta = (physical - pressed.Value) / factor;
            if (!dragging && delta.Length < 3) return;
            Lift();
            MoveToMonitor(target); O.Monitor = target.DeviceName;
            var work = Work(target);
            var edge = PeekTarget(new Rect(p.X - grab.X, p.Y - grab.Y, pet.Width, pet.Height), work, delta, O.Edge);
            if (edge != O.Edge)
            {
                O.Edge = edge; SizePet(); grab = new Point(pet.Width * .5, pet.Height * (edge == "" ? .32 : .5));
                pressed = physical;
            }
            var left = p.X - grab.X; var top = p.Y - grab.Y;
            trail = Clamp((left - pet.Left) / 30, -1, 1);
            Place(left, top, work);
            if (badge?.IsVisible == true) Anchor(badge);
            Connect.FollowPet();
        };
        void Release(Point? up)
        {
            if (pressed == null) return;
            int turn = ++generation;
            pressed = null; InterruptPointer();
            if (dragging)
            {
                dragging = false; trail = 0; O.Left = pet.Left; O.Top = pet.Top; SaveOptions(); Play("land");
                return;
            }
            if (!up.HasValue) return;
            if (clicks == 2) { Planner.Sticky(); return; }
            string key = TapAction(up.Value, clicks, Time);
            double since = began;
            Later(System.Windows.Forms.SystemInformation.DoubleClickTime, () =>
            {
                if (turn == generation && began == since && pet.IsVisible && orbit == null && !pass && !Presenting)
                    Play(key);
            });
        }
        pet.MouseLeftButtonUp += (_, e) => { Release(e.GetPosition(actor)); pet.ReleaseMouseCapture(); };
        pet.LostMouseCapture += (_, _) => Release(null);
        pet.MouseRightButtonDown += (_, e) =>
        {
            ++generation; Release(null); pet.ReleaseMouseCapture();
            e.Handled = true; if (orbit != null) CloseOrbit(); else OpenOrbit();
        };
        pet.PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) CloseOrbit(); };
        pet.MouseLeave += (_, _) => { hoverOrigin = null; greeted = false; direct.Clear(); };
        pet.SourceInitialized += (_, _) =>
        {
            PassMouse(pet, pass);
            HwndSource.FromHwnd(new WindowInteropHelper(pet).Handle)?.AddHook(OnPetMessage);
        };
        pet.IsVisibleChanged += (_, _) => { if (!pet.IsVisible) InterruptPointer(); };
        pet.Loaded += (_, _) => Position(false);
        actor.Pose = new Motion("", 0, 1, 0, default, 0, 0, false, 1, 0, 0);
    }
    static double lastTap = double.NegativeInfinity;
    static string TapAction(Point point, int clicks, double time)
    {
        bool pout = clicks > 2 || time - lastTap < 1.3;
        lastTap = time;
        if (pout) return "pout";
        var q = actor.Landmark(point);
        if (actor.Edge == "" && actor.Pose is { bed: <= 0 } pose && (actor.StagePoint(point) - actor.CandyPoint(pose)).Length < 75) return "sweet";
        return q.Y < 345 ? "shy" : q.Y < 588 ? "wink" : new[] { "tilt", "hop", "nod", "shy" }[Random.Shared.Next(4)];
    }
    static string PeekTarget(Rect frame, Rect work, Vector delta, string edge)
    {
        if (!O.Peek) return "";
        if (edge != "")
        {
            double inward = edge switch { "left" => delta.X, "right" => -delta.X, "top" => delta.Y, _ => -delta.Y };
            return inward > 18 ? "" : edge;
        }
        double gap = double.PositiveInfinity, speed = 0;
        void Check(string side, double dist, double outward)
        {
            dist = Max(0, dist);
            if (dist > 8 || outward <= 3 || dist > gap || dist == gap && outward <= speed) return;
            gap = dist; speed = outward; edge = side;
        }
        Check("left", frame.Left - work.Left, -delta.X); Check("right", work.Right - frame.Right, delta.X);
        Check("top", frame.Top - work.Top, -delta.Y); Check("bottom", work.Bottom - frame.Bottom, delta.Y);
        return edge;
    }
    static void WireDrop(FrameworkElement area)
    {
        area.AllowDrop = true;
        area.DragOver += (_, e) => { e.Effects = Presenting ? DragDropEffects.None : DragDropEffects.Copy; e.Handled = true; };
        area.Drop += (_, e) =>
        {
            if (Presenting) return;
            Cargo.Drop(e.Data); e.Effects = DragDropEffects.Copy; e.Handled = true; Cargo.Show();
        };
    }
    static void SizePet()
    {
        actor.Edge = O.Edge;
        bool full = O.Edge == "", side = O.Edge is "left" or "right";
        pet.Width = O.Height * (full ? 1220 : side ? 700 : 1030) / 1435d;
        pet.Height = O.Height * (full ? 1710 : side ? 1030 : 700) / 1435d;
    }
    static void Place(double x, double y, Rect a)
    {
        double right = Max(a.Left, a.Right - pet.Width), bottom = Max(a.Top, a.Bottom - pet.Height);
        x = Clamp(x, a.Left, right); y = Clamp(y, a.Top, bottom);
        if (O.Edge == "left" || O.Snap && x - a.Left < 10) x = a.Left;
        if (O.Edge == "right" || O.Snap && right - x < 10) x = right;
        if (O.Edge == "top" || O.Snap && y - a.Top < 10) y = a.Top;
        if (O.Edge == "bottom" || O.Snap && bottom - y < 10) y = bottom;
        pet.Left = x; pet.Top = y;
    }
    static void Position(bool reset)
    {
        if (reset) O.Edge = "";
        SizePet();
        var target = reset ? System.Windows.Forms.Screen.PrimaryScreen! : System.Windows.Forms.Screen.AllScreens.FirstOrDefault(s => s.DeviceName == O.Monitor) ?? System.Windows.Forms.Screen.PrimaryScreen!;
        var work = Work(target);
        O.Monitor = target.DeviceName;
        MoveToMonitor(target);
        Place(reset ? work.Right - pet.Width - 40 : O.Left ?? work.Left, reset ? work.Bottom - pet.Height - 24 : O.Top ?? work.Top, work);
        O.Left = pet.Left; O.Top = pet.Top;
    }
    static void Resize(double height)
    {
        var old = PetBounds;
        var work = WorkArea(old);
        O.Height = (int)Clamp(Round(height), 120, 520); SizePet();
        Place(old.Left + (old.Width - pet.Width) * .5, old.Bottom - pet.Height, work);
        O.Left = pet.Left; O.Top = pet.Top; SaveOptions(); Connect.FollowPet();
        UpdateSize();
        if (heightSlider != null && heightSlider.Value != O.Height) heightSlider.Value = O.Height;
    }
    static void FindPet()
    {
        EndFlight(); pass = false; PassMouse(pet, false); visible = true;
        Position(true); SaveOptions();
        if (Presenting) Present(false); else { SyncPet(); Navigate("我的 02"); }
    }
    static void Visible(bool show)
    {
        if (show == visible) return;
        visible = show; CloseOrbit(); Play("");
        if (!show) { hiddenAt = DateTime.UtcNow; Connect.CloseChat(); }
        if (!Testing && SystemParameters.ClientAreaAnimation && !Presenting && !Fullscreen() && (show || pet.IsVisible || ship != null)) Fly(show);
        else { EndFlight(); SyncPet(); if (show) Speak("recall"); }
        if (current == "我的 02") Navigate(current);
    }
    static void SyncPet()
    {
        if (pet == null) return;
        if (ship != null) { if (Presenting || Fullscreen()) EndFlight(); else return; }
        if (Presenting || Fullscreen())
        {
            pet.Hide(); bubble?.Hide(); badge?.Hide(); CloseOrbit(); return;
        }
        if (visible)
        {
            if (!pet.IsVisible) { pet.Show(); lastForeground = 0; }
            MaintainLevel();
            if (!Testing && restTimer?.IsEnabled != true) StartAnimation();
            FollowDesktop(pet);
        }
        else { pet.Hide(); bubble?.Hide(); CloseOrbit(); }
        FollowDesktopIfShown(Cargo.Popup);
        if (bubble?.IsVisible == true) { FollowDesktop(bubble); return; }
        var text = Connect.Badge;
        if (text == null) { badge?.Hide(); return; }
        if (badge == null)
        {
            var b = Link("", Connect.ToggleFloat);
            badge = Overlay(b); badge.Closing += (_, e) => { if (!quitting) { e.Cancel = true; badge.Hide(); } };
        }
        Anchor(badge);
    }
    static void FollowDesktopIfShown(Window? w) { if (w?.IsVisible == true) FollowDesktop(w); }
    static void Anchor(Window w)
    {
        if (w == badge)
        {
            var button = (Button)w.Content;
            string key = Connect.ThoughtKey;
            if (button.Tag as string != key) { button.Content = Connect.Thought(); button.Tag = key; }
            var bounds = Connect.ThoughtBounds();
            w.Left = bounds.Left; w.Top = bounds.Top;
            if (!w.IsVisible) w.Show();
            SetLevel(w, O.Topmost); FollowDesktop(w); PassMouse(w, pass);
            return;
        }
        var box = PetBounds; var area = WorkArea(box);
        var item = (FrameworkElement)w.Content;
        item.Measure(new Size(330, 350)); var size = item.DesiredSize;
        w.Left = Clamp(box.Left + (box.Width - size.Width) / 2, area.Left, Max(area.Left, area.Right - size.Width));
        double y = box.Top + box.Height * (O.Edge == "" ? .105 : 0) - size.Height - 5;
        w.Top = y >= area.Top ? y : Min(area.Bottom - size.Height, box.Bottom + 4);
        if (!w.IsVisible) w.Show();
        SetLevel(w, O.Topmost);
        FollowDesktop(w); PassMouse(w, pass);
    }
    public static void Say(string message) => Say(message, null);
    static void Say(string message, Action? link)
    {
        if (Testing || Presenting || !visible || pet?.IsVisible != true) return;
        badge?.Hide(); bubble?.Close();
        var card = Speech(message, link != null); card.Cursor = Cursors.Hand;
        var w = Overlay(card); bubble = w;
        card.MouseLeftButtonDown += (_, _) => { w.Hide(); link?.Invoke(); };
        bubbleEnd = Time + 5; Anchor(w);
    }
    static void CloseOrbit() { var w = orbit; orbit = null; if (w != null) { w.ReleaseMouseCapture(); w.Close(); } }
    static void Interact() { if (ChatEnabled) Connect.Chat(); else Speak(null); }
    static bool lastGrumpy, wakeOnLanding;
    static string Wake()
    {
        lastGrumpy = !lastGrumpy && Random.Shared.Next(4) == 0;
        return lastGrumpy ? "grumpyWake" : "wake";
    }
    static void StartNext()
    {
        if (Waking) return;
        Begin(Asleep ? Wake() : next.Dequeue());
    }
    static void Play(string key, bool auto = false, double? touch = null)
    {
        bool urgent = Asleep && key is "ask" or "upset";
        if (auto && (playlist || (action != "" && !urgent) || O.Pace != 2 || Presenting || !visible || !SystemParameters.ClientAreaAnimation || Sound.Focusing)) return;
        next.Clear(); playlist = false;
        if (key == "lifted") { wakeOnLanding = Asleep || wakeOnLanding && action == "lifted"; Begin(key); return; }
        if (key == "land" && wakeOnLanding) next.Enqueue(Wake());
        wakeOnLanding = false;
        if (key is "" or "land") { Begin(key); return; }
        if (Asleep && key == "sleepy") { began = Time - 2.6; return; }
        if (key == "pat") patSide = touch < 520 ? -1 : 1;
        next.Enqueue(key); StartNext();
    }
    static void Begin(string key)
    {
        double now = Time;
        bool changing = leaving != null || action != "" && began + Duration(action) - now > .025;
        leaving = changing && O.Edge == "" && SystemParameters.ClientAreaAnimation && lastPoseDrawn != null &&
            now - lastPoseDrawn.clock < .2 ? lastPoseDrawn : null;
        if (leaving != null) handoffDuration = key is "land" or "lifted" ? .185 : leaving.ReleaseTime;
        if (action is "sleepy" or "wake" or "grumpyWake")
        {
            blinkStart = now - 1;
            blinkAt = now + 1.6 + Random.Shared.NextDouble() * 1.5;
        }
        action = key; began = now;
        if (key != "" && (subscribed || restTimer != null)) StartAnimation();
        if (key == "sleepy") bed = Random.Shared.Next(3) != 0;
        else if (key is not ("wake" or "grumpyWake")) bed = false;
        idleAt = began + Duration(key) + O.Idle * (.8 + .65 * Random.Shared.NextDouble());
        UpdateGallery();
    }
    static bool subscribed;
    static System.Windows.Threading.DispatcherTimer? restTimer;
    static TimeSpan renderedAt;
    static double lastPose, lastGaze, nextFrame;
    static bool wasBlinking;
    static void StartAnimation()
    {
        if (subscribed || quitting) return;
        restTimer?.Stop();
        subscribed = true; nextFrame = 0;
        CompositionTarget.Rendering += Render;
    }
    static void StopAnimation()
    {
        restTimer?.Stop();
        if (!subscribed) return;
        subscribed = false;
        CompositionTarget.Rendering -= Render;
    }
    static void Render(object? sender, EventArgs e)
    {
        var elapsed = ((RenderingEventArgs)e).RenderingTime;
        if (elapsed == renderedAt || quitting) return;
        renderedAt = elapsed;
        // Let the compositor pace short gestures and running. Bound the
        // cost of naps, extended drags and full-screen travel separately.
        // Align the next deadline with the clock instead of accumulating
        // dispatcher and drawing costs in every frame.
        double now = elapsed.TotalSeconds;
        if (now + .001 < nextFrame) return;
        double step = ship != null ? 1d / 60 : Asleep ? 1d / 24 : dragging || action == "" ? 1d / 90 : 0;
        nextFrame = step == 0 ? now : Max(nextFrame + step, now + .003);
        Frame();
    }
    static void Frame()
    {
        double now = Time;
        if (ship != null) { StepFlight(); return; }
        if (bubble?.IsVisible == true && now >= bubbleEnd) bubble.Hide();
        bool desktop = pet.IsVisible, home = preview?.IsVisible == true && Main.WindowState != WindowState.Minimized;
        if (!desktop && !home) { StopAnimation(); return; }
        bool tracking = false;
        if (desktop)
        {
            var cursor = pet.PointFromScreen(PhysicalPointer());
            SampleHover(cursor, now);
            var offset = cursor - new Point(pet.Width * .5, pet.Height * .37);
            var unit = offset / Max(95, offset.Length);
            var desired = (!Testing || subscribed || restTimer != null) && O.Track && O.Pace != 0 && !Sound.Focusing && !dragging && !Asleep ? new Point(unit.X, unit.Y) : new Point();
            tracking = (desired - look).LengthSquared > .0003;
            if (tracking) look += (desired - look) * (1 - Exp(-15 * Clamp(now - lastGaze, .001, .18)));
            lastGaze = now;
        }
        if (action != "" && now - began >= Duration(action))
        {
            bool woke = action is "wake" or "grumpyWake" or "sleepy";
            if (next.Count == 0) { playlist = false; Begin(""); if (woke && O.Mode != 0 && O.Proactive) Speak("wake"); } else Begin(next.Dequeue());
        }
        if (action == "" && now > idleAt && O.Edge == "" && visible && !Presenting && !dragging && orbit == null)
        {
            string[] idle = ["wink", "tilt", "shy", "nod", "sweet", "sleepy", "pout", "taste", "tiptoe", "butterfly"];
            string[] favored = now - lastVisit < 150 ? (visitCount > 1 && now - lastVisit < 75 ? ["pout", "shy", "taste"] : ["wink", "sweet", "taste"])
                : DateTime.Now.Hour is >= 6 and < 23 ? ["tilt", "tiptoe", "butterfly"] : ["nod", "sleepy", "shy"];
            var choices = idle.Concat(favored).Where(k => k != lastAuto).ToArray();
            lastAuto = choices[Random.Shared.Next(choices.Length)];
            idleAt = now + O.Idle;
            Play(lastAuto, true);
        }
        if (now >= blinkAt)
        {
            if (action is "wink" or "pat" or "shy" or "cheer" or "upset" or "sleepy" or "wake" or "grumpyWake" or "sneeze" or "taste")
                blinkAt = began + Duration(action) + .7 + .6 * Random.Shared.NextDouble();
            else { blinkStart = now; blinkAt = now + 2.9 + Random.Shared.NextDouble() * 3.9; }
        }
        var blink = O.Pace != 0 && action != "wink" ? Motion.Blink(now - blinkStart) : 0;
        // Skip expensive redraws only for an idle, unchanged portrait. Never
        // leave an eyelid or the final frame of an action frozen on screen.
        if (subscribed || restTimer?.IsEnabled == true)
        {
            // Breathing and cursor sampling don't keep the compositor awake
            // at the monitor refresh rate. Resume before the next blink.
            if (action != "" || leaving != null || tracking || blink > 0 || now >= blinkAt - .09)
                StartAnimation();
            else if (subscribed)
            {
                StopAnimation();
                restTimer ??= Every(33, Frame); restTimer.Start();
            }
        }
        if ((subscribed || restTimer?.IsEnabled == true) && action == "" && leaving == null && !tracking && blink == 0 && !wasBlinking && lastPose >= began &&
            now - lastPose < (O.Pace == 0 || !O.Breathing ? .25 : .065)) return;
        wasBlinking = blink > 0; lastPose = now;
        double duration = Duration(action), phase = Clamp((now - began) / duration, 0, 1);
        double breath = O.Breathing && O.Pace != 0 ? 6.5 + 6.5 * Sin(now * 1.8) : 0;
        var pose = new Motion(action, phase, duration, now, look, blink, breath, bed, patSide, grip, trail);
        if (action == "lifted" && wakeOnLanding || action == "land" && next.TryPeek(out var after) && after is "wake" or "grumpyWake")
        {
            var rest = new Motion("sleepy", 2.6 / 37.4, 37.4, now, look, 0, breath, false, patSide, grip, trail);
            rest.left = pose.left; rest.right = pose.right; rest.hipsY += pose.hipsY; pose = rest;
        }
        if (leaving != null)
        {
            if (now - began < handoffDuration) pose.Blend(leaving, 1 - Motion.Smooth((now - began) / handoffDuration));
            else leaving = null;
        }
        lastPoseDrawn = pose;
        pose.music = Max(pose.music, AccessoryArt.AudioMix(Sound.Playing, pose.clock));
        void Display(Portrait p) { p.Action = action; p.PatSide = patSide; p.Phase = phase; p.Pose = pose; p.InvalidateVisual(); }
        if (desktop) Display(actor);
        if (home)
        {
            Display(preview!);
            if (cells.TryGetValue(action, out var playing)) ((ScaleTransform)playing.line.RenderTransform).ScaleX = phase;
            string label = gallery.TryGetValue(action, out var active) ? active.Label : action switch
            {
                "wake" => "睡醒了",
                "grumpyWake" => "起床气",
                "lifted" => "拎起",
                "land" => "落地",
                "busy" => "思考",
                "ask" => "等你确认",
                "upset" => "受挫",
                _ => Sound.Focusing ? "专注中" : Sound.Playing ? "听音乐" : O.Pace switch { 0 => "静态待机", 1 => "安静待机", _ => "自然待机" }
            };
            if (statusText != null && statusText.Text != label) statusText.Text = label;
        }

    }
}
