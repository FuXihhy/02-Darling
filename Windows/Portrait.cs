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
        double side = left ? -1 : 1, x = left ? 402 : 635, y = left ? 1232 : 1236;
        var hip = new Point((left ? 474 : 626) + m.hipsX, 980 + m.hipsY);
        var ankle = new Point(x + f.travel, y - f.lift);
        var knee = new Point((left ? 445 : 619) + f.travel * .42 + m.hipsX * .45 + side * .13 * Max(0, m.hipsY), hip.Y + (ankle.Y - hip.Y) * .56);
        if (f.forward > 0)
        {
            var delta = ankle - hip;
            var bend = Sqrt(Max(0, 204 * 204 - delta.LengthSquared / 4)) / Max(1, delta.Length);
            knee = hip + delta * .5 + new Vector(delta.Y, -delta.X) * bend * f.bearing;
        }
        Point Rim(double a, double b) => Motion.Rotate(new Point(a, b), x, y, f.toe) + new Vector(f.travel, -f.lift);
        var shape = new StreamGeometry();
        using (var c = shape.Open())
        {
            c.BeginFigure(new Point(hip.X + side * 75, hip.Y), true, true);
            c.BezierTo(new(knee.X + 46 * side, knee.Y + 32), new(knee.X + 46 * side, knee.Y - 26), Rim(left ? 360 : 680, left ? 1229 : 1236), true, true);
            c.LineTo(Rim(left ? 442 : 590, left ? 1248 : 1247), true, true);
            c.BezierTo(new(knee.X - 46 * side, knee.Y - 11), new(knee.X - 46 * side, knee.Y + 19), new(hip.X - side * 69, hip.Y), true, true);
        }
        g.DrawGeometry(Paint("4E4248"), Line("1C131B", 6), shape);
        g.PushTransform(new TranslateTransform(f.travel, -f.lift)); Rotate(g, x, y, f.toe); Draw(g, left ? "bootL" : "bootR"); g.Pop(); g.Pop();
    }
    static void Arm(DrawingContext g, Motion m, bool left)
    {
        if (left)
        {
            Rotate(g, 401, 655, m.leftArm); Draw(g, "sleeveL");
            Rotate(g, 325, 757, m.leftElbow); Rotate(g, 389, 851, m.freeWrist);
            Draw(g, "fist"); g.Pop(); Draw(g, "cuffL"); g.Pop(); g.Pop();
        }
        else
        {
            Rotate(g, 604, 657, m.rightArm); Draw(g, "sleeveR");
            Rotate(g, 675, 766, m.rightElbow); Draw(g, "cuffR");
            Rotate(g, 761, 712, m.wrist); Draw(g, "hand");
            if (m.spin != 0)
            {
                Rotate(g, 741, 581, m.spin);
                g.PushClip(new EllipseGeometry(new Point(741, 581), 31, 31)); g.DrawImage(plate, source); g.Pop(); g.Pop();
            }
            g.Pop(); g.Pop(); g.Pop();
        }
    }
    static void Face(DrawingContext g, Motion m, string action)
    {
        Draw(g, "head");
        Expression(g, m, action);
        if (m.music > 0) AccessoryArt.Headset(g, m.music, m.clock);
    }
    public string Edge = "";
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
    public double Unit => Edge switch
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
        if (Edge == "")
        {
            matrix.Scale(s, s); matrix.Translate(ActualWidth / 2 - 502 * s, ActualHeight / 2 - 630 * s);
            return matrix;
        }
        var depth = (Edge == "right" ? 548 : Edge == "left" ? 555 : 558) - m.ribOffset - (Action == "pat" ? 11 * m.fond : 0);
        matrix.Translate(-520, -depth);
        matrix.Rotate(((Edge switch { "left" => 1.02, "right" => -1.30, "top" => PI - .16, _ => -.085 }) +
            (Action == "pat" ? .48 * m.headTilt : 0)) * 180 / PI);
        matrix.Scale(s, s);
        matrix.Translate(Edge == "left" ? 0 : Edge == "right" ? ActualWidth : ActualWidth / 2, Edge == "top" ? 0 : Edge == "bottom" ? ActualHeight : ActualHeight / 2);
        return matrix;
    }
    static Matrix Bed(Motion m) => BedArt.Transform(m.bed, Skull(m), m.clock);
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
        return Edge != "" ? Stage(m) : Skull(m) * Bed(m) * Stage(m);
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
    void Hearts(DrawingContext g)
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
    public event System.Action? Painted;
    protected override void OnRender(DrawingContext g) { RenderPose(g); Painted?.Invoke(); }
    public void RenderPose(DrawingContext g)
    {
        if (ActualWidth <= 0 || ActualHeight <= 0) return;
        var m = Pose;
        if (m == null) return;
        g.PushClip(new RectangleGeometry(new Rect(RenderSize)));
        g.PushTransform(new MatrixTransform(Stage(m)));
        if (Edge != "")
        {
            Draw(g, "hair"); Face(g, m, Action);
            if (Action == "pat") Hearts(g);
            g.Pop(); g.Pop(); return;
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
        Draw(g, "coat");
        if (m.cover < .4) Arm(g, m, true);
        Rotate(g, 508, 578, m.headTilt); TurningFace(g, m, Action, Unit); g.Pop();
        if (m.cover >= .4) Arm(g, m, true);
        Arm(g, m, false);
        if (Action == "butterfly") AccessoryArt.Butterfly(g, Phase, Motion.Butterfly(Phase, m.Candy()));
        g.Pop(); g.Pop();
        if (m.bed > 0)
        {
            g.Pop(); g.Pop();
            BedArt.Front(g, m.bed, m.clock);
        }
        BedArt.Dozing(g, m, Action, Phase);
        ActionArt.Draw(g, m, Action, Phase);
        if (Action == "music") AccessoryArt.Music(g, Phase);
        if (Action == "pat") Hearts(g);
        g.Pop(); g.Pop();
    }
}
