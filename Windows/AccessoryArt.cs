using System.Windows.Media.Imaging;
using static System.Math;

namespace Darling;

// Artwork in the original 1064 × 1478 plate's coordinate system. The headset
// rotates with the head, while the butterfly moves in the candy's local space.
internal static class AccessoryArt
{
    static Color ColorOf(int rgb, double opacity = 1) => Color.FromArgb((byte)Round(255 * opacity),
        (byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb);
    static SolidColorBrush Ink(int rgb, double opacity = 1)
    {
        var brush = new SolidColorBrush(ColorOf(rgb, opacity));
        brush.Freeze();
        return brush;
    }
    static Pen Line(int color, double width, double opacity = 1)
    {
        var pen = new Pen(Ink(color, opacity), width)
        {
            StartLineCap = PenLineCap.Round,
            EndLineCap = PenLineCap.Round,
            LineJoin = PenLineJoin.Round
        };
        pen.Freeze();
        return pen;
    }
    static DrawingGroup Drawing(Action<DrawingContext> draw)
    {
        var group = new DrawingGroup();
        using (var g = group.Open()) draw(g);
        group.Freeze();
        return group;
    }

    // Match Motion.playback: preserve the current blend when playback reverses
    // mid-fade. This channel is independent of the six-beat listening gesture.
    static bool playingTarget;
    static double fadeFrom, fadeStart;
    public static double AudioMix(bool playing, double clock)
    {
        double target = playingTarget ? 1 : 0;
        if (!SystemParameters.ClientAreaAnimation || clock < fadeStart)
        {
            playingTarget = playing;
            fadeStart = clock;
            return fadeFrom = playing ? 1 : 0;
        }
        double t = Motion.Smooth((clock - fadeStart) / (playingTarget ? .85 : .65));
        double current = fadeFrom + (target - fadeFrom) * t;
        if (playing != playingTarget)
        {
            playingTarget = playing;
            fadeFrom = current;
            fadeStart = clock;
        }
        return current;
    }

    static readonly Lazy<BitmapSource> headset = new(InkHeadset);
    public static void Headset(DrawingContext g, double amount, double clock)
    {
        if (amount <= 0) return;
        // One opacity for the inked accessory, never a separate fade for each
        // ring. clock is supplied for consistency with other head accessories.
        g.PushOpacity(Min(1, amount));
        g.DrawImage(headset.Value, new Rect(120, -40, 780, 612));
        g.Pop();
    }
    static BitmapSource InkHeadset()
    {
        var visual = new DrawingVisual();
        using (var g = visual.RenderOpen())
        {
            void Stroke(string path, int color, double width, double alpha = 1) =>
                g.DrawGeometry(null, Line(color, width, alpha), Geometry.Parse(path));
            void Paint(Geometry shape, int[] colors, double width = 4, int outline = 0x331524)
            {
                var gradient = new LinearGradientBrush
                {
                    StartPoint = new(0, 0),
                    EndPoint = new(.5, 1),
                    MappingMode = BrushMappingMode.RelativeToBoundingBox,
                    ColorInterpolationMode = ColorInterpolationMode.SRgbLinearInterpolation
                };
                for (int i = 0; i < colors.Length; i++)
                    gradient.GradientStops.Add(new(ColorOf(colors[i]), i / (double)(colors.Length - 1)));
                g.DrawGeometry(gradient, Line(outline, width), shape);
            }
            static Geometry Oval(double x, double y, double rx, double ry) => new EllipseGeometry(new(x, y), rx, ry);
            void Cup(double x, double y, double angle, double width, double height)
            {
                g.PushTransform(new TranslateTransform(x, y));
                g.PushTransform(new RotateTransform(angle * 180 / PI));
                g.PushTransform(new ScaleTransform(width, height));
                Paint(Geometry.Parse("M-35,-60 L-35,-118 -29,-131 5,-131 9,-62"), [0xfff5e6, 0xb48987, 0x693343]);
                Stroke("M-23,-123 L-23,-96", 0xfff3d9, 5);
                Stroke("M-34,-108 L6,-108", 0x491a2b, 4);
                Paint(Oval(17, 3, 66, 87), [0x93515a, 0x482130, 0x291527, 0x1a1120]);
                Stroke("M35,-75 Q84,-48 76,27", 0xb87570, 4, .6);
                Paint(Oval(-2, 0, 64, 82), [0xfff8ee, 0xf7d9cb, 0xa77b80, 0xffcbaa]);
                Paint(Oval(-11, -1, 55, 72), [0xff8996, 0xe43b4d, 0xb01d37, 0x641932], 3);
                Stroke("M-59,-11 C-56,-48 -30,-68 -7,-66", 0xfff2e6, 5);
                Stroke("M-24,-63 Q-15,-66 1,-66", 0xffffff, 3);
                Paint(Oval(-9, 1, 39, 53), [0x88253d, 0x56162d, 0xab243d], 3, 0xffd59b);
                Paint(Geometry.Parse("M-38,-14 L-17,-6 -9,-24 -2,-6 21,-14 8,5 -10,25 -25,6"),
                    [0xfff9ef, 0xffdda3, 0xf09765], 2, 0x721c36);
                Stroke("M-17,1 L-10,9 -2,1", 0xac3042, 4);
                Stroke("M-34,58 Q-8,76 19,53", 0xff8590, 3, .78);
                g.Pop(); g.Pop(); g.Pop();
            }

            // RigHeadset's clipping mask keeps the headband behind the horns,
            // tiara and foreground locks. Each yoke has its own perspective.
            g.PushTransform(new TranslateTransform(-120, 40));
            g.PushClip(Geometry.Parse("M128,-38 L898,-38 898,570 801,570 C783,494 811,411 806,332 " +
                "C802,253 790,219 776,174 C806,145 802,104 792,109 " +
                "L760,132 743,146 700,121 612,85 490,88 467,46 421,108 302,266 C311,370 321,471 367,570 L128,570 Z"));
            const string arc = "M248,382 C220,163 354,10 516,10 C687,10 812,146 818,378";
            const string crown = "M244,351 C223,151 355,4 516,4 C686,4 810,153 818,362";
            g.PushTransform(new TranslateTransform(6, 13));
            Stroke(arc, 0x752237, 43, .30);
            g.Pop();
            Stroke(arc, 0x2d1424, 42);
            Stroke(arc, 0x4f3544, 34);
            Stroke(crown, 0x2c1524, 27);
            Stroke(crown, 0x9e253c, 20);
            Stroke("M240,309 C245,139 368,1 512,1 C640,1 748,86 794,234", 0xe35562, 10);
            Stroke("M277,176 C318,85 394,20 488,6", 0xffdcd7, 5);
            Stroke("M564,7 Q624,12 684,59", 0xff9e9b, 4);
            Cup(815, 439, .045, -.68, .91);
            Cup(264, 433, -.105, 1, 1);
            g.Pop(); g.Pop();
        }
        var bitmap = new RenderTargetBitmap(780, 612, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(visual);
        bitmap.Freeze();
        return bitmap;
    }

    // The floating double eighth note belongs to the listening routine alone.
    // A fixed path avoids font substitutions on systems without symbol fonts.
    static readonly Lazy<DrawingGroup> musicNote = new(() => Drawing(g =>
        g.DrawGeometry(Ink(0xcc2e4f), Line(0xffffff, 4), Geometry.Parse(
            "M20,29 L72,15 V77 C72,92 47,96 44,85 C41,75 55,69 64,70 V37 L28,47 V89 " +
            "C28,105 1,107 1,96 C0,86 11,81 20,82 Z"))));
    public static void Music(DrawingContext g, double phase)
    {
        double intensity = Motion.Smooth(Min(phase * 4, (1 - phase) * 4));
        if (intensity <= 0) return;
        g.PushOpacity(intensity);
        g.PushTransform(new TranslateTransform(855, 123 + Sin(phase * 17) * 27));
        g.DrawDrawing(musicNote.Value);
        g.Pop(); g.Pop();
    }

    readonly record struct Key(double T, double X, double Y, double Dx, double Dy);
    static readonly Key[] approach = [
        new(0, 22, 358, 680, -2460),
        new(.10, 146, 61, 2110, -1890),
        new(.20, 464, -93, 3890, -190),
        new(.27, 745, -35, 3480, 1340),
        new(.34, 929, 138, 1440, 2550),
        new(.40, 958, 291, -890, 2290)
    ];
    static readonly Key[] depart = [
        new(.72, 930, 235, 980, -3420),
        new(.79, 900, 28, -2290, -2190),
        new(.86, 640, -90, -4390, -550),
        new(.93, 318, -69, -4010, 1470),
        new(1, 90, 83, -2300, 2130)
    ];
    // Hermite tangents are in plate units per unit of phase. The moving
    // endpoint is recomputed from the current wrist, including while perched.
    public static Point ButterflyCenter(double phase, Point candy)
    {
        double t = Clamp(phase, 0, 1);
        var perch = new Point(candy.X, candy.Y - 65);
        if (t >= .48 && t <= .66) return perch;
        var a = t < .48 ? approach[0] : new Key(.66, perch.X, perch.Y, 0, 0);
        var b = new Key(.48, perch.X, perch.Y, 0, 0);
        foreach (var key in t < .48 ? approach : depart)
        {
            if (key.T >= t) { b = key; break; }
            a = key;
        }
        double dt = b.T - a.T;
        if (dt <= 0) return new(a.X, a.Y);
        double u = Min(1, (t - a.T) / dt);
        double Segment(double p, double q, double v, double w) =>
            p + (q - p) * Motion.Smooth(u) + dt * u * (1 - u) * (v * (1 - u) - w * u);
        double flying = 1 - Motion.Smooth((t - .40) / .08) * Motion.Smooth((.72 - t) / .06);
        return new(Segment(a.X, b.X, a.Dx, b.Dx), Segment(a.Y, b.Y, a.Dy, b.Dy) + flying * 9 * Sin(52 * t));
    }

    const int butterflyInk = 0x392036;
    static readonly Lazy<DrawingGroup> wing = new(() => Drawing(g =>
    {
        void Shape(string profile, int color, int? outline = null, double width = 3.5) =>
            g.DrawGeometry(Ink(color), outline is int border ? Line(border, width) : null, Geometry.Parse(profile));
        const int edge = 0x3d2138;
        Shape("M2,1 C34,-9 70,-3 57,27 Q54,36 43,38 Q38,42 50,59 Q34,52 30,44 C11,51 4,29 2,1 Z", 0x314366, edge);
        Shape("M4,7 C37,3 55,4 49,21 Q46,29 41,30 Q35,37 31,35 C21,44 11,31 4,7 Z", 0x52d6d7);
        Shape("M7,6 Q31,17 35,24 Q19,20 12,17 Z", 0xfff3c6);
        Shape("M7,0 C11,-28 56,-54 76,-57 C93,-59 80,-26 76,-19 Q78,-7 65,-2 C57,18 24,22 7,12 Z", 0x283754, edge, 4);
        Shape("M8,2 C32,-32 61,-40 73,-43 C67,-28 55,-18 39,-12 Q56,-15 65,-12 C52,9 28,14 9,8 Z", 0x11b7c7);
        Shape("M10,0 C24,-23 51,-37 64,-38 C43,-21 34,-17 10,0 Z", 0xb0fff0);
        Shape("M7,5 Q29,-8 51,-8 C37,-1 28,5 7,5 Z", 0xfff5c6);
        Shape("M16,-19 C37,-42 67,-54 79,-53 C56,-48 32,-32 16,-19 Z", 0xffce79);
        var gold = Ink(0xffce79);
        g.DrawEllipse(gold, null, new(75, -33), 3, 3);
        g.DrawEllipse(gold, null, new(68, -21), 3.7, 3.7);
        g.DrawEllipse(gold, null, new(60, -6), 3.1, 3.1);
        g.DrawEllipse(gold, null, new(36, 42), 2.7, 2.7);
        g.DrawEllipse(gold, null, new(30.5, 27.5), 8.5, 8.5);
        g.DrawEllipse(Ink(0xe84b5e), null, new(30.5, 27.5), 5.5, 5.5);
    }));
    static readonly Lazy<DrawingGroup> body = new(() => Drawing(g =>
    {
        var ink = Ink(butterflyInk);
        var gold = Ink(0xffd891);
        g.DrawGeometry(null, Line(butterflyInk, 3), Geometry.Parse("M-2,-13 Q-4,-31 -15,-37 M2,-13 Q4,-31 15,-37"));
        g.DrawEllipse(ink, null, new(-15, -37), 3, 3);
        g.DrawEllipse(ink, null, new(15, -37), 3, 3);
        g.DrawEllipse(ink, null, new(0, 8.5), 5.5, 20.5);
        g.DrawEllipse(ink, null, new(0, -11.5), 8, 8.5);
        g.DrawEllipse(gold, null, new(0, 2.5), 2, 7.5);
        g.DrawEllipse(gold, null, new(-1.5, -14.5), 2.5, 2.5);
    }));
    static readonly Pen legs = Line(butterflyInk, 3);
    public static void Butterfly(DrawingContext g, double phase, Point center)
    {
        double t = phase;
        double fade = Motion.Smooth(t / .075) * Motion.Smooth((.97 - t) / .097);
        if (fade <= 0) return;
        double rest = Motion.Smooth((t - .445) / .050) * Motion.Smooth((.673 - t) / .050);
        double flying = 1 - rest;
        double steering = t < .55 ? .45 - .88 * Motion.Smooth((t - .31) / .125)
                                : .40 - .94 * Motion.Smooth((t - .691) / .117);
        double bank = flying * (steering + .072 * Sin(33 * t));
        double stroke = 2 * PI * (17.4 * t + .13 * Sin(19 * t));
        double fold = flying * (.63 + .59 * Cos(stroke)) + rest * (.55 + .26 * Cos(31 * t));
        double tilt = Sin(fold) * (.19 * bank + .04);
        double feet = Motion.Smooth((t - .439) / .041) * Motion.Smooth((.701 - t) / .041);
        g.PushTransform(new TranslateTransform(center.X, center.Y));
        if (fade < 1) g.PushOpacity(fade);
        // Feet stay in contact while the body banks independently.
        if (feet > 0)
            for (int side = -1; side <= 1; side += 2)
            {
                var joint = new Point(13 * side, 16 + 6 * feet);
                g.DrawLine(legs, new(2 * side, 9), joint);
                g.DrawLine(legs, joint, new(9 * side, 19 + 15 * feet));
            }
        g.PushTransform(new RotateTransform(bank * 180 / PI));
        for (int side = -1; side <= 1; side += 2)
        {
            g.PushTransform(new MatrixTransform(side * Cos(fold) + tilt, -.38 * Sin(fold), 0, 1, 0, 0));
            g.DrawDrawing(wing.Value);
            g.Pop();
        }
        g.DrawDrawing(body.Value);
        g.Pop();
        if (fade < 1) g.Pop();
        g.Pop();
    }
}
