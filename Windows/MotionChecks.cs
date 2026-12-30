using System.Windows.Media.Imaging;
using static System.Math;
namespace Darling;

internal static partial class Hub
{
    static PoseSample SamplePose(string key, double phase, double time) =>
        new(key, phase, Duration(key), time, new(.32, -.15), 0, 5, key == "sleepy", 1, default);
    static void CheckJoints()
    {
        // Compare the actual outgoing skeleton against the first incoming
        // frame. Trigonometric spin is periodic; compare the short arc.
        static void Same(Motion a, Motion b, string context)
        {
            var error = new double[] { a.hipsX-b.hipsX,a.hipsY-b.hipsY,a.roll-b.roll,a.ribOffset-b.ribOffset,
                a.headTilt-b.headTilt,a.hair-b.hair,a.puff-b.puff,a.frown-b.frown,a.leftArm-b.leftArm,
                a.leftElbow-b.leftElbow,a.rightArm-b.rightArm,a.rightElbow-b.rightElbow,a.freeWrist-b.freeWrist,
                a.wrist-b.wrist,IEEERemainder(a.spin-b.spin,2*PI),a.heading-b.heading,a.turn-b.turn,a.bed-b.bed,
                a.left.lift-b.left.lift,a.right.lift-b.right.lift,a.left.travel-b.left.travel,a.right.travel-b.right.travel,
                a.left.toe-b.left.toe,a.right.toe-b.right.toe,a.left.bearing-b.left.bearing,a.right.bearing-b.right.bearing,
                a.left.forward-b.left.forward,a.right.forward-b.right.forward,(a.look-b.look).Length,a.lids-b.lids,
                a.otherLid-b.otherLid,a.lip-b.lip,a.cheeks-b.cheeks,a.fond-b.fond,a.restingLids-b.restingLids,
                a.yawn-b.yawn,a.grumpy-b.grumpy,a.cover-b.cover,a.sleepy-b.sleepy,a.music-b.music,(a.Candy()-b.Candy()).Length };
            Assert(error.All(v => Abs(v) < 1e-7), "discontinuous joints " + context);
        }
        var keys = gallery.Keys.Concat(new[] { "lifted", "land", "wake", "grumpyWake", "busy", "ask", "upset" }).ToArray();
        int pairs = 0;
        foreach (var from in keys)
            foreach (var to in keys)
            {
                var h = new PoseHandoff();
                string label = from + " → " + to;
                var origin = h.Sample(SamplePose(from, from == "lifted" ? .0002 : .49, 3), 1, true);
                var start = h.Sample(SamplePose(to, 0, 3.01), 2, true);
                Same(origin, start, label);
                var mixed = h.Sample(SamplePose(to, .08 / Duration(to), 3.09), 2, true);
                var stop = h.Sample(SamplePose("", 0, 3.10), 3, true);
                Same(mixed, stop, label + " stop");
                var midStop = h.Sample(SamplePose("", .05, 3.15), 3, true);
                var again = h.Sample(SamplePose(to, 0, 3.16), 4, true);
                Same(midStop, again, label + " replay");
                var final = h.Sample(SamplePose(to, .37 / Duration(to), 3.53), 4, true);
                Assert(!h.Settling && final.Fading == null, label + " settled");
                pairs++;
            }
        foreach (var action in new[] { "butterfly", "sneeze", "cheer", "pat", "stars", "music", "shy", "sleepy" })
        {
            var hand = new PoseHandoff(); hand.Sample(SamplePose(action, .5, 2), 1, true);
            double prior = 1;
            for (int i = 0; i <= 23; i++)
            {
                var next = hand.Sample(SamplePose("", 0, 2.01 + i / 60d), 2, true);
                double opacity = next.Fading?.Single().Opacity ?? 0;
                Assert(opacity <= prior && prior - opacity < .16 && (i != 0 || opacity == 1), action + " ornament fade");
                prior = opacity;
            }
            Assert(prior == 0 && !hand.Settling, action + " ornament ends");
        }
        var run = new PoseHandoff();
        var frame = SamplePose("run", .28, 2);
        run.Sample(frame, 1, true);
        run.Sample(SamplePose("", 0, 2.01), 2, true);
        var mixedRun = run.Sample(SamplePose("", 0, 2.04), 2, true);
        var expected = SamplePose("", 0, 2.04).Make();
        expected.Blend(frame.Make(.0225), 1 - Motion.Smooth(.03 / frame.Make().ReleaseTime));
        Same(expected, mixedRun, "outgoing stride deceleration");
        for (int j = 0; j <= 600; j++)
        {
            double t = j / 600d;
            Motion At(string key) => (SamplePose(key, t, t * Duration(key)) with { Gaze = new(Cos(t * 4), Sin(t * 9)) }).Make();
            if (t is >= .4 and <= .54)
            {
                var m = At("taste");
                Assert((m.Candy() - Motion.Rotate(new Point(570, 534), 508, 578, m.headTilt)).Length < .001, "candy lip contact");
            }
            if (t is >= .48 and <= .66)
            {
                var m = At("butterfly");
                Assert((Motion.Butterfly(t, m.Candy()) - m.Candy() + new Vector(0, 65)).Length < .001 && m.look.X > .9, "butterfly landing");
            }
            var tip = At("tiptoe");
            foreach (var (foot, x, y, ball) in new[] { (tip.left, 402, 1232, new Point(430, 1443)), (tip.right, 635, 1236, new Point(578, 1444)) })
            {
                var anchor = Motion.Rotate(ball, x, y, foot.toe) + new Vector(foot.travel, -foot.lift);
                Assert((anchor - ball).Length < .001, "tiptoe ground contact");
                if (t is >= .31 and <= .68) Assert(Abs(foot.toe) > .155 && tip.hipsY < -23, "rise onto toe");
            }
            if (t is >= .445 and <= .555)
            {
                var m = At("sneeze"); Assert(m.lids == 1 && m.cover == 1 && m.leftArm < -1.76, "sneeze with raised sleeve");
            }
        }
        Console.WriteLine($"PASS joints · {pairs} ordered pairs including repeats, stop and replay · 8 fading effects · brake · 601 contact samples");
    }

    static void CheckCarry(bool write)
    {
        var centre = new Point(502, 220);
        var sizes = new[] { 120d, 242d, 520d };
        int paths = 0;
        foreach (var grip in new[] { centre, new Point(369, 636), new Point(604, 1240) })
            foreach (double size in sizes)
                foreach (double sign in new[] { -1d, 1d })
                {
                    var angles = new List<double>();
                    foreach (var hz in new[] { 30, 60, 120 })
                    {
                        var sim = new CarrySwing(grip, size, 0);
                        for (int i = 1; i <= hz / 5; i++) sim.Move(new Vector(sign * size * 2.5 / hz, 0), i / (double)hz);
                        var p = sim.Sample(.215);
                        Assert((p.Transform.Transform(grip) - grip).Length < 1e-8, "carry grip slips");
                        Assert((p.Transform.Transform(new Point(502, 750)).X - 502) * sign < -10, "carry should lag behind hand");
                        Assert(p.Angle * sim.Sample(.5).Angle < 0, "stopped hand has no rebound");
                        Assert(Abs(sim.Sample(1.9).Angle) < .001, "swing did not damp out");
                        angles.Add(p.Angle); paths++;
                    }
                    Assert(angles.Max() - angles.Min() < .022, "pointer rate dependence");
                }
        var offset = new CarrySwing(new Point(180, 403), 242, 0);
        offset.Move(new Vector(0, -80), .01);
        Assert(offset.Sample(.09).Angle > 0, "vertical carry must use Windows Y");
        Console.WriteLine($"PASS carry · {paths} traces, 30/60/120 Hz, fixed grip, mass lag, rebound, damping and screen Y");
        if (!write) return;
        var figures = new List<(string, Motion, double)>();
        var pendulum = new CarrySwing(centre, 242, 0);
        for (int i = 0; i <= 68; i++)
        {
            double time = i / 60d;
            if (i > 0 && i <= 45) pendulum.Move(new Vector(i <= 12 ? -10 : i > 22 ? 10 : 0, 0), time);
            if (i == 46) pendulum.Release(time);
            var p = pendulum.Sample(time);
            if (i is 0 or 13 or 25 or 44 or 50 or 68)
            {
                string key = i >= 46 ? "land" : "lifted";
                double phase = (i >= 46 ? time - 46d / 60 : time) / Duration(key);
                figures.Add((key, new PoseHandoff().Sample(SamplePose(key, phase, time) with { Carry = p }, 1, true), phase));
            }
        }
        Assert(!pendulum.Active, "release settled");
        PoseSheet("carry", figures, 6, centre);
        figures.Clear();
        foreach (var key in new[] { "run", "runLeft" })
            for (int i = 0; i < 8; i++)
            {
                double t = .294 + .145 * i / 8;
                figures.Add((key, SamplePose(key, t, t * Duration(key)).Make(), t));
            }
        PoseSheet("stride", figures, 8);
        figures.Clear();
        foreach (var (a, b) in new[] { ("run", "pat"), ("sneeze", "taste"), ("butterfly", "wink"), ("hop", "runLeft") })
        {
            var h = new PoseHandoff(); h.Sample(SamplePose(a, .49, 1), 1, true);
            foreach (var t in new[] { 0, .03, .06, .10, .15, .21, .30, .40 })
                figures.Add((b, h.Sample(SamplePose(b, t / Duration(b), 1.01 + t), 2, true), t / Duration(b)));
        }
        PoseSheet("transitions", figures, 8);
        foreach (var group in gallery.Keys.Chunk(6))
        {
            figures.Clear();
            foreach (var key in group)
                foreach (double t in new[] { 0, .13, .23, .33, .50, .68, .86, .98 })
                    figures.Add((key, SamplePose(key, t, t * Duration(key)).Make(), t));
            PoseSheet("gallery-" + group[0], figures, 8);
        }
    }
    static void PoseSheet(string name, List<(string Key, Motion Pose, double Phase)> figures, int cols, Point? pin = null)
    {
        var visual = new DrawingVisual();
        RenderOptions.SetBitmapScalingMode(visual, BitmapScalingMode.HighQuality);
        const int w = 244, h = 342;
        int width = w * cols, height = h * ((figures.Count + cols - 1) / cols);
        var art = new Portrait(); art.Measure(new Size(w, h)); art.Arrange(new Rect(0, 0, w, h));
        using (var g = visual.RenderOpen())
        {
            int i = 0;
            foreach (var (key, m, t) in figures)
            {
                g.PushTransform(new TranslateTransform(i % cols * w, i / cols * h));
                g.DrawRectangle(i / cols % 2 == 0 ? Ui.Brush("#FFF0E9") : Ui.Brush("#F8E9EB"), null, new Rect(1, 1, w - 2, h - 2));
                art.Pose = m; art.Action = key; art.Phase = t; art.RenderPose(g);
                if (pin is Point p && key == "lifted") g.DrawEllipse(Ui.Brush("#008680"), new Pen(Brushes.White, 1), new Point((p.X + 108) * .2, (p.Y + 225) * .2), 4, 4);
                g.Pop(); i++;
            }
        }
        var frame = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
        frame.Render(visual);
        var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(frame));
        using var file = File.Create(Path.Combine(Root, name + ".png")); encoder.Save(file);
    }
}
