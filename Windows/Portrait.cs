using System.Text.Json;
using System.Text.RegularExpressions;
using System.Windows.Media.Imaging;
using static System.Math;

namespace Darling;

// Draw directly from the repository's B plate and the build 41 joint outlines.
// Coordinates and pivots remain in the Mac source's 1064 x 1478 design space.
internal sealed partial class Portrait : FrameworkElement
{
    static readonly BitmapImage plate = new(new Uri("pack://application:,,,/Portrait.png"));
    internal static BitmapSource Artwork => plate;
    static readonly Dictionary<string, Geometry> paths = LoadPaths();
    static readonly Dictionary<string, Brush> paints = new();
    static readonly Rect source = new(0, 0, 1064, 1478);
    static readonly Geometry hairMask = Geometry.Parse("M272,354 L529,261 764,351 C814,424 775,488 818,653 C840,807 807,834 790,923 L781,842 766,802 C749,926 774,1021 742,1032 L298,1057 C329,981 268,898 281,775 C285,701 329,657 316,515 Z");
    static readonly LinearGradientBrush underHair = new(new GradientStopCollection {
        new(Color.FromRgb(250,151,163),0),new(Color.FromRgb(194,80,104),.17),new(Color.FromRgb(145,50,75),.36),
        new(Color.FromRgb(181,71,92),.59),new(Color.FromRgb(151,56,81),.81),new(Color.FromRgb(231,120,141),.92),new(Color.FromRgb(255,171,179),1)}, 0);
    static Dictionary<string, Geometry> LoadPaths()
    {
        var result = new Dictionary<string, Geometry>();
        foreach (Match match in Regex.Matches(Hub.Source("Rig"), @"(\w+)\s*=\s*cut\((\[\[[\d,.\s\[\]]+\]\])\)"))
        {
            var rows = JsonSerializer.Deserialize<double[][]>(match.Groups[2].Value)!;
            var shape = new StreamGeometry();
            using (var c = shape.Open())
            {
                c.BeginFigure(new Point(rows[0][0], rows[0][1]), true, true);
                foreach (var p in rows.Skip(1))
                {
                    var end = new Point(p[^2], p[^1]);
                    if (p.Length == 6) c.BezierTo(new Point(p[0], p[1]), new Point(p[2], p[3]), end, true, true);
                    else if (p.Length == 4) c.QuadraticBezierTo(new Point(p[0], p[1]), end, true, true);
                    else c.LineTo(end, true, true);
                }
            }
            shape.Freeze(); result.Add(match.Groups[1].Value, shape);
        }
        if (result.Count != 11 || plate.PixelWidth != 1064 || plate.PixelHeight != 1478) throw new InvalidDataException("原画与图层不匹配");
        return result;
    }
    static Brush Paint(string hex)
    {
        if (!paints.TryGetValue(hex, out var p)) paints.Add(hex, p = Ui.Brush("#" + hex));
        return p;
    }
    static Pen Line(string color, double width) => new(Paint(color), width) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
    static void Rotate(DrawingContext g, double x, double y, double angle) => g.PushTransform(new RotateTransform(angle * 180 / PI, x, y));
    // Precut once. Keeping only the bounding box avoids repeated full-size resampling.
    static readonly Dictionary<string, (RenderTargetBitmap Image, Rect Bounds)> cache = new();
    static void Draw(DrawingContext dc, string key)
    {
        if (!cache.TryGetValue(key, out var layer))
        {
            var bounds = paths[key].Bounds; bounds.Inflate(2, 2);
            var visual = new DrawingVisual();
            RenderOptions.SetBitmapScalingMode(visual, BitmapScalingMode.HighQuality);
            const double scale = .68;
            using (var c = visual.RenderOpen())
            {
                c.PushTransform(new ScaleTransform(scale, scale));
                c.PushTransform(new TranslateTransform(-bounds.Left, -bounds.Top));
                Cut(c, key); c.Pop(); c.Pop();
            }
            var bitmap = new RenderTargetBitmap((int)Ceiling(bounds.Width * scale), (int)Ceiling(bounds.Height * scale), 96, 96, PixelFormats.Pbgra32);
            bitmap.Render(visual); bitmap.Freeze();
            bounds.Size = new Size(bitmap.PixelWidth / scale, bitmap.PixelHeight / scale);
            cache.Add(key, layer = (bitmap, bounds));
        }
        dc.DrawImage(layer.Image, layer.Bounds);
    }
    public Portrait() { RenderOptions.SetBitmapScalingMode(this, BitmapScalingMode.HighQuality); }
    static void Cut(DrawingContext g, string key)
    {
        g.PushClip(paths[key]); g.DrawImage(plate, source);
        if (key == "hair") g.DrawGeometry(underHair, null, hairMask);
        if (key == "coat")
        {
            g.DrawGeometry(Paint("B42D37"), null, Geometry.Parse("M379,634 L415,607 446,682 Q475,755 470,808 L411,823 385,741Z M411,843 L453,846 470,859 452,897 406,900Z"));
            g.DrawRectangle(Paint("392832"), null, new Rect(411, 813, 70, 44));
            g.DrawGeometry(Paint("EFAF93"), Line("30121C", 4), Geometry.Parse("M455,577 L461,502 552,509 550,595 529,612 516,599Z"));
        }
        g.Pop();
    }
    static void Leg(DrawingContext g, Motion m, bool left)
    {
        var f = left ? m.left : m.right;
        if (f.forward <= 0)
        {
            StandingLeg(g, m, left, f);
            return;
        }
        var leg = StrideLeg.Solve(m, left);
        if (leg.Profile < 1)
        {
            // Register both boot surfaces at the same ankle, including
            // when a jump interrupts a run with the foot already pitched.
            var shift = leg.Ankle - StrideLeg.RotatedHinge(left, f.toe);
            f.travel = shift.X; f.lift = -shift.Y;
            g.PushOpacity(Min(1, 2 * (1 - leg.Profile)));
            StandingLeg(g, m, left, f);
            g.Pop();
            g.PushOpacity(Min(1, 2 * leg.Profile));
        }
        DrawStride(g, m, left, leg);
        if (leg.Profile < 1) g.Pop();
    }
    static void StandingLeg(DrawingContext g, Motion m, bool left, Motion.Foot f)
    {
        double side = left ? -1 : 1, x = left ? 402 : 635, y = left ? 1232 : 1236;
        var hip = new Point((left ? 474 : 626) + m.hipsX, 980 + m.hipsY);
        var ankle = new Point(x + f.travel, y - f.lift);
        var knee = new Point((left ? 445 : 619) + f.travel * .42 + m.hipsX * .45 + side * .13 * Max(0, m.hipsY), hip.Y + (ankle.Y - hip.Y) * .56);
        Point Rim(double a, double b) => Motion.Rotate(new Point(a, b), x, y, f.toe) + new Vector(f.travel, -f.lift);
        var inner = Rim(left ? 442 : 590, left ? 1248 : 1247);
        var shape = new StreamGeometry();
        using (var c = shape.Open())
        {
            c.BeginFigure(new Point(hip.X + side * 75, hip.Y), true, true);
            c.BezierTo(new(knee.X + 46 * side, knee.Y + 32), new(knee.X + 46 * side, knee.Y - 26), Rim(left ? 360 : 680, left ? 1229 : 1236), true, true);
            c.LineTo(inner, true, true);
            c.BezierTo(new(knee.X - 46 * side, knee.Y - 11), new(knee.X - 46 * side, knee.Y + 19), new(hip.X - side * 69, hip.Y), true, true);
        }
        g.DrawGeometry(Stocking(hip, ankle, 0), Line("1C131B", 6), shape);
        var shade = new StreamGeometry();
        using (var c = shade.Open())
        {
            c.BeginFigure(new(hip.X - side * 54, hip.Y), true, true);
            c.LineTo(new(knee.X - side * 37, knee.Y), true, false);
            c.LineTo(new(inner.X + side * 13, inner.Y), true, false);
            c.LineTo(inner, true, false);
            c.LineTo(new(hip.X - side * 94, hip.Y), true, false);
        }
        g.PushClip(shape); g.DrawGeometry(Paint("4F130E1B"), null, shade); g.Pop();
        g.PushTransform(new TranslateTransform(f.travel, -f.lift)); Rotate(g, x, y, f.toe); Draw(g, left ? "bootL" : "bootR"); g.Pop(); g.Pop();
    }
    static void Face(DrawingContext g, Motion m, string action)
    {
        Draw(g, "head");
        Expression(g, m, action);
        if (m.music > 0) AccessoryArt.Headset(g, m.music, m.clock);
    }
    public string Edge = "";
    public EdgePose? EdgeView;
    double Reveal => EdgeView is not { } moving ? (Edge == "" ? 1 : 0)
        : moving.Edge == "top" ? (moving.Angle == 0 ? 1 : 0) : Motion.Smooth(8 * moving.Open);
    public Motion? Pose;
    public string Action = "";
    public double Phase, PatSide = 1;
    static readonly byte[] alpha = HeadMask();
    static byte[] HeadMask()
    {
        var bytes = new byte[1064 * 511 * 4];
        new FormatConvertedBitmap(plate, PixelFormats.Pbgra32, null, 0)
            .CopyPixels(new Int32Rect(0, 0, 1064, 511), bytes, 1064 * 4, 0);
        return bytes;
    }
    public double Unit => EdgeView?.Scale ?? Edge switch
    {
        "left" or "right" => Min(ActualWidth / 700, ActualHeight / 1030),
        "top" or "bottom" => Min(ActualWidth / 1030, ActualHeight / 700),
        _ => Min(ActualWidth / 1220, ActualHeight / 1710)
    };
    public double StrokeDistance => Clamp((Pose?.bed > .1 ? .65 : 1) * Unit * 1435 * 28 / 242, 14, 52);

    Matrix Stage(Motion m)
    {
        double s = Unit;
        var matrix = Matrix.Identity;
        if (EdgeView is { } moving)
        {
            // Fade the pendulum in about the actual grab. A fully tucked
            // face stays stable when the pointer moves along a boundary.
            double swing = m.Carry.Angle * Motion.Smooth((moving.Open - .58) / .42);
            if (swing != 0)
                matrix.RotateAt(swing * 180 / PI, m.Carry.Grip.X, m.Carry.Grip.Y);
            return matrix * moving.Map;
        }
        if (Edge == "")
        {
            if (m.bed == 0) matrix = m.Carry.Transform;
            matrix.Scale(s, s); matrix.Translate(ActualWidth / 2 - 502 * s, ActualHeight / 2 - 630 * s);
            return matrix;
        }
        var depth = EdgePose.Depth(Edge) - m.ribOffset * .94 / .80 - (Action == "pat" ? 11 * m.fond : 0)
            - (Action == "land" ? 29 * Sin(Phase * 2 * PI) * Pow(1 - Phase, 2) * (Edge is "left" or "right" ? 1 : 1.8) : 0);
        matrix.Translate(-520, -depth);
        matrix.Rotate((EdgePose.Turn(Edge) +
            (Action == "pat" ? .48 * m.headTilt : 0)) * 180 / PI);
        matrix.Scale(s, s);
        matrix.Translate(Edge == "left" ? 0 : Edge == "right" ? ActualWidth : ActualWidth / 2, Edge == "top" ? 0 : Edge == "bottom" ? ActualHeight : ActualHeight / 2);
        return matrix;
    }
    static Matrix Bed(Motion m)
    {
        var matrix = BedArt.Transform(m.bed, Skull(m), m.clock);
        if (m.bed > 0 && m.Carry.Angle != 0)
            matrix.RotateAt(m.Carry.Angle * (1 - Motion.Smooth(m.bed / .36)) * 180 / PI, m.Carry.Grip.X, m.Carry.Grip.Y);
        return matrix;
    }
    static Matrix Skull(Motion m)
    {
        var matrix = Matrix.Identity;
        matrix.RotateAt(m.headTilt * 180 / PI, 508, 578);
        matrix.RotateAt(m.roll * 180 / PI, 540, 991);
        matrix.Translate(m.hipsX, m.hipsY + m.ribOffset);
        return matrix;
    }
    internal Matrix HeadTransform()
    {
        var m = Pose!;
        return Reveal <= 0 ? Stage(m) : Skull(m) * Bed(m) * Stage(m);
    }
    public Point StagePoint(Point point)
    {
        var inverse = Stage(Pose!); inverse.Invert(); return inverse.Transform(point);
    }
    public Point CandyPoint(Motion m) =>
        Motion.Rotate(m.Candy(), 540, 991, m.roll) + new Vector(m.hipsX, m.hipsY + m.ribOffset);
    public Point Landmark(Point local)
    {
        if (Pose == null || Unit <= 0) return default;
        var inverse = HeadTransform(); inverse.Invert(); return inverse.Transform(local);
    }
    public bool OnHead(Point local, out Point sourcePoint)
    {
        sourcePoint = default;
        if (Pose == null || Unit <= 0 || !new Rect(RenderSize).Contains(local)) return false;
        sourcePoint = Landmark(local);
        return sourcePoint.X is >= 190 and <= 822 && sourcePoint.Y is >= 13 and <= 510 &&
               alpha[((int)sourcePoint.Y * 1064 + (int)sourcePoint.X) * 4 + 3] > 30;
    }
    void Hearts(DrawingContext g, double Phase, double PatSide)
    {
        for (int n = 0; n < 3; n++)
        {
            double u = (Phase - .125 - n * .105) / .655;
            if (u <= 0 || u >= 1) continue;
            double offset = Edge == "" ? (n == 0 ? -392 : n == 1 ? 413 : -312) : (n == 0 ? -353 : n == 1 ? 349 : -264);
            double r = (n == 0 ? 39 : n == 1 ? 32 : 23) * Min(1, 5 * u);
            double x = 512 + PatSide * (offset + Sin(5 * u) * 19), y = (n == 0 ? 310 : n == 1 ? 338 : 180) - 182 * u;
            g.PushTransform(new TranslateTransform(x, y)); Rotate(g, 0, 0, n == 1 ? .18 : -.17);
            g.PushOpacity(Min(1, (1 - u) * 4) * Motion.Smooth(Min(Phase * 8.3, (1 - Phase) * 5.5)));
            var shape = new StreamGeometry();
            using (var c = shape.Open())
            {
                c.BeginFigure(new(0, r), true, true);
                c.BezierTo(new(-1.66 * r, -.1 * r), new(-.53 * r, -1.5 * r), new(0, -.46 * r), true, true);
                c.BezierTo(new(.53 * r, -1.5 * r), new(1.66 * r, -.1 * r), new(0, r), true, true);
            }
            g.DrawGeometry(Paint(n == 1 ? "FF8A9F" : "E54B6C"), Line("FFFAF6", 5), shape);
            g.Pop(); g.Pop(); g.Pop();
        }
    }
    void OrnamentLayer(DrawingContext g, Motion m, string key, double phase, double side, double bed)
    {
        if (key == "butterfly")
        {
            var candy = Motion.Rotate(m.Candy(), 540, 991, m.roll) + new Vector(m.hipsX, m.hipsY + m.ribOffset);
            AccessoryArt.Butterfly(g, phase, Motion.Butterfly(phase, candy));
        }
        if (key is "sleepy" or "wake" or "grumpyWake") BedArt.Dozing(g, m, key, phase, bed);
        ActionArt.Draw(g, m, key, phase);
        if (key == "music") AccessoryArt.Music(g, phase);
        if (key == "pat") Hearts(g, phase, side);
    }
    public event System.Action? Painted;
    protected override void OnRender(DrawingContext g) { RenderPose(g); Painted?.Invoke(); }
    public void RenderPose(DrawingContext g)
    {
        if (ActualWidth <= 0 || ActualHeight <= 0) return;
        var m = Pose;
        if (m == null) return;
        g.PushClip(new RectangleGeometry(new Rect(RenderSize)));
        g.PushTransform(new MatrixTransform(Stage(m)));
        double reveal = Reveal;
        if (reveal < 1)
        {
            Draw(g, "hair"); Face(g, m, Action);
            if (Action == "pat") Hearts(g, Phase, PatSide);
            if (reveal <= 0) { g.Pop(); g.Pop(); return; }
            g.PushOpacity(reveal);
        }
        if (m.bed > 0)
        {
            BedArt.Back(g, m.bed, m.clock);
            g.PushClip(BedArt.Clip(m.bed));
            g.PushTransform(new MatrixTransform(Bed(m)));
        }
        g.PushTransform(new TranslateTransform(m.hipsX, m.hipsY + m.ribOffset)); Rotate(g, 540, 991, m.roll);
        Rotate(g, 508, 578, m.headTilt);
        BedArt.Hair(g, m, () => Draw(g, "hair"));
        g.Pop(); g.Pop(); g.Pop();
        Leg(g, m, m.heading <= 0); Leg(g, m, m.heading > 0);
        g.PushTransform(new TranslateTransform(m.hipsX, m.hipsY + m.ribOffset)); Rotate(g, 540, 991, m.roll);
        UpperBody(g, m, Action, Unit);
        g.Pop(); g.Pop();
        if (m.bed > 0)
        {
            g.Pop(); g.Pop();
            BedArt.Front(g, m.bed, m.clock);
        }
        if (m.Fading != null)
        {
            foreach (var item in m.Fading)
            {
                g.PushOpacity(item.Opacity);
                OrnamentLayer(g, m, item.Key, item.Phase, item.Side, item.Bed);
                g.Pop();
            }
        }
        OrnamentLayer(g, m, Action, Phase, PatSide, m.bed);
        if (reveal < 1) g.Pop();
        g.Pop(); g.Pop();
    }
}
