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
    static double began, idleAt = 24, blinkAt = 2.7, blinkStart = -1, bubbleEnd, hoverAt, canHover, strokeTime;
    static double strokeStart, far;
    static int strokeDirection;
    static bool greeted;
    static string action = "";
    static readonly Queue<string> next = new();
    static Point look;
    static double runOrigin, runOffset;
    static Rect runArea;
    static TextBlock? statusText;
    static ProgressBar? progress;
    static readonly Dictionary<string, Button> moves = new();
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
        pet.MouseLeftButtonDown += (_, e) =>
        {
            if (orbit != null) { CloseOrbit(); return; }
            if (e.ClickCount == 2) { pressed = null; pet.ReleaseMouseCapture(); Planner.Sticky(); e.Handled = true; return; }
            if (O.Frozen) return;
            bubble?.Hide();
            pressed = PhysicalPointer(); grab = e.GetPosition(pet); grip = grab.Y * 1710 / pet.Height - 215;
            pet.CaptureMouse(); e.Handled = true;
        };
        pet.MouseMove += (_, e) =>
        {
            if (pressed == null || e.LeftButton != MouseButtonState.Pressed) return;
            var physical = PhysicalPointer();
            var target = System.Windows.Forms.Screen.FromPoint(new System.Drawing.Point((int)physical.X, (int)physical.Y));
            var factor = Dpi(target);
            var p = new Point(physical.X / factor, physical.Y / factor); var delta = (physical - pressed.Value) / factor;
            if (!dragging && delta.Length < 5) return;
            if (!dragging) { dragging = true; Play("lifted"); }
            MoveToMonitor(target); O.Monitor = target.DeviceName;
            var work = Work(target);
            var edge = O.Edge;
            if (edge != "")
            {
                double inward = edge switch { "left" => delta.X, "right" => -delta.X, "top" => delta.Y, _ => -delta.Y };
                if (inward > 18) edge = "";
            }
            else if (O.Peek)
            {
                if (p.X - work.Left < 9 && delta.X < -3) edge = "left";
                else if (work.Right - p.X < 9 && delta.X > 3) edge = "right";
                else if (p.Y - work.Top < 9 && delta.Y < -3) edge = "top";
                else if (work.Bottom - p.Y < 9 && delta.Y > 3) edge = "bottom";
            }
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
        void Release()
        {
            pressed = null; if (!dragging) return;
            dragging = false; trail = 0; O.Left = pet.Left; O.Top = pet.Top; SaveOptions(); Play("land");
        }
        pet.MouseLeftButtonUp += (_, _) => { Release(); pet.ReleaseMouseCapture(); };
        pet.LostMouseCapture += (_, _) => Release();
        pet.MouseRightButtonDown += (_, e) => { e.Handled = true; if (orbit != null) CloseOrbit(); else OpenOrbit(); };
        pet.PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) CloseOrbit(); };
        pet.MouseLeave += (_, _) => { hoverOrigin = null; greeted = false; strokeTime = -1; };
        pet.SourceInitialized += (_, _) => PassMouse(pet, pass);
        pet.Loaded += (_, _) => Position(false);
        actor.Pose = new Motion("", 0, 1, 0, default, 0, 0, false, 1, 0, 0);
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
        O.Height = (int)Clamp(Round(height), 120, 520); SizePet();
        Place(old.Left + (old.Width - pet.Width) * .5, old.Bottom - pet.Height, WorkArea(old));
        O.Left = pet.Left; O.Top = pet.Top; SaveOptions(); Connect.FollowPet();
        if (heightLabel != null) heightLabel.Text = O.Height + " px";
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
        if (!Testing && frames != null && SystemParameters.ClientAreaAnimation && !Presenting && !Fullscreen() && (show || pet.IsVisible || ship != null)) Fly(show);
        else { EndFlight(); SyncPet(); if (show) Speak("recall"); }
        if (current == "我的 02") Navigate(current);
    }
    static void SyncPet()
    {
        if (pet == null) return;
        if (ship != null) { if (Presenting || Fullscreen()) EndFlight(); else return; }
        if (!visible || Presenting || Fullscreen())
        {
            pet.Hide(); bubble?.Hide(); badge?.Hide(); CloseOrbit(); return;
        }
        pet.Topmost = O.Topmost;
        if (!pet.IsVisible) pet.Show();
        FollowDesktop(pet); FollowDesktopIfShown(Cargo.Popup);
        if (bubble?.IsVisible == true) { FollowDesktop(bubble); return; }
        var text = Connect.Badge;
        if (text == null) { badge?.Hide(); return; }
        if (badge == null)
        {
            var b = Btn("", Connect.ToggleFloat); b.FontWeight = FontWeights.Bold; b.Background = Brushes.White;
            badge = Overlay(b); badge.Closing += (_, e) => { if (!quitting) { e.Cancel = true; badge.Hide(); } };
        }
        var button = (Button)badge.Content; button.Content = text;
        button.Foreground = text.IndexOfAny(['?', '!']) >= 0 ? Brush("#AD5D12") : Brush("#278060");
        Anchor(badge);
    }
    static void FollowDesktopIfShown(Window? w) { if (w?.IsVisible == true) FollowDesktop(w); }
    static void Anchor(Window w)
    {
        var box = PetBounds; var area = WorkArea(box);
        var item = (FrameworkElement)w.Content;
        item.Measure(new Size(330, 350)); var size = item.DesiredSize;
        w.Left = Clamp(box.Left + (box.Width - size.Width) / 2, area.Left, Max(area.Left, area.Right - size.Width));
        double y = box.Top + box.Height * (O.Edge == "" ? .105 : 0) - size.Height - 5;
        w.Top = y >= area.Top ? y : Min(area.Bottom - size.Height, box.Bottom + 4);
        w.Topmost = O.Topmost;
        if (!w.IsVisible) w.Show();
        FollowDesktop(w); PassMouse(w, pass);
    }
    public static void Say(string message) => Say(message, null);
    static void Say(string message, Action? link)
    {
        if (Testing || Presenting || !visible || pet?.IsVisible != true) return;
        badge?.Hide(); bubble?.Close();
        var text = Text(message, 14, Ink, true); text.MaxWidth = 246;
        var card = Card(text, 12); card.CornerRadius = new CornerRadius(17); card.Cursor = Cursors.Hand;
        var w = Overlay(card); bubble = w;
        card.MouseLeftButtonDown += (_, _) => { w.Hide(); link?.Invoke(); };
        bubbleEnd = Time + 5; Anchor(w);
    }
    static void OpenOrbit()
    {
        bubble?.Hide(); var pointer = CursorPoint(); var work = WorkArea(PetBounds);
        double d = Max(52, 82 * O.Orbit), r = d * 1.28, size = (r + d * .5 + 6) * 2;
        var canvas = new Canvas { Width = size, Height = size, Background = Brushes.Transparent };
        var win = Overlay(canvas, true); orbit = win; win.Topmost = true;
        win.Left = Clamp(pointer.X - size / 2, work.Left, Max(work.Left, work.Right - size));
        win.Top = Clamp(pointer.Y - size / 2, work.Top, Max(work.Top, work.Bottom - size));
        var ring = new Ellipse { Width = 2 * r, Height = 2 * r, Stroke = Brush("#B4FFE8E9"), StrokeThickness = 3 };
        Canvas.SetLeft(ring, size / 2 - r); Canvas.SetTop(ring, size / 2 - r); canvas.Children.Add(ring);
        var choices = new (string label, string glyph, Action click)[]{
            ("互动","♥",Interact),("工作台","⌂",()=>Go("我的 02")),("隐藏02","☾",()=>Visible(false))};
        var areas = new List<(Point center, Border cell)>();
        for (int i = 0; i < 3; i++)
        {
            var choice = choices[i]; double a = -PI / 2 + i * PI * 2 / 3;
            var center = new Point(size / 2 + r * Cos(a), size / 2 + r * Sin(a));
            var column = Col(Text(choice.glyph, Max(17, 25 * O.Orbit), Red, true), Text(choice.label, Max(11, 14 * O.Orbit), Ink, true));
            foreach (FrameworkElement t in column.Children) t.HorizontalAlignment = HorizontalAlignment.Center;
            column.VerticalAlignment = VerticalAlignment.Center;
            var cell = new Border { Child = column, Width = d, Height = d, Background = Brushes.White, CornerRadius = new CornerRadius(d / 2), BorderBrush = Pale, BorderThickness = new Thickness(2), Cursor = Cursors.Hand };
            Canvas.SetLeft(cell, center.X - d / 2); Canvas.SetTop(cell, center.Y - d / 2); canvas.Children.Add(cell);
            areas.Add((center, cell));
        }
        int At(Point p) => areas.FindIndex(c => (p - c.center).Length <= d * .56);
        void Select(Point p) { int i = At(p); CloseOrbit(); if (i >= 0) choices[i].click(); }
        win.PreviewMouseMove += (_, e) => { int k = At(e.GetPosition(win)); for (int i = 0; i < 3; i++) areas[i].cell.Background = k == i ? Pale : Brushes.White; };
        win.PreviewMouseDown += (_, e) => { e.Handled = true; if (e.ChangedButton == MouseButton.Left) Select(e.GetPosition(win)); else CloseOrbit(); };
        win.PreviewMouseRightButtonUp += (_, e) => { e.Handled = true; if ((CursorPoint() - pointer).Length > 10) Select(e.GetPosition(win)); };
        win.KeyDown += (_, e) => { if (e.Key == Key.Escape) CloseOrbit(); };
        win.Deactivated += (_, _) => { if (orbit == win) CloseOrbit(); };
        win.Closed += (_, _) => { if (orbit == win) orbit = null; };
        win.Show(); win.Activate(); win.CaptureMouse();
    }
    static void CloseOrbit() { var w = orbit; orbit = null; if (w != null) { w.ReleaseMouseCapture(); w.Close(); } }
    static void Interact() { if (ChatEnabled) Connect.Chat(); else Speak(null); }
    static void Play(string key, bool auto = false)
    {
        bool urgent = action == "sleepy" && key is "ask" or "upset";
        if (auto && (playlist || (action != "" && !urgent) || O.Pace != 2 || Presenting || !visible || !SystemParameters.ClientAreaAnimation || Sound.Focusing)) return;
        next.Clear(); playlist = false;
        if (action == "sleepy" && Time - began is >= 2.6 and < 34.1 && key is not ("sleepy" or "lifted" or ""))
        {
            if (key != "pat") next.Enqueue(key);
            key = Random.Shared.Next(4) == 0 ? "grumpyWake" : "wake";
        }
        Begin(key);
    }
    static void Begin(string key)
    {
        action = key; began = Time;
        if (key == "sleepy") bed = Random.Shared.Next(3) != 0;
        else if (key is not ("wake" or "grumpyWake")) bed = false;
        if (key is "run" or "runLeft" && O.Edge == "" && pet != null)
        {
            runOrigin = pet.Left; runArea = WorkArea(PetBounds);
            runOffset = (key == "run" ? 1 : -1) * O.Height * 1.75;
        }
        else runOffset = 0;
        idleAt = began + Duration(key) + O.Idle * (.8 + .65 * Random.Shared.NextDouble());
        foreach (var (name, b) in moves) b.Background = name == key ? Pale : Brushes.Transparent;
        if (playButton != null) playButton.Content = playlist ? "结束连播" : "▶  连播";
    }
    static void SampleHead(Point point, double now)
    {
        var x = point.X / pet.Width * 1220 - 100; var y = point.Y / pet.Height * 1710 - 215;
        if (!actor.IsMouseOver || pressed != null || orbit != null || pass || O.Edge == "" && (x < 190 || x > 822 || y < 13 || y > 510))
        {
            hoverOrigin = null; greeted = false; strokeTime = -1; return;
        }
        if (hoverOrigin == null || (point - hoverOrigin.Value).Length >= 6) { hoverOrigin = point; hoverAt = now; }
        if (!greeted && now - hoverAt >= .78 && now > canHover && O.Hover && action != "sleepy" && !playlist)
        {
            greeted = true; canHover = now + 5; Speak("hello");
        }
        double distance = Max(18, O.Height * .18);
        if (now - strokeTime > .75) { strokeStart = far = point.X; strokeDirection = 0; }
        double change = point.X - far;
        if (Abs(change) >= 1 || strokeDirection == 0) strokeTime = now;
        if (strokeDirection == 0 && Abs(change) >= distance * .25) { strokeDirection = Sign(change); far = point.X; }
        else if (change * strokeDirection > 0) far = point.X;
        else if (strokeDirection != 0 && Abs(change) >= distance * .22 && Abs(far - strokeStart) + Abs(change) >= distance)
        {
            strokeTime = -1; canHover = now + 5; patSide = x < 520 ? -1 : 1; Play("pat");
            if (O.Mode != 0) Speak("petting", false);
        }
    }
    static void Frame()
    {
        double now = Time;
        if (ship != null) { StepFlight(); return; }
        if (bubble?.IsVisible == true && now >= bubbleEnd) bubble.Hide();
        bool desktop = pet.IsVisible, home = preview?.IsVisible == true && Main.WindowState != WindowState.Minimized;
        if (!desktop && !home) { if (frames != null) frames.Interval = TimeSpan.FromMilliseconds(250); return; }
        if (desktop)
        {
            var cursor = Mouse.GetPosition(pet);
            SampleHead(cursor, now);
            var desired = O.Track && O.Pace != 0 ? new Point(Clamp((cursor.X - pet.Width * .5) / 280, -1, 1), Clamp((cursor.Y - pet.Height * .35) / 220, -1, 1)) : new Point();
            look += (desired - look) * .18;
        }
        if (action != "" && now - began >= Duration(action))
        {
            bool woke = action is "wake" or "grumpyWake" or "sleepy";
            if (next.Count == 0) { playlist = false; Begin(""); if (woke && O.Mode != 0 && O.Proactive) Speak("wake"); } else Begin(next.Dequeue());
        }
        if (action == "" && now > idleAt && O.Pace == 2 && SystemParameters.ClientAreaAnimation && !Sound.Focusing && !dragging)
        {
            string[] idle = { "wink", "nod", "tilt", "sweet", "taste", "tiptoe", "shy", "butterfly", "stars", "sneeze", "sleepy" };
            Begin(idle[Random.Shared.Next(idle.Length)]);
        }
        if (now >= blinkAt) { blinkStart = now; blinkAt = now + 2.9 + Random.Shared.NextDouble() * 3.9; }
        var blink = O.Pace != 0 && action == "" ? Motion.Blink(now - blinkStart) : 0;
        double duration = Duration(action), phase = Clamp((now - began) / duration, 0, 1);
        if (runOffset != 0 && !O.Frozen && desktop)
        {
            Place(runOrigin + runOffset * Motion.Smooth((phase - .1) / .8), pet.Top, runArea);
            O.Left = pet.Left; Connect.FollowPet();
        }
        var pose = new Motion(action, phase, duration, now, look, blink, O.Breathing && O.Pace != 0 ? 6.5 + 6.5 * Sin(now * 1.8) : 0, bed, patSide, grip, trail);
        if (Sound.Playing) pose.music = 1;
        void Display(Portrait p) { p.Action = action; p.Phase = phase; p.Pose = pose; p.InvalidateVisual(); }
        if (desktop) Display(actor);
        if (home)
        {
            Display(preview!);
            if (progress != null) progress.Value = action == "" ? 0 : phase;
            if (statusText != null) statusText.Text = gallery.TryGetValue(action, out var active) ? active.Label : Sound.Focusing ? "专注中" : Sound.Playing ? "听音乐" : new[] { "静态", "安静待机", "自然待机" }[O.Pace];
        }
        if (frames != null) frames.Interval = TimeSpan.FromMilliseconds(action != "" || now - blinkStart < .3 || pet.IsMouseOver ? 33 : O.Pace == 0 ? 200 : 70);
    }
}
