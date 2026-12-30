using System.Text.Json;
using System.Text.RegularExpressions;
using System.Windows.Media.Imaging;
using static System.Math;

namespace Darling;

// Draw directly from the repository's B plate and the build 41 joint outlines.
// Coordinates and pivots remain in the Mac source's 1064 x 1478 design space.
internal sealed class Portrait : FrameworkElement
{
    static readonly BitmapImage plate = new(new Uri("pack://application:,,,/Portrait.png"));
    static readonly Dictionary<string, Geometry> paths = LoadPaths();
    static readonly Dictionary<string, Brush> paints = new();
    static readonly Rect source = new(0, 0, 1064, 1478);
    static readonly Geometry lid = Geometry.Parse("M -1,-5 C45,-18 131,-25 166,34 L166,77 C146,98 98,91 43,89 Q -3,55 0,-5 Z");
    static readonly Geometry opening = Geometry.Parse("M 5,0 C50,-5 124,-1 158,43 C121,94 18,86 5,0 Z");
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
    static void Eye(DrawingContext g, Motion m, bool left, bool wink)
    {
        double amount = Clamp((!left && wink ? 0 : m.lids) / .96, 0, 1);
        if (left) g.PushTransform(new TranslateTransform(370, 368));
        else g.PushTransform(new MatrixTransform(-.78, -.12, 0, .94, 742, 408));
        var delta = new Vector((left ? 1 : -1) * m.look.X * 10, m.look.Y * 5);
        if (delta.Length > .05)
        {
            g.PushClip(opening);
            g.DrawRectangle(Paint("FFFBF8"), null, new Rect(0, -10, 168, 121));
            g.PushTransform(new TranslateTransform(delta.X, delta.Y));
            if (left) g.PushTransform(new TranslateTransform(-370, -368));
            else { var mat = new Matrix(-.78, -.12, 0, .94, 742, 408); mat.Invert(); g.PushTransform(new MatrixTransform(mat)); }
            Draw(g, "head"); g.Pop(); g.Pop(); g.Pop();
        }
        if (amount > 0)
        {
            g.PushOpacity(Min(1, amount * 1.6)); g.DrawGeometry(Paint("FCE4D6"), null, lid);
            var k = new StreamGeometry();
            using (var c = k.Open())
            {
                c.BeginFigure(new Point(12, 2 + 32 * amount), false, false);
                c.BezierTo(new(48, 56 * amount), new(110, 69 * amount), new(149, 43 + 14 * amount), true, true);
            }
            g.DrawGeometry(null, Line("26131D", 9), k); g.Pop();
        }
        g.Pop();
    }
    static void Face(DrawingContext g, Motion m, string action)
    {
        Draw(g, "head");
        Eye(g, m, true, action == "wink"); Eye(g, m, false, action == "wink");
        if (m.cheeks > 0 || m.puff > 0)
        {
            g.PushOpacity(Clamp(.52 * m.cheeks + m.puff, 0, 1));
            foreach (Point p in new[] { new Point(436, 475), new Point(674, 495) })
                g.DrawEllipse(Paint("FFA795"), null, p, 38 + 18 * m.puff, 19 + 18 * m.puff);
            g.Pop();
        }
        if (m.lip > 0)
        {
            g.PushOpacity(Clamp(m.lip, 0, 1)); g.DrawEllipse(Paint("FCE4D6"), null, new Point(546, 530), 59, 32);
            var lip = new StreamGeometry();
            using (var c = lip.Open())
            {
                c.BeginFigure(new Point(511, 523), false, false);
                c.QuadraticBezierTo(new(545, 548 - m.frown * 31), new(580, 531), true, true);
            }
            g.DrawGeometry(null, Line("542630", 5), lip);
            if (m.yawn > .05) g.DrawEllipse(Paint("923546"), null, new Point(546, 530), 20 * m.yawn, 23 * m.yawn);
            g.Pop();
        }
        if (m.music > 0)
        {
            g.PushOpacity(Clamp(m.music, 0, 1));
            foreach (int x in new[] { 279, 786 })
            {
                g.DrawEllipse(Paint("462F41"), Line("281829", 7), new Point(x, 430), 54, 95);
                g.DrawEllipse(Paint("D9516F"), Line("FCB9BD", 6), new Point(x, 430), 37, 71);
            }
            g.Pop();
        }
    }
    public string Edge = "";
    public Motion? Pose;
    public string Action = "";
    public double Phase;
    protected override void OnRender(DrawingContext g) { RenderPose(g); }
    public void RenderPose(DrawingContext g)
    {
        if (ActualWidth <= 0 || ActualHeight <= 0) return;
        var m = Pose;
        if (m == null) { g.DrawImage(plate, new Rect(0, 0, ActualWidth, ActualHeight)); return; }
        g.PushClip(new RectangleGeometry(new Rect(RenderSize)));
        if (Edge != "")
        {
            bool side = Edge is "left" or "right";
            double scale = Min(ActualWidth / (side ? 700 : 1030), ActualHeight / (side ? 1030 : 700));
            g.PushTransform(new TranslateTransform(Edge == "left" ? 0 : Edge == "right" ? ActualWidth : ActualWidth / 2, Edge == "top" ? 0 : Edge == "bottom" ? ActualHeight : ActualHeight / 2));
            g.PushTransform(new ScaleTransform(scale, scale));
            Rotate(g, 0, 0, (Edge switch { "left" => 1.02, "right" => -1.30, "top" => PI - .16, _ => -.085 }) + .48 * m.headTilt);
            g.PushTransform(new TranslateTransform(-520, -558 + m.ribOffset));
            Draw(g, "hair"); Face(g, m, Action);
            g.Pop(); g.Pop(); g.Pop(); g.Pop(); g.Pop(); return;
        }
        double s = Min(ActualWidth / 1220, ActualHeight / 1710);
        g.PushTransform(new TranslateTransform(ActualWidth / 2 - 510 * s, ActualHeight / 2 - 640 * s));
        g.PushTransform(new ScaleTransform(s, s));
        if (m.bed > 0)
        {
            g.PushOpacity(m.bed);
            g.DrawRoundedRectangle(Paint("333551"), null, new Rect(-18, 468, 1092, 950), 175, 175);
            g.DrawEllipse(Paint("FFEBBD"), null, new Point(180, 642), 102, 102);
            g.DrawEllipse(Paint("333551"), null, new Point(224, 606), 92, 90);
            g.DrawRoundedRectangle(Paint("FBE4E4"), null, new Rect(40, 1090, 990, 285), 110, 110); g.Pop();
            g.PushTransform(new TranslateTransform(0, 360 * m.bed));
            g.PushTransform(new ScaleTransform(1 - .36 * m.bed, 1 - .36 * m.bed, 520, 720));
            Rotate(g, 520, 720, -PI * .5 * m.bed);
        }
        g.PushTransform(new TranslateTransform(m.hipsX, m.hipsY + m.ribOffset)); Rotate(g, 540, 991, m.roll);
        Rotate(g, 508, 578, m.headTilt); Rotate(g, 510, 412, m.hair * .43); Draw(g, "hair"); g.Pop(); g.Pop(); g.Pop(); g.Pop();
        Leg(g, m, true); Leg(g, m, false);
        g.PushTransform(new TranslateTransform(m.hipsX, m.hipsY + m.ribOffset)); Rotate(g, 540, 991, m.roll);
        Draw(g, "coat");
        if (m.cover < .4) Arm(g, m, true);
        Rotate(g, 508, 578, m.headTilt); Face(g, m, Action); g.Pop();
        if (m.cover >= .4) Arm(g, m, true);
        Arm(g, m, false);
        if (Action == "butterfly")
        {
            var p = Motion.Butterfly(Phase, m.Candy());
            foreach (double sign in new[] { -1, 1 })
            {
                double w = 15 + 12 * Sin(Phase * 159);
                g.DrawEllipse(Paint("90E4ED"), Line("30446B", 5), p + new Vector(w * sign, -14), w, 33);
                g.DrawEllipse(Paint("709EDE"), Line("30446B", 4), p + new Vector(w * .8 * sign, 19), w * .8, 16);
            }
        }
        g.Pop(); g.Pop();
        if (m.bed > 0)
        {
            g.Pop(); g.Pop(); g.Pop(); g.PushOpacity(m.bed);
            g.DrawRoundedRectangle(Paint("DAC8EB"), Line("FFF1EE", 12), new Rect(480, 898, 590, 524), 120, 120); g.Pop();
        }
        if (Action == "stars")
        {
            for (int i = 0; i < 3; i++)
            {
                var t = (Phase * 1.8 + i / 3.0) % 1;
                var p = new Point(1080 - 1190 * t, -130 + 490 * t);
                g.DrawLine(Line("FFA855", 9), p, p + new Vector(150, -62));
                g.DrawEllipse(Paint("FFE1A0"), Line("FFF5D6", 6), p, 23, 23);
            }
        }
        g.Pop(); g.Pop(); g.Pop();
    }
}
