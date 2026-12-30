using static System.Math;

namespace Darling;

// Rig.swift uses a 204-unit thigh and shin. The standing boot pivots at
// its opening, but the stride rotates each piece about the actual ankle.
internal readonly record struct StrideLeg(Point Hip, Point Knee, Point Ankle, double Shaft, double Toe, double Profile)
{
    static Point Hinge(bool left) => new(left ? 378 : 635, 1320);
    public static Point RotatedHinge(bool left, double toe) =>
        Motion.Rotate(Hinge(left), left ? 402 : 635, left ? 1232 : 1236, toe);

    public static StrideLeg Solve(Motion m, bool left)
    {
        var f = left ? m.left : m.right;
        double side = left ? -1 : 1, t = f.forward, d = f.bearing;
        var hip = new Point(542 + side * (76 - 39 * t) + m.hipsX, 977 + m.hipsY);
        var hinge = Hinge(left);
        var ankle = new Point(hinge.X * (1 - t) + (542 + side * 39) * t + f.travel, hinge.Y - f.lift);
        // Bridge the two rotation centres over the first part of the
        // airborne turn. At full stride the Mac projection is unchanged.
        double profile = Motion.Smooth(t / .14);
        if (profile < 1) ankle += (RotatedHinge(left, f.toe) - hinge) * (1 - profile);
        var delta = ankle - hip;
        // The signed perpendicular to the hip–ankle line selects the
        // forward knee. Let the bend and hip lanes turn with each foot.
        double bend = Sqrt(Max(0, 204 * 204 - delta.LengthSquared / 4)) / Max(1, delta.Length);
        var knee = new Point((left ? 445 : 619) * (1 - t) + (hip.X + delta.X / 2) * t + d * delta.Y * bend,
            hip.Y + delta.Y * (.42 + .08 * t) - d * delta.X * bend);
        double shin = Atan2(knee.X - ankle.X, ankle.Y - knee.Y);
        double shaft = shin - (left ? .266 : 0);
        return new(hip, knee, ankle, shaft * profile + f.toe * (1 - profile), -side * 30 * (1 - t) + 53 * d, profile);
    }
}

internal sealed partial class Portrait
{
    static LinearGradientBrush Stocking(Point hip, Point ankle, double depth)
    {
        var (top, mid, end) = depth switch
        {
            > 0 => ("211921", "41353D", "30232E"),
            < 0 => ("251924", "5D5056", "41353D"),
            _ => ("231920", "584B50", "41353D")
        };
        static Color Tint(string name) => ((SolidColorBrush)Paint(name)).Color;
        return new LinearGradientBrush(new GradientStopCollection
        {
            new(Tint(top), 0), new(Tint(mid), depth == 0 ? .54 : .53), new(Tint(end), 1)
        }, hip, ankle)
        { MappingMode = BrushMappingMode.Absolute };
    }

    static Pen RoundStroke(string color, double width)
    {
        var pen = Line(color, width);
        pen.LineJoin = PenLineJoin.Round;
        pen.Freeze();
        return pen;
    }

    static void DrawStride(DrawingContext g, Motion m, bool left, StrideLeg leg)
    {
        var f = left ? m.left : m.right;
        var line = new StreamGeometry();
        using (var c = line.Open())
        {
            c.BeginFigure(leg.Hip, false, false);
            c.LineTo(leg.Knee, true, false);
            c.LineTo(leg.Ankle, true, false);
        }
        // A single round-joined stroke keeps the calf the same width even
        // with a tightly folded knee. Clip the inner shadow to this stroke.
        g.DrawGeometry(null, RoundStroke("1C131B", 95), line);
        var fill = line.GetWidenedPathGeometry(RoundStroke("1C131B", 84));
        g.DrawGeometry(Stocking(leg.Hip, leg.Ankle, (left ? -1 : 1) * f.bearing), null, fill);
        g.PushClip(fill);
        g.PushTransform(new TranslateTransform(-17 * f.bearing, 6));
        g.DrawGeometry(null, RoundStroke("4D211521", 83), line);
        g.Pop(); g.Pop();

        g.PushTransform(new TranslateTransform(leg.Ankle.X, leg.Ankle.Y));
        Rotate(g, 0, 0, leg.Shaft);
        g.PushTransform(new TranslateTransform(left ? -378 : -635, -1320));
        g.PushClip(new RectangleGeometry(new Rect(300, 1200, 420, 121)));
        Draw(g, left ? "bootL" : "bootR");
        g.Pop(); g.Pop(); g.Pop();

        Rotate(g, 0, 0, f.toe);
        g.DrawEllipse(Paint("EDE5E7"), Line("20141B", 4), new Point(0, 4), 40, 37);
        g.PushTransform(new ScaleTransform(leg.Toe < 0 ? -1 : 1, 1));
        double x = Abs(leg.Toe);
        g.DrawDrawing(x == 53 ? profileBoot ??= BootToe(53) : BootToe(x));
        g.Pop(); g.Pop(); g.Pop();
    }

    // The fully turned shoe is shared by both legs in either direction.
    // Only the projected length of the vamp changes during the turn.
    static DrawingGroup? profileBoot;
    static DrawingGroup BootToe(double x)
    {
        double front = 44 + x;
        var shoe = new DrawingGroup();
        using (var g = shoe.Open())
        {
            void Part(string color, FormattableString path, double width = 0) =>
                g.DrawGeometry(Paint(color), width == 0 ? null : RoundStroke("20141B", width),
                    Geometry.Parse(FormattableString.Invariant(path)));
            Part("493D47", $"M-48,52 L-49,84 C-46,94 -29,96 -21,89 L{x - 28},116 C{x - 11},126 {front - 10},127 {front},107 C{front + 3},100 {front + 1},83 {front - 3},76 Z", 5);
            Part("F18913", $"M-40,14 C-49,31 -49,51 -47,64 C-23,67 {x - 34},101 {x - 5},103 C{x + 9},106 {front - 1},100 {front},88 C{front - 1},75 {front - 4},73 {front - 13},64 L37,17 Z", 4);
            Part("FFF9E9", $"M{x + 8},98 C{x + 14},92 {x + 28},89 {x + 29},91 C{x + 28},94 {x + 16},98 {x + 8},98 Z");
            Part("EDE5E7", $"M-39,-3 C-40,6 -46,28 -44,45 C-43,55 {x - 39},85 {x - 11},88 C{x + 15},93 {front},80 {front - 9},70 C{front - 15},57 43,36 39,-3 Z", 3.5);
            g.DrawRectangle(Paint("EDE5E7"), null, new Rect(-37, -7, 74, 9));
            Part("D6C8CD", $"M-41,15 C-32,41 {x - 27},70 {x - 9},83 C-28,57 -44,53 -41,15 Z");
            Part("BEADB4", $"M-27,11 C-9,2 23,6 32,15 C18,12 -7,9 -20,15 Z");
            Part("FDFBFB", $"M-16,-13 L12,-10 -5,0 -23,2 Z");
            Part("FFFFFF", $"M-9,18 L14,17 7,26 -4,24 Z");
            Part("FFFFFF", $"M0,27 L9,25 {x + 15},58 {x - 8},59 Z");
            Part("FFFFFF", $"M{x - 12},64 C{x - 8},58 {x + 13},57 {x + 22},70 L{x + 4},78 Z");
        }
        shoe.Freeze();
        return shoe;
    }
}
