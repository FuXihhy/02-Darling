using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Darling;

internal static partial class Hub
{
    static void Assert(bool value, string description)
    {
        if (!value) throw new InvalidOperationException("Windows regression: " + description);
    }
    static void Pump()
    {
        var frame = new DispatcherFrame();
        Main.Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle, () => frame.Continue = false);
        Dispatcher.PushFrame(frame);
    }
    static void Capture(FrameworkElement item, string name, bool write)
    {
        item.UpdateLayout();
        double scale = write && name is "dashboard" or "head-stroke" or "orbit" or "sleepy" or "pat" or "speech" or "focus" or "sound" ? 2 : 1;
        int w = (int)Math.Ceiling((item.ActualWidth + item.Margin.Left + item.Margin.Right) * scale),
            h = (int)Math.Ceiling((item.ActualHeight + item.Margin.Top + item.Margin.Bottom) * scale);
        Assert(w > 0 && h > 0 && w < 6000 && h < 5000, "empty or oversized " + name);
        var bmp = new RenderTargetBitmap(w, h, 96 * scale, 96 * scale, PixelFormats.Pbgra32);
        bmp.Render(item);
        var pixels = new int[w * h]; bmp.CopyPixels(pixels, w * 4, 0);
        Assert(pixels.Any(p => p != 0) && pixels.Any(p => p != pixels[0]), "empty image " + name);
        if (!write) return;
        var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(bmp));
        using var stream = File.Create(Path.Combine(Root, name + ".png")); encoder.Save(stream);
    }
    static void CheckActor(bool write)
    {
        Assert(phrases.Count >= 45 && phrases.Values.All(p => p.Count > 0), "phrase sets");
        Assert(gallery.Count == 18, "routine gallery");
        var sample = new Portrait { Width = 242, Height = 339 };
        var size = new Size(242, 339); sample.Measure(size); sample.Arrange(new Rect(size));
        foreach (var key in gallery.Keys.Concat(new[] { "lifted", "land", "wake", "grumpyWake", "busy", "ask", "upset" }))
        {
            for (int i = 0; i <= 100; i++)
            {
                double t = i / 100d;
                var m = new Motion(key, t, Duration(key), t * Duration(key), default, 0, 6, true, 1, 330, .1);
                Assert(double.IsFinite(m.Candy().X + m.lids + m.headTilt + m.left.travel + m.hipsY + m.bed), key + " motion");
                if (i != 44) continue;
                sample.Action = key; sample.Phase = t; sample.Pose = m; sample.InvalidateVisual();
                Capture(sample, key, write);
            }
        }
        foreach (string edge in new[] { "top", "left", "bottom", "right" })
        {
            sample.Edge = edge; sample.InvalidateVisual(); Capture(sample, edge, write);
        }
        var area = new Rect(0, 0, 900, 650);
        foreach (var inbound in new[] { false, true })
        {
            var ship = new Shuttle(area, new Rect(650, 330, 206, 288), 242, inbound);
            ship.Measure(area.Size); ship.Arrange(area);
            foreach (double t in new[] { .43, .85, 1.4, 1.83 })
            {
                ship.Progress = t; ship.InvalidateVisual();
                Capture(ship, "shuttle-" + inbound + "-" + (int)(100 * t), write);
            }
        }
        Console.WriteLine("PASS desktop · 18 routines, 7 reactions, 4 edges, " + phrases.Values.Sum(p => p.Count) + " lines");
    }
    static void CheckMemory()
    {
        var id = Guid.NewGuid();
        MarkEvent(id, null, true); Assert(MemorySummary == null, "classic mode");
        O.Mode = 1; ResetMemory();
        var now = DateTime.UtcNow;
        var job = new Job("fixture", "t1", "algebra", null, JobState.运行中, now, now, null);
        Assert(WorkTopic([job], true, now)?.topic == "math" && WorkTopic([job], false, now)?.topic == "working", "private work labels");
        Assert(WorkTopic([job with { Questions = 1 }], true, now)?.topic == "waiting", "pending question priority");
        Assert(WorkTopic([job with { Start = now.AddMinutes(-70) }], true, now)?.topic == "longRun", "long job");
        Assert(WorkTopic([job, job with { Id = "fixture2" }], true, now)?.topic == "parallel", "concurrent jobs");
        MarkEvent(id, null, true); MarkEvent(id, null, true);
        Assert(memory.Done[Today].Count == 1, "completion deduplication");
        MarkEvent(id, null, false); Assert(!memory.Done.ContainsKey(Today), "undo completion");
        ObserveJob("Test", "private-project", DateTime.Now.AddHours(-1));
        Assert(MemorySummary == null, "no imported history");
        ObserveJob("Test", "private-project", DateTime.Now);
        Assert(memory.Work.Count == 1 && !File.ReadAllText(Path.Combine(Root, diaryFile)).Contains("private-project"), "anonymous projects");
        memory.Work.Add(Today - 7, ["stale"]); SweepMemory();
        Assert(memory.Work.Count == 1, "memory expiry");
        O.Mode = 0; SweepMemory(); Assert(memory.Work.Count == 0, "classic clears history");
        Console.WriteLine("PASS companion · consent, deduplication, undo, retention and clearing");
    }
    static void RemoveTestData()
    {
        var root = Path.GetFullPath(Root);
        if (Path.GetDirectoryName(root) == Path.TrimEndingDirectorySeparator(Path.GetTempPath()) && Path.GetFileName(root).StartsWith("Darling-qa-"))
            Directory.Delete(root, true);
    }
    // Separate process, using the same startup, dispatcher, timer and exit as a normal launch.
    public static int Smoke()
    {
        Testing = true;
        Root = Directory.CreateTempSubdirectory("Darling-qa-").FullName;
        Console.WriteLine(Root);
        Start(true);
        Exception? failure = null;
        async void Exercise()
        {
            try
            {
                Assert(pet.IsVisible && !Main.IsVisible, "background start");
                Go("我的 02"); await Task.Delay(200);
                Assert(Main.IsVisible && preview?.IsLoaded == true, "activate");
                ShellChecks();
                FlightChecks();
                lastPinch = Environment.TickCount64 - 500;
                Pinch(1, false); Assert(Cargo.Popup?.IsVisible == true, "pinch open");
                lastPinch = Environment.TickCount64;
                Pinch(-1, false); Assert(Cargo.Popup!.IsVisible, "reject consecutive pinch");
                lastPinch = Environment.TickCount64 - 500;
                Pinch(-1, false); Assert(!Cargo.Popup.IsVisible, "pinch close");
                Console.WriteLine("PASS cargo gestures · open / debounce / close");
                Main.Close(); Assert(!Main.IsVisible && pet.IsVisible, "close to desktop");
                Planner.GoDay(DateTime.Today.AddDays(1));
                Assert(Main.IsVisible && current == "日历", "reopen from reminder");
                var data = new DataObject(DataFormats.UnicodeText, "复核 3.14 和 2.72");
                Cargo.Drop(data); Cargo.Drop(new DataObject(DataFormats.UnicodeText, "https://example.org/course"));
                await Cargo.Flush(); Assert(Cargo.Items().Count == 2, "two consecutive drops");
                Planner.AddTasks(["复核 3.14"], Cargo.Items().Select(i => i.Id));
                Assert(Planner.ProtectedIds().Count == 2, "two linked resources");
                Present(true); Assert(!pet.IsVisible, "presentation"); Present(false);
                Play("nod"); await Task.Delay(1350);
                Assert(action == "" && actor.IsVisible, "animation timer");
                O.Favorites.Add("tilt");
                O.Edge = "top"; Position(false); Resize(265);
                Assert(pet.Top == WorkArea(PetBounds).Top && actor.Edge == "top", "keep top edge while resizing");
                ShellQuit();
            }
            catch (Exception ex) { failure = ex; quitting = true; Application.Current.Shutdown(1); }
        }
        Main.Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle, Exercise);
        var exit = Application.Current.Run();
        if (failure != null) throw failure;
        Assert(exit == 0 && finished, "exit");
        var saved = Load("desktop.json", new Options());
        Assert(saved.Height == 265 && saved.Edge == "top" && saved.Top == pet.Top && saved.Favorites.Contains("tilt") && File.Exists(Path.Combine(Root, "planner-v1.json")), "shutdown persistence");
        RemoveTestData();
        Console.WriteLine("PASS Windows lifecycle · background / reopen / linked drops / timers / top edge / save / clean exit");
        return 0;
    }

    public static int Verify(bool render)
    {
        Testing = true;
        Root = Directory.CreateTempSubdirectory("Darling-qa-").FullName;
        Console.WriteLine(Root);
        try
        {
            CreateMain(); PreparePet();
            Main.Opacity = 0; Main.ShowActivated = false; Main.ShowInTaskbar = false; Main.WindowStartupLocation = WindowStartupLocation.Manual;
            Main.Left = Main.Top = -15000; pet.Opacity = 0;
            CheckJoints(); CheckCarry(render);
            if (render && !Ui.Dark) CheckCarryPixels();
            CheckActor(render); LegChecks(render); CheckMemory(); Sound.Test();
            Console.WriteLine("PASS sound · 12 stereo WAVs, timer pause / reload / expiration");
            Planner.Test(); Console.WriteLine("PASS calendar / notes / tasks / wishes / DST / recovery");
            Connect.Test(); Console.WriteLine("PASS synthetic jobs / CLI / model requests / private context / schedule draft");
            Console.WriteLine("OCR languages: " + string.Join(", ", global::Windows.Media.Ocr.OcrEngine.AvailableRecognizerLanguages.Select(l => l.LanguageTag)));
            Cargo.Test();
            Planner.Restore(); Connect.Restore(); ResetMemory(); Sound.Restore();
            Main.Show(); pet.Show(); Pump(); Frame(); Pump();
            Capture(actor, "pet", render);
            foreach (string page in pages)
            {
                Go(page); Pump(); Frame(); Pump(); Capture((FrameworkElement)Main.Content, page, render);
                Assert(pageHost.Child!.RenderSize.Width > 300, "page " + page);
            }
            InteractionChecks(render);
            foreach (bool focus in new[] { false, true })
            {
                if (focus) Sound.Focus(); else Sound.Open();
                Pump(); var tool = Sound.View(focus)!;
                Assert(tool.ActualWidth is >= 348 and <= 376, "popover width");
                Capture(tool, focus ? "focus" : "sound", render); Sound.CloseTools();
            }
            Sound.CheckControls();
            ExerciseWorkspace();
            var sample = OrbitSample(.7); sample.Measure(new Size(512, 208)); sample.Arrange(new Rect(0, 0, 512, 208));
            Capture(sample, "orbit", render);
            var speech = Speech("你一来，我就开心了。", false); speech.Measure(new Size(330, 150)); speech.Arrange(new Rect(speech.DesiredSize));
            Capture(speech, "speech", render);
            foreach (double scale in new[] { .55, .70, 1.20 })
                foreach (var location in new[] { new Point(0, 0), new Point(500, 50), new Point(1000, 407) })
                {
                    var area = new Rect(0, 0, 1220, 720);
                    var arc = OrbitArc.Fit(new Rect(location, new Size(206, 288)), "", area, scale, Rect.Empty);
                    for (int k = 0; k < 3; k++)
                    {
                        var hit = arc.At(k);
                        Assert(Rect.Inflate(area, -arc.Hit, -arc.Hit).Contains(hit), "orbit clamped");
                        if (k > 0) Assert((hit - arc.At(k - 1)).Length > arc.Hit * 2, "orbit actions separated");
                    }
                }
            Go("我的 02"); Resize(600); Assert(O.Height == 520, "maximum size"); Resize(2); Assert(O.Height == 120, "minimum size"); Resize(242);
            var first = Cargo.Items().First();
            Planner.AddTasks(["整理实验数据", "记录结论"], [first.Id]); Pump();
            Assert(current == "待办清单" && Planner.ProtectedIds().Contains(first.Id), "cargo handoff");
            Capture((FrameworkElement)Main.Content, "handoff", render);
            Visible(false); Assert(!pet.IsVisible, "hidden"); Visible(true); Assert(pet.IsVisible, "recall");
            Present(true); Assert(!pet.IsVisible && !Sound.Playing, "presentation"); Present(false);
            O.Mode = 2; Go("设置"); Pump(); Capture((FrameworkElement)Main.Content, "model", render);
            O.Mode = 1; Go("设置"); Pump(); Capture((FrameworkElement)Main.Content, "local", render);
            Go("我的 02"); Tick(); Pump();
            Console.WriteLine("PASS production windows · 7 tabs, presentation, recall, size, cargo to task");
            quitting = true; Finish(); Main.Close(); pet.Close();
            if (!render) RemoveTestData();
            Console.WriteLine("PASS 02 · Darling for Windows 0.1.0 (43)");
            return 0;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine(ex.ToString()); File.WriteAllText(Path.Combine(Root, "failure.txt"), ex.ToString()); return 1;
        }
    }
}
