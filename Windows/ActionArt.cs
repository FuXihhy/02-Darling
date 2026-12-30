using static System.Math;

namespace Darling;

// Decorative strokes in Illustration.swift's unscaled, top-down drawing space.
// Every position is sampled from the action phase, including particles from past frames.
internal static class ActionArt
{
    private static Geometry Shape(string data)
    {
        var path = Geometry.Parse(data);
        path.Freeze();
        return path;
    }
    private static Pen Outline(Brush ink, double width)
    {
        var pen = new Pen(ink, width) { LineJoin = PenLineJoin.Round };
        pen.Freeze();
        return pen;
    }
    private static readonly Geometry breath = Shape("M88 1C58 7 -33 -5 -71 -17C-97 -22 -103 14 -63 12Q5 19 88 1Z");
    private static readonly Brush cream = Ui.Brush("#FFFCF4");
    private static readonly Pen breathEdge = Outline(Ui.Brush("#DB6A78"), 4);
    private static readonly Brush[] confetti = [Ui.Brush("#F16779"), Ui.Brush("#F6BC50"), Ui.Brush("#83DDCA")];
    private static readonly Geometry glint = Shape("M1 0L.240416306 .240416306L0 1L-.240416306 .240416306L-1 0L-.240416306 -.240416306L0 -1L.240416306 -.240416306Z");
    private static readonly Geometry spark = Shape("M0 -1Q0 0 1 0Q0 0 0 1Q0 0 -1 0Q0 0 0 -1Z");
    private static readonly Brush core = Ui.Brush("#FFFEF5"), white = Ui.Brush("#FFFFFD"), ivory = Ui.Brush("#FFFEE8");

    private sealed class Trail(string hotHex, string coolHex)
    {
        public readonly SolidColorBrush Hot = Ui.Brush(hotHex), Cool = Ui.Brush(coolHex);
        public readonly Pen Head = Outline(Ui.Brush(hotHex), .13), Tail = Outline(Ui.Brush(coolHex), .13);
        public readonly Brush Glow = MakeGlow(hotHex, coolHex);

        private static Brush MakeGlow(string hot, string cool)
        {
            var stops = new GradientStopCollection
            {
                new(Ui.Brush("#FFFFEF").Color, 0),
                new(Ui.Brush("#A3" + hot[1..]).Color, .31),
                new(Ui.Brush("#29" + cool[1..]).Color, .68),
                new(Ui.Brush("#00" + cool[1..]).Color, 1)
            };
            var brush = new RadialGradientBrush(stops);
            brush.Freeze();
            return brush;
        }
    }
    private static readonly Trail outward = new("#52DBE3", "#5562DD"), returning = new("#FFAC34", "#F05183");

    public static void Draw(DrawingContext g, Motion m, string action, double phase)
    {
        switch (action)
        {
            case "sneeze":
                Exhale(g, phase);
                break;
            case "cheer":
            case "shy":
                Celebrate(g, phase, action == "shy" ? 4 : 11);
                break;
            case "stars":
                Meteor(g, phase, false);
                Meteor(g, phase, true);
                break;
        }
    }

    private static void Place(DrawingContext g, Point center, double angle, double width, double height)
    {
        double a = Cos(angle), b = Sin(angle);
        g.PushTransform(new MatrixTransform(width * a, width * b, -height * b, height * a, center.X, center.Y));
    }
    private static void Exhale(DrawingContext g, double phase)
    {
        for (int i = 0; i < 2; i++)
        {
            double t = (phase - .445 - .036 * i) / .19;
            if (t <= 0 || t >= 1) continue;
            double r = 1 - Pow(1 - t, 2.4), pulse = Sin(PI * t);
            Place(g, new(434 - 303 * r, 559 + 165 * r + i * 41), i == 0 ? -.45 : -.77,
                (i == 0 ? .84 : .53) * pulse, .81 * pulse);
            g.PushOpacity(Min(1, Min(4 * t, 3.2 * (1 - t))));
            g.DrawGeometry(cream, breathEdge, breath);
            g.Pop();
            g.Pop();
        }
    }
    private static void Celebrate(DrawingContext g, double phase, int count)
    {
        double intensity = Motion.Smooth(4 * Min(phase, 1 - phase));
        if (intensity <= 0) return;
        g.PushOpacity(intensity);
        for (int i = 0; i < count; i++)
        {
            double u = (phase * 1.7 + i * .38) % 1;
            double x = (i % 2 == 0 ? 64 : 953) + Sin(i * 5 + u * 6) * 64;
            double y = i * 223 % 985 + (1 - u) * 255 - 100;
            double radius = (22 + i % 4 * 5) * Sin(u * PI);
            Place(g, new(x, y), u * 1.2, radius, radius);
            g.DrawGeometry(confetti[i % 3], null, glint);
            g.Pop();
        }
        g.Pop();
    }

    private static void Flash(DrawingContext g, Point center, double radius, double angle, Pen edge, double alpha)
    {
        if (radius <= .8 || alpha <= 0) return;
        Place(g, center, angle, .82 * radius, radius);
        g.PushOpacity(alpha);
        g.DrawGeometry(ivory, edge, spark);
        g.Pop();
        g.Pop();
    }

    // RigMeteor.swift draws two separate passes in sync with the gaze keys in Motion.
    private static void Meteor(DrawingContext g, double phase, bool rightward)
    {
        double u = rightward ? (phase - .582) / .319 : (phase - .087) / .455;
        if (u <= 0 || u >= 1.28) return;
        double sign = rightward ? 1 : -1, curve = rightward ? 246 : 210;
        var colors = rightward ? returning : outward;
        static double Distance(double f) => .24 * f + .76 * Motion.Smooth(f);
        Point Along(double f) => new(502 + sign * (f - .5) * 958, -136 + 49 * f + curve * f * f * f);
        double s = Distance(Min(u, 1)), fade = Motion.Smooth(u / .10) * Motion.Smooth((1 - u) / .17);
        Point head = Along(s);
        if (fade > 0)
        {
            double tail = Distance(Max(0, u - .33)), reach = s - tail;
            double flicker = .5 + .5 * Sin(31 * u);
            // Exact cubic sub-arc tangents let the six ribbons fan out without drifting off the core.
            Point end = Along(tail);
            double dx = sign * 958 * reach / 3;
            Point a = new(end.X + dx, end.Y + (49 + 3 * curve * tail * tail) * reach / 3);
            Point b = new(head.X - dx, head.Y - (49 + 3 * curve * s * s) * reach / 3);
            void Ribbon(double offset, double halfWidth, Brush ink, double alpha)
            {
                double lift = offset * Min(1, reach * 4);
                double width = halfWidth * (.95 + .12 * flicker) * Min(1, reach * 11);
                var start = new Point(end.X, end.Y + lift);
                var shape = new StreamGeometry();
                using (var c = shape.Open())
                {
                    c.BeginFigure(start, true, true);
                    c.BezierTo(new(a.X, a.Y + .93 * lift - width * .2), new(b.X, b.Y + .36 * lift - width), head, false, false);
                    c.BezierTo(new(b.X, b.Y + .36 * lift + width), new(a.X, a.Y + .93 * lift + width * .2), start, false, false);
                }
                shape.Freeze();
                g.PushOpacity(fade * alpha);
                g.DrawGeometry(ink, null, shape);
                g.Pop();
            }
            Ribbon(-5, 67, colors.Cool, .13);
            Ribbon(-8, 39, colors.Cool, .38);
            Ribbon(-29, 9, colors.Cool, .79);
            Ribbon(16, 9, colors.Hot, .90);
            Ribbon(0, 24, colors.Hot, 1);
            Ribbon(1, 11, core, 1);
            double glow = 62 + 10 * flicker;
            g.PushOpacity(fade);
            g.DrawEllipse(colors.Glow, null, head, glow, glow);
            Flash(g, head, 34 + 11 * flicker, .52 - sign * u * 1.38, colors.Head, 1);
            g.DrawEllipse(white, null, head, 10, 10);
            g.Pop();
        }
        // Fixed birth phases keep the same particles at 30 Hz and 120 Hz.
        for (int i = 1; i <= 30; i++)
        {
            double born = i * .032, age = (u - born) / .32;
            if (age <= 0 || age >= 1) continue;
            double angle = i * 2.4 + (rightward ? 1.25 : 0), pulse = Sin(age * PI);
            Point origin = Along(Distance(born));
            Point center = new(origin.X + age * (sign * 39 + Cos(angle) * 30),
                origin.Y + Sin(angle) * (26 + 42 * age) + 32 * age * age);
            if (i % 3 == 1)
                Flash(g, center, (10 + 7 * Abs(Sin(angle))) * pulse, .65 * age + Cos(angle), colors.Tail, pulse);
            else
            {
                double size = (4 + 3 * Abs(Cos(angle))) * pulse;
                g.PushOpacity(pulse);
                g.DrawEllipse(i % 2 == 1 ? colors.Cool : colors.Hot, null, center, size, size);
                g.Pop();
            }
        }
    }
}
