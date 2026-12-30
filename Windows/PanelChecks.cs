using System.Windows.Controls.Primitives;
using System.Diagnostics;
using System.Windows.Interop;
using System.Windows.Media.Imaging;
using static System.Math;
namespace Darling;

internal static partial class Hub
{
    internal static async Task UntilPanel(Func<bool> condition, string name)
    {
        var t = Stopwatch.StartNew();
        while (!condition() && t.ElapsedMilliseconds < 2000) await Task.Delay(8);
        Assert(condition(), name);
    }
    internal static void PanelReport(string panel, List<double> times)
    {
        var gaps = times.Zip(times.Skip(1), (a, b) => (b - a) * 1000).Where(x => x > .25).Order().ToArray();
        Assert(gaps.Length >= 5, panel + " has too few samples");
        double p95 = gaps[(int)(gaps.Length * .95)];
        Assert(p95 < 39 && gaps[^1] < 75, $"{panel} pacing p95 {p95:F1}, max {gaps[^1]:F1}");
        Console.WriteLine($"PASS {panel} · {times.Count} samples · median {gaps[gaps.Length / 2]:F1} ms · p95 {p95:F1} ms · max {gaps[^1]:F1} ms");
    }
    static async Task CheckPanels()
    {
        if (!SystemParameters.ClientAreaAnimation) { Console.WriteLine("SKIP animated panel checks · OS animations off"); return; }
        panelProbe = true;
        try
        {
            async Task RoundTrip(string name, PanelAnimator clock, Action open, Action close, Func<bool> visible)
            {
                var stamps = new List<double>();
                bool rising = true;
                double last = 0;
                void OnFrame(double t)
                {
                    Assert(rising ? t >= last : t <= last, name + " direction");
                    stamps.Add(Time);
                    last = t;
                }
                clock.Updated += OnFrame;
                try
                {
                    open();
                    await UntilPanel(() => !clock.Running, name + " opening");
                    Assert(visible() && clock.Position == 1, name + " visible");
                    PanelReport(name + " opening", stamps); stamps.Clear();
                    rising = false; close();
                    await UntilPanel(() => !clock.Running, name + " closing");
                    Assert(!visible() && clock.Position == 0, name + " hidden");
                    PanelReport(name + " closing", stamps); stamps.Clear();
                    rising = true; open();
                    await UntilPanel(() => clock.Position >= .35, name + " partial");
                    double before = clock.Position;
                    rising = false; close();
                    Assert(before < 1 && clock.Position == before, name + " reverses from current frame");
                    await UntilPanel(() => clock.Position < before, name + " first reversal");
                    double mid = clock.Position;
                    rising = true; open();
                    Assert(mid > 0 && clock.Position == mid, name + " reverses again");
                    await UntilPanel(() => !clock.Running, name + " finish");
                    rising = false; close();
                    await UntilPanel(() => !clock.Running, name + " dismiss");
                    Assert(!visible(), name + " close");
                    Console.WriteLine("PASS " + name + " · interrupted open, close and reopen");
                }
                finally { clock.Updated -= OnFrame; }
            }
            await RoundTrip("speech", speechFade, () => Say("你好，Darling。"), () => DismissSpeech(), () => bubble?.IsVisible == true);
            await RoundTrip("orbit", orbitFade, OpenOrbit, CloseOrbit, () => orbitPanel?.IsVisible == true);
            Play(""); Frame(); ignoreUntil = canHover = 0; hoverOrigin = null; greeted = false;
            var head = actor.HeadTransform().Transform(new Point(510, 253));
            var at = Time;
            SampleHover(head, at, true); SampleHover(head, at + .74, true);
            Assert(!greeted && bubble?.IsVisible != true, "early hover");
            SampleHover(head, at + .79, true);
            Assert(greeted && bubble?.IsVisible == true, "head greeting");
            var greeting = bubble!.Content;
            SampleHover(head, at + 1.2, true);
            Assert(ReferenceEquals(greeting, bubble.Content), "repeated hello without leaving");
            ForgetWork(); Assert(!bubble.IsVisible, "speech dismissed on revoke");
            OpenOrbit(); await UntilPanel(() => orbitFade.Position >= .4, "orbit early dismiss");
            CloseOrbit(); Present(true);
            Assert(orbitPanel == null && !orbitFade.Running, "no translucent orbit during presentation");
            Present(false);
            Console.WriteLine("PASS hover · threshold / no repeat / revoke / presentation while closing orbit");
            await Connect.TestFloatMotion(SyncPet, () =>
            {
                Assert(badge is { IsVisible: true, Content: Button }, "missing live thought bubble");
                ((Button)badge!.Content).RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent));
            }, () => { pet.Left += 65; Connect.FollowPet(); SyncPet(); });
        }
        finally { panelProbe = false; }
    }
}

internal static partial class Connect
{
    internal static async Task TestFloatMotion(Action refresh, Action click, Action move)
    {
        if (!Hub.Testing) throw new InvalidOperationException();
        var old = prefs;
        var now = DateTime.UtcNow;
        var stamps = new List<double>();
        var boxes = new List<(Rect Box, double Alpha)>();
        var clock = Stopwatch.StartNew();
        void Mark() { stamps.Add(clock.Elapsed.TotalSeconds); boxes.Add((film.Box, film.Alpha)); }
        void Require(bool ok, string name) { if (!ok) throw new InvalidOperationException("Float regression: " + name); }
        async Task Flight(bool opening, string name, Action start)
        {
            stamps.Clear(); boxes.Clear();
            double began = clock.Elapsed.TotalSeconds;
            start();
            Require(fold.Running && flying?.IsVisible == true && floatWindow?.IsVisible == false, name + " animation bypassed");
            var image = film.Source!;
            var win = flying!;
            var bounds = new Rect(win.Left, win.Top, win.Width, win.Height);
            var handle = new WindowInteropHelper(win).Handle;
            Require(handle != 0 && Hub.NonInteractive(win), name + " blocked pointer");
            await Hub.UntilPanel(() => !fold.Running && !win.IsVisible, name);
            Require(opening == (floatWindow?.IsVisible == true), name + " final visibility");
            if (opening)
            {
                var live = floatWindow!;
                Require(Abs(live.Left - foldStack.Left) < 1.5 && Abs(live.Top - foldStack.Top) < 1.5 &&
                    Abs(live.ActualHeight - foldStack.Height) < 1.5 && Abs(live.ActualWidth - foldStack.Width) < 1.5,
                    $"{name} handoff jump from {foldStack} to {live.Left},{live.Top} {live.ActualWidth}×{live.ActualHeight}");
            }
            Require(new Rect(win.Left, win.Top, win.Width, win.Height) == bounds, name + " native resize");
            Require(boxes.Count >= 8 && boxes.Zip(boxes.Skip(1), (a, b) => opening ? a.Box.Width <= b.Box.Width + .001 : a.Box.Width >= b.Box.Width - .001).All(b => b),
                name + " missing or non-monotonic frames");
            int changed = boxes.FindIndex(sample => opening ? sample.Alpha >= .01 : sample.Box.Width <= foldStack.Width * .99);
            Require(changed >= 0, name + " never changed visibly");
            Console.WriteLine($"  {name} first drawing after {(stamps[0] - began) * 1000:F1} ms · 1% change {(stamps[changed] - began) * 1000:F1} ms · fixed surface {bounds.Width:F0}×{bounds.Height:F0}");
            Hub.PanelReport(name, stamps);
            Require((stamps[0] - began) < (name == "work first open" ? .125 : .075), name + " initial draw latency");
            Require(Abs(image.DpiX - 96 * Hub.DisplayScale(Hub.PetBounds)) < 1, name + " snapshot DPI");
            int stride = image.PixelWidth * 4;
            var pixels = new byte[stride * image.PixelHeight];
            image.CopyPixels(pixels, stride, 0);
            int ink = 0;
            for (int i = 3; i < pixels.Length; i += 4) if (pixels[i] > 128) ink++;
            Require(ink > image.PixelWidth * image.PixelHeight * .25, name + " blank card snapshot");
            Require(boxes.All(p => p.Box.Left >= -1 && p.Box.Top >= -1 && p.Box.Right <= bounds.Width + 1 && p.Box.Bottom <= bounds.Height + 1), name + " clipped transition");
            Require(!foldPreferencePending && Hub.Load(FileName, new Preferences()).Collapsed == !opening, "durable collapsed preference");
            if (name == "work first open" && Environment.GetCommandLineArgs().Contains("--render"))
            {
                // Replay the actual painted bounds and source. Never sample the user's desktop.
                double w = bounds.Width, h = bounds.Height;
                var sheet = new DrawingVisual();
                using (var dc = sheet.RenderOpen())
                {
                    dc.DrawRectangle(Brushes.Linen, null, new Rect(0, 0, 4 * w, h));
                    for (int i = 0; i < 4; i++)
                    {
                        var (box, alpha) = boxes[(boxes.Count - 1) * (i + 1) / 4];
                        box.Offset(i * w, 0);
                        dc.PushOpacity(alpha); dc.DrawImage(image, box); dc.Pop();
                        if (i > 0) dc.DrawLine(new Pen(Brushes.White, 2), new Point(i * w, 0), new Point(i * w, h));
                    }
                }
                var bmp = new RenderTargetBitmap((int)Ceiling(4 * w), (int)Ceiling(h), 96, 96, PixelFormats.Pbgra32);
                bmp.Render(sheet);
                var png = new PngBitmapEncoder(); png.Frames.Add(BitmapFrame.Create(bmp));
                using var file = File.Create(Path.Combine(Hub.Root, "work-fold.png")); png.Save(file);
            }
        }
        try
        {
            testingFloat = true;
            prefs = new Preferences { Codex = true, Float = true, Collapsed = true };
            sources[0].Rows = Enumerable.Range(1, 4).Select(i => new Job("thr_sample" + i, "turn" + i, "项目 " + i, "演示任务 " + i,
               i == 1 ? JobState.等待确认 : i == 4 ? JobState.本轮结束 : JobState.运行中, now, now.AddSeconds(-i * 60), i == 4 ? now : null)).ToList();
            sources[0].Last = now;
            Refresh(); refresh();
            film.Painted += Mark;
            // Click immediately, before the queued idle preparation runs.
            await Flight(true, "work first open", click);
            var button = Hub.ViewParts<Button>(floatWindow!).Single(b => b.ToolTip as string == "收进气泡");
            await Flight(false, "work fold", () => button.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent)));
            await Flight(true, "work reopen", click);
            await Flight(false, "work close", click);
            // A live source refreshes its activity timestamp and can reorder
            // still-visible cards while the same four jobs are on screen.
            foreach (bool opening in new[] { true, false })
            {
                click();
                await Hub.UntilPanel(() => opening ? fold.Position >= .4 : fold.Position <= .6, "mid-poll");
                double pos = fold.Position;
                var frame = film.Source;
                sources[0].Rows[2] = sources[0].Rows[2] with { Updated = DateTime.UtcNow };
                Refresh(); refresh();
                Require(fold.Running && flying!.IsVisible && film.Source == frame && fold.Position == pos,
                    "source heartbeat interrupted the animation");
                await Hub.UntilPanel(() => !fold.Running && flying?.IsVisible == false, "post-poll");
                Require(floatWindow!.IsVisible == opening && (!opening || SameCards()), "handoff did not show current rows");
            }
            Console.WriteLine("PASS work refresh · live status polling while opening and closing / reordered rows / latest data at handoff");
            click(); await Hub.UntilPanel(() => fold.Position >= .43, "fold reversal");
            double from = fold.Position;
            click(); Require(from < 1 && fold.Position == from, "position on reverse");
            await Hub.UntilPanel(() => fold.Position < from - .15, "fold reverse movement");
            from = fold.Position;
            click(); Require(from > 0 && fold.Position == from, "position after second reversal");
            await Hub.UntilPanel(() => !fold.Running && flying?.IsVisible == false, "fold reopen");
            Require(floatWindow?.IsVisible == true, "live cards restored");
            click(); SetHidden(true);
            Require(flying?.IsVisible == false && floatWindow?.IsVisible == false && film.Source == null && !fold.Running, "privacy stops animation");
            SetHidden(false); refresh();
            click(); await Hub.UntilPanel(() => fold.Position >= .25, "swap while opening");
            var gone = displayed[0].Id;
            sources[0].Rows.RemoveAll(item => item.Id == gone); Refresh(); refresh();
            Require(!fold.Running && film.Source == null && displayed.All(item => item.Id != gone) && floatWindow!.IsVisible, "expired row removed during open");
            click(); await Hub.UntilPanel(() => fold.Position < .85, "drag during close");
            move();
            Require(!fold.Running && film.Source == null && !floatWindow!.IsVisible, "no stale destination");
            var pending = sources[0].Rows.ToList();
            sources[0].Rows.Clear(); Refresh(); refresh();
            Require(floatWindow!.Content == null && !flying!.IsVisible, "last job removed");
            sources[0].Rows = pending; Refresh(); refresh();
            await Hub.UntilPanel(() => !preparingCards, "idle capture");
            Require(preparedFrame != null, "no first-click preview after idle");
            await Flight(true, "work prepared open", click);
            await Flight(false, "work prepared close", click);
            Console.WriteLine("PASS work content · revoke / expired row during open / move while folding / no remaining job");
            Console.WriteLine("PASS work bubble · both reversals, click-through overlay and immediate presentation hide");
        }
        finally
        {
            film.Painted -= Mark;
            EndFold(); testingFloat = false; sources[0].Rows.Clear(); sources[0].Last = null;
            hidden = false; prefs = old; Refresh(); refresh();
        }
    }
}
