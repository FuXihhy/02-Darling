using static System.Math;
using System.Windows.Media.Imaging;

namespace Darling;

internal static partial class Hub
{
    static readonly string[] edgeNames = ["left", "right", "top", "bottom"];

    static Rect PeekFixture(string edge, Rect box, double s)
    {
        bool side = edge is "left" or "right";
        double w = s * (side ? 700 : 1030), h = s * (side ? 1030 : 700);
        return new(edge == "left" ? box.Left : edge == "right" ? box.Right - w : box.Left + (box.Width - w) / 2,
            edge == "top" ? box.Top : edge == "bottom" ? box.Bottom - h : box.Top + (box.Height - h) / 2, w, h);
    }

    static void EdgeChecks(bool write)
    {
        var area = new Rect(-1400, -85, 1340, 890);
        int traces = 0;
        foreach (string edge in edgeNames)
            foreach (double height in new[] { 120d, 242d, 520d })
                foreach (int rate in new[] { 30, 60, 120 })
                {
                    var inward = EdgePose.Inward(edge);
                    var along = new Vector(inward.Y, -inward.X);
                    double depth = EdgePose.Depth(edge);
                    var frame = PeekFixture(edge, area, height / 1435);
                    var tucked = EdgePose.Tucked(edge, frame, depth);
                    var grip = new Point(478, 266);
                    var origin = tucked.Map.Transform(grip);
                    var pull = new EdgeMotion(tucked, origin, area, false, depth, 0);
                    pull.Move(origin + along * 34, .01, true);
                    Assert(pull.Pose.Open == 0, edge + " slide turned upright");
                    pull.Release(.02, true, false);
                    Assert((pull.Destination.TopLeft - frame.TopLeft - along * 34).Length < .001, edge + " slide recentered");

                    pull = new(tucked, origin, area, false, depth, 0);
                    var point = origin + inward * (height + 50) + along * 26;
                    double old = 0;
                    for (int i = 1; i <= rate / 2; i++)
                    {
                        pull.Move(point, (double)i / rate, true);
                        var p = pull.Pose;
                        Assert(p.Open >= old && p.Open - old <= .197, edge + " pull skipped angle");
                        old = p.Open;
                        var view = p.Visible(area);
                        if (edge != "top" || p.Open == 1)
                            Assert((view.Map.Transform(grip) - point).Length < .001, edge + " unpinned grip");
                        else
                            Assert(view.Angle == 0 || view.Angle == EdgePose.Turn("top"), "top swept upside down");
                        Assert((view.Source(view.Map.Transform(grip)) - grip).Length < .001, edge + " inverse");
                        Assert(area.Contains(view.Envelope(area)), edge + " rotating envelope escaped");
                    }
                    Assert(pull.Pose.Open == 1, edge + " stationary pointer did not finish pull");
                    pull.Release(.53, true, true); pull.Advance(1, true);
                    Assert(pull.Done && pull.FinalEdge == "" && area.Contains(pull.Destination), edge + " failed to land");

                    double x = 1220 * height / 1435, y = 1710 * height / 1435;
                    var full = new Rect(edge == "right" ? area.Right - x : edge == "left" ? area.Left : area.Left + 400,
                        edge == "bottom" ? area.Bottom - y : edge == "top" ? area.Top : area.Top + 120, x, y);
                    var stand = EdgePose.Upright(edge, full);
                    var start = stand.Map.Transform(grip);
                    var dock = new EdgeMotion(stand, start, area, true, depth, 0);
                    dock.Advance(.105, true);
                    var before = dock.Pose;
                    Assert(before.Open is > 0 and < 1, edge + " instant dock");
                    dock.Move(start + inward * 29, .105, true);
                    Assert(Abs(dock.Pose.Open - before.Open) < .00001, edge + " reversal jumped");
                    dock.Advance(.52, true);
                    Assert(dock.Free && (dock.Pose.Map.Transform(grip) - start - inward * 29).Length < .001, edge + " reverse lost grab");
                    dock = new EdgeMotion(stand, start, area, true, depth, 0);
                    dock.Release(.01, true, false);
                    dock.Advance(.06, true);
                    var interrupted = dock.Pose;
                    dock.Hold(.18); dock.Advance(.18, true);
                    Assert(Abs(dock.Pose.Open - interrupted.Open) < .00001, edge + " mouse-down advanced glide");
                    var caught = interrupted.Visible(area);
                    var hit = caught.Map.Transform(grip);
                    var again = new EdgeMotion(caught, hit, area, false, depth, .18);
                    again.Move(hit + along * 5, .18, true);
                    Assert((again.Pose.Visible(area).Map.Transform(grip) - hit - along * 5).Length < .001, edge + " catch slid off grip");
                    dock.Advance(.8, true);
                    Assert(dock.Done && dock.FinalEdge == edge && dock.Pose.Open == 0, edge + " release missed dock");
                    traces++;
                }
        Console.WriteLine($"PASS edges · {traces} traces, three sizes and rates, slide / pull / reverse / settle");
        EdgeSampleSheet(write);
        CheckEdgeWindow();
    }

    static void EdgeSampleSheet(bool write)
    {
        const int w = 282, h = 304, count = 8;
        var visual = new DrawingVisual();
        RenderOptions.SetBitmapScalingMode(visual, BitmapScalingMode.HighQuality);
        var box = new Rect(0, 0, w, h);
        var art = new Portrait();
        art.Measure(box.Size); art.Arrange(box);
        var pose = new Motion("", 0, 1, 0, default, 0, 0, false, 1, 0, 0);
        art.Pose = pose;
        using (var g = visual.RenderOpen())
        {
            for (int j = 0; j < edgeNames.Length; j++)
            {
                string edge = edgeNames[j];
                var tucked = EdgePose.Tucked(edge, PeekFixture(edge, box, .119), EdgePose.Depth(edge));
                var grip = new Point(517, 250);
                var origin = tucked.Map.Transform(grip);
                var final = EdgePose.Upright(edge, new Rect((w - 1220 * .119) / 2, (h - 1710 * .119) / 2, 1220 * .119, 1710 * .119));
                var pull = new EdgeMotion(tucked, origin, box, false, EdgePose.Depth(edge), 0);
                for (int i = 0; i < count; i++)
                {
                    double t = i / (count - 1d);
                    var point = origin + (final.Map.Transform(grip) - origin) * t;
                    pull.Move(point, i / 30d, true);
                    var p = pull.Pose.Visible(box);
                    if (edge == "top")
                    {
                        // Show the hidden turn and both sides of the reveal.
                        double[] phases = [0, .16, .28, .32, .46, .60, .78, 1];
                        p = tucked.Blend(final, phases[i]).Visible(box);
                    }
                    art.Edge = edge; art.EdgeView = p;
                    g.PushTransform(new TranslateTransform(w * i, h * j));
                    g.DrawRectangle(Ui.Brush(j % 2 == 0 ? "#FFF0E9" : "#F8E9EB"), null, new Rect(1, 1, w - 2, h - 2));
                    art.RenderPose(g);
                    g.Pop();
                    Assert((art.StagePoint(p.Map.Transform(grip)) - grip).Length < .001, "edge render inverse " + edge);
                }
            }
        }
        var bitmap = new RenderTargetBitmap(w * count, h * edgeNames.Length, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(visual);
        var pixels = new int[w * h];
        int Ink(int column, int row)
        {
            bitmap.CopyPixels(new Int32Rect(column * w, row * h, w, h), pixels, w * 4, 0);
            int background = pixels[w + 1];
            return pixels.Count(x => x != 0 && x != background);
        }
        for (int row = 0; row < 4; row++)
            Assert(Ink(0, row) > 1500 && Ink(count - 1, row) > 7500, "missing edge pixels " + row);
        Assert(Ink(3, 2) < 10 && Ink(4, 2) > 100, "top did not turn while hidden");
        if (!write) return;
        var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(bitmap));
        using var stream = File.Create(Path.Combine(Root, "edge-pull.png")); encoder.Save(stream);
    }

    // Use the real window handlers with supplied pointer coordinates. No
    // cursor movement or input is sent to any other process.
    static void CheckEdgeWindow()
    {
        var original = PetBounds; var saved = (O.Edge, O.Left, O.Top, O.Monitor, O.Peek, O.Frozen);
        O.Peek = true; O.Frozen = false;
        try
        {
            var screen = ScreenAt(original); double factor = Dpi(screen); var box = Work(screen);
            Point Physical(Point point) => new(point.X * factor, point.Y * factor);
            foreach (var edge in edgeNames)
            {
                O.Edge = ""; SizePet();
                pet.Left = box.Left + (box.Width - pet.Width) / 2; pet.Top = box.Top + (box.Height - pet.Height) / 2;
                handoff.Reset(); Play(""); Frame(); Pump();
                grab = new Point(pet.Width * .5, pet.Height * .33);
                sourceGrip = actor.StagePoint(grab);
                pressed = Physical(new(pet.Left + grab.X, pet.Top + grab.Y));
                var p = new Point(edge == "left" ? box.Left + grab.X : edge == "right" ? box.Right - pet.Width + grab.X : pet.Left + grab.X,
                    edge == "top" ? box.Top + grab.Y : edge == "bottom" ? box.Bottom - pet.Height + grab.Y : pet.Top + grab.Y);
                DragTo(Physical(p)); pressed = null; DropCarry(); PaintEdge(Time + .6); Frame(); Pump();
                Assert(O.Edge == edge && actor.Edge == edge && edgeMotion == null &&
                    Abs(pet.Left - O.Left!.Value) < 1 && Abs(pet.Top - O.Top!.Value) < 1, "saved dock " + edge);
                Assert(action == "land", "missing dock landing");
                if (SystemParameters.ClientAreaAnimation)
                {
                    handoff.Reset(); Play("hop"); began = Time - .46; Frame();
                    var peak = preview!.Pose!.left.lift;
                    Play("shy"); Frame();
                    Assert(preview.Edge == "" && peak > 100 && Abs(preview.Pose!.left.lift - peak) < 25,
                        edge + " tucked preview popped");
                    handoff.Reset(); Play(""); Frame();
                }
                grab = actor.HeadTransform().Transform(new Point(510, 245));
                sourceGrip = actor.StagePoint(grab);
                var down = new Point(pet.Left + grab.X, pet.Top + grab.Y);
                pressed = Physical(down);
                DragTo(Physical(down + EdgePose.Inward(edge) * Min(260, Min(box.Width, box.Height) / 3)));
                pressed = null; DropCarry(); PaintEdge(Time + .6); Frame(); Pump();
                Assert(O.Edge == "" && actor.EdgeView == null && Abs(pet.Width - original.Width) < 1, "saved pull " + edge);
            }
            // A display reset while the avatar is still settling must
            // discard the expanded panel and finish the carry only once.
            handoff.Reset(); Play(""); Frame(); Pump();
            grab = new Point(pet.Width * .5, pet.Height * .33);
            sourceGrip = actor.StagePoint(grab);
            pressed = Physical(new(pet.Left + grab.X, pet.Top + grab.Y));
            DragTo(Physical(new(box.Left + grab.X, box.Top + box.Height * .4)));
            pressed = null; DropCarry();
            Position(false);
            Assert(O.Edge == "left" && edgeMotion == null && actor.EdgeView == null && action == "land",
                "interrupted edge release did not land");
        }
        finally
        {
            pressed = null; dragging = false; heldBreath = null; swing = null;
            (O.Edge, O.Left, O.Top, O.Monitor, O.Peek, O.Frozen) = saved;
            SizePet(); pet.Left = original.Left; pet.Top = original.Top;
            Play(""); handoff.Reset(); Frame(); Pump();
        }
        Console.WriteLine("PASS edge windows · four actual dock and pull handlers, preview / final bounds / saved positions");
    }
}
