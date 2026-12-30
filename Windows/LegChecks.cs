using System.Windows.Media.Imaging;
using static System.Math;

namespace Darling;

internal static partial class Hub
{
    static Motion LegPose(string key, double t) =>
        new(key, t, Duration(key), Duration(key) * t, default, 0, 0, false, 1, 330, 0);

    // A crop of the production portrait. Keep the original frame transform
    // so sole measurements also catch stage motion, clipping and z-order.
    sealed class LegFrames
    {
        const int left = 142;
        readonly Portrait actor = new();
        readonly RenderTargetBitmap frame;
        readonly WriteableBitmap? sheet;
        readonly int columns, width, height, top;
        readonly double scale;
        readonly int[] pixels;
        public LegFrames(double unit, int count = 0, int columns = 16, int top = 920)
        {
            scale = unit; this.columns = columns; this.top = top;
            var size = new Size(1220 * unit, 1710 * unit);
            actor.Measure(size); actor.Arrange(new Rect(size));
            width = (int)(800 * unit); height = (int)((1480 - top) * unit);
            frame = new(width, height, 96, 96, PixelFormats.Pbgra32);
            pixels = new int[width * height];
            if (count > 0) sheet = new((width + 1) * columns, (height + 1) * ((count + columns - 1) / columns), 96, 96, PixelFormats.Pbgra32, null);
        }

        public void Draw(string action, double phase, Motion m, int index = 0)
        {
            actor.Action = action; actor.Phase = phase; actor.Pose = m;
            var visual = new DrawingVisual();
            RenderOptions.SetBitmapScalingMode(visual, BitmapScalingMode.HighQuality);
            using (var g = visual.RenderOpen())
            {
                g.PushTransform(new TranslateTransform(-(108 + left) * scale, -(225 + top) * scale));
                actor.RenderPose(g);
                g.Pop();
            }
            frame.Clear(); frame.Render(visual); frame.CopyPixels(pixels, width * 4, 0);
            if (sheet != null)
            {
                var target = new Int32Rect(index % columns * (width + 1), index / columns * (height + 1), width, height);
                sheet.WritePixels(target, pixels, width * 4, 0);
            }
        }

        public void Save(string name)
        {
            if (sheet == null) return;
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(sheet));
            using var stream = File.Create(Path.Combine(Root, name + ".png"));
            encoder.Save(stream);
        }

        bool Solid(int x, int y) => (uint)pixels[y * width + x] >= 0x80000000u;
        public bool Covers(Point p)
        {
            int x = (int)((p.X - left) * scale), y = (int)((p.Y - top) * scale);
            return x >= 0 && y >= 0 && x < width && y < height && Solid(x, y);
        }
        // ArtCheck.swift locates the supporting sole across the entire row.
        // Using fixed left/right lanes loses the foot when the legs cross.
        public (int Row, double X) Sole()
        {
            int row = height - 1;
            bool Empty(int y)
            {
                for (int x = 0; x < width; x++) if (Solid(x, y)) return false;
                return true;
            }
            while (row >= 0 && Empty(row)) row--;
            Assert(row > 4 && row < height - 1 && !Empty(row - 4), "missing or clipped sole");
            int lo = 0, hi = width - 1;
            while (!Solid(lo, row - 4)) lo++;
            while (!Solid(hi, row - 4)) hi--;
            return (row, left + (lo + hi + 1) / (2 * scale));
        }
    }

    static void LegChecks(bool write)
    {
        var contacts = new LegFrames(.5);
        foreach (var action in new[] { "run", "runLeft" })
        {
            int direction = action == "run" ? 1 : -1;
            var rows = new List<int>();
            var offsets = new List<double>();
            int planted = 0;
            foreach (int side in new[] { -1, 1 })
                for (int n = 1; n <= 3; n++)
                    for (int j = -14; j <= 14; j++)
                    {
                        double u = j / 100d, t = .15 + (n + (side < 0 ? 0 : .5) + u) * .145;
                        var m = LegPose(action, t);
                        var foot = side < 0 ? m.left : m.right;
                        var free = side < 0 ? m.right : m.left;
                        Assert(foot.lift == 0 && foot.toe == 0 && foot.bearing == direction &&
                            Abs(foot.travel + 760 * direction * u) < .00001 && free.lift > 95, action + " planted foot");
                        planted++;
                        if (n != 1) continue;
                        contacts.Draw(action, t, m);
                        var sole = contacts.Sole();
                        rows.Add(sole.Row);
                        offsets.Add(direction * (sole.X - (542 + side * 39 + foot.travel)));
                    }
            Assert(rows.Max() - rows.Min() <= 1 && offsets.All(x => x is >= 40 and <= 64),
                $"{action} sole rows {rows.Min()}…{rows.Max()}, toe {offsets.Min():F2}…{offsets.Max():F2}");

            for (int i = 0; i <= 1000; i++)
            {
                double t = i / 1000d;
                var m = LegPose(action, t);
                foreach (bool left in new[] { true, false })
                {
                    var f = left ? m.left : m.right;
                    if (f.forward is > 0 and < 1) Assert(f.lift > 0, action + " turned on ground");
                    if (t is < .2 or > .74) continue;
                    var leg = StrideLeg.Solve(m, left);
                    Assert(Abs((leg.Hip - leg.Knee).Length - 204) < .01 && Abs((leg.Knee - leg.Ankle).Length - 204) < .01,
                        action + " thigh or calf length");
                    Assert(direction * (leg.Knee.X - (leg.Hip.X + leg.Ankle.X) * .5) > 0, action + " knee bends backward");
                }
            }

            int frames = (int)Ceiling(60 * Duration(action)) + 1;
            var strip = new LegFrames(.25, write ? frames : 0);
            for (int i = 0; i < frames; i++)
            {
                double t = Min(1, i / (60 * Duration(action)));
                var m = LegPose(action, t);
                strip.Draw(action, t, m, i);
                CheckLegPixels(strip, m, action, i);
            }
            strip.Save("legs-" + action);
            Console.WriteLine($"PASS {action} · {planted} contacts, {offsets.Count} rendered soles, rows {rows.Min()}…{rows.Max()}, " +
                $"toe {offsets.Min():F2}…{offsets.Max():F2} source px ahead, {frames} frames at 60 Hz");
        }
        CheckLegHandoffs(write);
        CheckLegLandings(write);
    }

    static void CheckLegPixels(LegFrames frame, Motion m, string key, int index)
    {
        foreach (bool left in new[] { true, false })
        {
            var f = left ? m.left : m.right;
            var leg = StrideLeg.Solve(m, left);
            if (leg.Profile < .5)
            {
                // In the frontal stance the calf curves into the opening
                // of the original boot, above the profile ankle.
                var top = left ? new Point(402, 1232) : new Point(635, 1236);
                var opening = top + (leg.Ankle - StrideLeg.RotatedHinge(left, f.toe));
                var hip = new Point((left ? 474 : 626) + m.hipsX, 980 + m.hipsY);
                var middle = hip + (opening - hip) * .54;
                Assert(frame.Covers(leg.Ankle) && frame.Covers(opening) &&
                    frame.Covers(middle - new Vector(24, 0)) && frame.Covers(middle + new Vector(24, 0)),
                    $"{key} frame {index} missing standing calf or boot");
                continue;
            }
            // Probe both sides of both links: a filled centreline alone
            // would miss the pinched calf of the old Bézier silhouette.
            void Link(Point a, Point b)
            {
                var v = b - a;
                var normal = new Vector(v.Y, -v.X) * (32 / v.Length);
                for (int i = 1; i <= 4; i++)
                {
                    var center = a + v * (i * .25);
                    Assert(frame.Covers(center) && frame.Covers(center - normal) && frame.Covers(center + normal),
                        $"{key} frame {index} narrowed or detached leg at {center}");
                }
            }
            Link(leg.Hip, leg.Knee); Link(leg.Knee, leg.Ankle);
            var toe = Motion.Rotate(leg.Ankle + new Vector(leg.Toe, 70), leg.Ankle.X, leg.Ankle.Y, f.toe);
            Assert(frame.Covers(toe), $"{key} frame {index} missing toe");
        }
    }

    static void CheckLegHandoffs(bool write)
    {
        var destinations = new[] { "lifted", "land", "hop", "cheer", "tiptoe", "runLeft", "run", "" };
        const int steps = 24;
        var strip = new LegFrames(.25, write ? destinations.Length * steps : 0, steps / 2);
        int index = 0;
        foreach (var key in destinations)
        {
            var handoff = new PoseHandoff();
            string prior = key is "land" or "cheer" or "run" or "" ? "runLeft" : "run";
            PoseSample Sample(string action, double t, double time) =>
                new(action, t, Duration(action), time, default, 0, 0, false, 1, new CarryPose(new(502, 330), 0, 0));
            var old = handoff.Sample(Sample(prior, .346, 10), 1, true);
            for (int i = 0; i < steps; i++)
            {
                double dt = i / 60d, t = dt / Duration(key);
                var m = handoff.Sample(Sample(key, t, 10 + dt), 2, true);
                foreach (bool left in new[] { true, false })
                {
                    var a = StrideLeg.Solve(old, left).Ankle;
                    var b = StrideLeg.Solve(m, left).Ankle;
                    Assert((b - a).Length < (i == 0 ? .001 : 55), $"{prior} → {key} ankle jump at {i}: {(b - a).Length}");
                }
                strip.Draw(key, t, m, index++);
                CheckLegPixels(strip, m, key, i);
                old = m;
            }
        }
        strip.Save("legs-handoffs");
        Console.WriteLine($"PASS legs · {index} interruption frames across {destinations.Length} actions");
    }

    static void CheckLegLandings(bool write)
    {
        var actions = new[] { "hop", "cheer", "land", "tiptoe" };
        static int Frames(string key) => (int)Ceiling(60 * Duration(key)) + 1;
        var strip = new LegFrames(.25, write ? actions.Sum(Frames) : 0, top: 800);
        int index = 0;
        foreach (var key in actions)
        {
            int ground = 0, highest = 0;
            for (int i = 0; i < Frames(key); i++)
            {
                double t = Min(1, i / (60 * Duration(key)));
                var m = LegPose(key, t);
                strip.Draw(key, t, m, index++);
                CheckLegPixels(strip, m, key, i);
                int row = strip.Sole().Row;
                if (i == 0) ground = row;
                highest = Max(highest, ground - row);
                bool air = key switch
                {
                    "hop" => t is > .205 and < .72,
                    "cheer" => t is > .23 and < .61,
                    _ => false
                };
                if (!air) Assert(Abs(row - ground) <= 1, $"{key} sole drift at {i}");
                else if (Min(m.left.lift, m.right.lift) > 28)
                    Assert(row <= ground - 3, $"{key} feet did not clear the ground at {i}");
            }
            if (key is "hop" or "cheer") Assert(highest > 30, key + " missing jump");
        }
        strip.Save("legs-landings");
        Console.WriteLine($"PASS legs · {index} hop, cheer, landing and tiptoe frames at 60 Hz");
    }
}
