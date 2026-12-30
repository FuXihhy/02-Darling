using System.Windows.Media.Imaging;
using static System.Math;

namespace Darling;

internal static partial class Hub
{
    // Render grips including the outer locks, candy and low boots at the same
    // sampling rates as the macOS CarryCheck. Test the outer alpha, not just
    // the transformed control points. Only runs with the extended render pass.
    static void CheckCarryPixels()
    {
        int count = 0;
        foreach (int height in new[] { 120, 242, 520 })
        {
            double scale = height / 1435d;
            var size = new Size(1220 * scale, 1710 * scale);
            var art = new Portrait(); art.Measure(size); art.Arrange(new Rect(size));
            var targets = new[] { 1, 2 }.Select(z => new RenderTargetBitmap((int)Ceiling(size.Width * z),
                (int)Ceiling(size.Height * z), 96 * z, 96 * z, PixelFormats.Pbgra32)).ToArray();
            var pixels = new int[targets[1].PixelHeight * targets[1].PixelWidth];
            foreach (var grip in new Point[] { new(502, 220), new(180, 403), new(773, 226), new(742, 581), new(387, 768), new(152, 940), new(589, 1328) })
                foreach (int sign in new[] { -1, 1 })
                {
                    var swing = new CarrySwing(grip, 242, 0);
                    var hand = new PoseHandoff();
                    for (int i = 1; i <= 30; i++)
                    {
                        double time = i / 60d;
                        if (i <= 16) swing.Move(new Vector(sign * 48, 0), time);
                        if (i == 17) swing.Release(time);
                        var carry = swing.Sample(time);
                        string key = i >= 17 ? "land" : "lifted";
                        double phase = (i >= 17 ? time - 17d / 60 : time) / Duration(key);
                        var input = new PoseSample(key, phase, Duration(key), time, default, 0, 0, false, 1, carry);
                        art.Action = key; art.Phase = phase; art.Pose = hand.Sample(input, i >= 17 ? 2 : 1, true);
                        Assert((art.StagePoint(new Point(size.Width * .5 + (grip.X - 502) * scale, size.Height * .5 + (grip.Y - 630) * scale)) - grip).Length < .001, "carry inverse");
                        art.InvalidateVisual();
                        var target = targets[i % 2 == 0 ? 1 : 0]; target.Clear(); target.Render(art);
                        int w = target.PixelWidth, h = target.PixelHeight;
                        target.CopyPixels(pixels, w * 4, 0);
                        bool Solid(int x, int y) => (uint)pixels[y * w + x] >> 24 > 24;
                        for (int x = 0; x < w; x++)
                            if (Solid(x, 0) || Solid(x, h - 1)) throw new InvalidDataException($"Vertical clip at {height} grip {grip} dir {sign} frame {i} x {x} radians {carry.Angle}");
                        for (int y = 0; y < h; y++)
                            if (Solid(0, y) || Solid(w - 1, y)) throw new InvalidDataException($"Horizontal clip at {height} grip {grip} dir {sign} frame {i} y {y} radians {carry.Angle}");
                        count++;
                    }
                    Assert(swing.Sample(.65).Angle == 0 && !swing.Active, "carry release failed to settle");
                }
        }
        Console.WriteLine($"PASS carry pixels · {count} clear alpha borders and fixed grips · 120/242/520 · 1x/2x");
    }

    // The native test exercises the same drag, placement and release handler
    // used by MouseMove. Only its physical cursor samples are supplied here.
    static async Task CheckLiveCarry()
    {
        var before = PetBounds;
        Play(""); handoff.Reset(); Frame();
        grab = new Point(actor.ActualWidth * .5, actor.ActualHeight * .26);
        sourceGrip = actor.StagePoint(grab);
        var origin = actor.PointToScreen(grab);
        pressed = origin;
        double dpi = VisualTreeHelper.GetDpi(actor).DpiScaleX;
        O.Frozen = true; DragTo(origin + new Vector(35, 0));
        Assert(!dragging && before == PetBounds, "locked movement");
        O.Frozen = false;
        DragTo(origin + new Vector(2 * dpi, 0));
        Assert(!dragging, "accidental drag below threshold");
        for (int i = 1; i <= 16; i++)
        {
            DragTo(origin + new Vector(i * 7.5 * dpi, 0));
            await Task.Delay(12);
        }
        Assert(Abs(PetBounds.Left - before.Left - 120) < 2 && action == "lifted", "real window position during drag");
        double trail = actor.Pose!.Carry.Angle;
        if (AnimatedIdle) Assert(trail > .03, "no visible pendulum");
        await Task.Delay(275);
        double rebound = actor.Pose!.Carry.Angle;
        if (AnimatedIdle) Assert(rebound < 0, "no visible rebound");
        for (int i = 1; i <= 14; i++)
        {
            DragTo(origin + new Vector((120 - i * 7.5) * dpi, 0));
            await Task.Delay(12);
        }
        pressed = null; DropCarry();
        var drop = PetBounds; await Task.Delay(35);
        double residual = actor.Pose!.Carry.Angle;
        if (AnimatedIdle) Assert(residual < 0, "abrupt release");
        await Task.Delay(455);
        Assert(actor.Pose!.Carry.Angle == 0 && action == "" && drop == PetBounds && !dragging, "settled position");
        Console.WriteLine($"PASS desktop carry · lock / drag / stop / reverse / release · angle {trail * 180 / PI:F2} / {rebound * 180 / PI:F2} / {residual * 180 / PI:F2} / 0 deg");
    }
}
