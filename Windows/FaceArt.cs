using static System.Math;

namespace Darling;

// Illustration.swift uses the two eye sockets and the original smile as
// landmarks. Work in the head's local coordinates even when it lies sideways.
internal sealed partial class Portrait
{
    private static void Expression(DrawingContext g, Motion m, string action)
    {
        if (m.lids > 0 || m.frown > 0 || m.look.X != 0 || m.look.Y != 0)
        {
            var other = action == "wink" ? 0 : m.lids;
            var happy = Max(m.cheeks * (1 - m.frown), Abs(5 * (m.lids - other)));
            var tight = Min(1, Max(happy, m.yawn));
            Features.Eye(g, true, m, m.lids, tight);
            Features.Eye(g, false, m, other, tight);
            // The foreground locks overlap both the moving lids and the brows.
            g.PushClip(Features.Fringe);
            Draw(g, "head");
            g.Pop();
        }
        if (m.cheeks > 0 || m.puff > 0) Features.Cheeks(g, m);
        if (m.lip > 0) Features.Mouth(g, m);
        if (m.grumpy > 0) Features.Temper(g, m.grumpy);
    }

    private static class Features
    {
        internal static readonly Geometry Fringe = Geometry.Parse(
            "F1 M362 292 L432 292 414 314 375 364 367 364 367 394 362 394 Z " +
            "M472 291 L520 291 512 309 502 340 485 377 469 373 474.8 323 Z " +
            "M493 365 L503 331 515 331 511 378 Z " +
            "M509 380 L513 310 585 309 552 406 533 406 536 378 528 394 Z " +
            "M609 388 L626 342 716 317 707 343 690 386 680 397 670 400 674 394 659 395 652 398 627 405 Z");

        private static readonly Geometry nearLid = Geometry.Parse("M-1 -5 C45 -18 131 -25 166 34 L166 61 C146 93 98 91 43 89 Q-3 55 0 -5 Z");
        private static readonly Geometry farLid = Geometry.Parse("M-1 -5 C45 -18 131 -25 166 34 L166 77 C146 98 98 91 43 89 Q-3 55 0 -5 Z");
        private static readonly Geometry nearBrow = Geometry.Parse("M42 -64 L109 -64 109 -43 42 -47 Z");
        private static readonly Geometry farBrow = Geometry.Parse("M6 -73 L54 -73 58 -51 6 -51 Z");
        private static readonly Geometry anger = Geometry.Parse("M11 -39 Q15 -13 37 -10 Q-4 3 11 -39 Z");
        private static readonly Geometry jawLight = Geometry.Parse("M40 6 Q40 30 19 43");
        private static readonly Geometry freckles = Geometry.Parse("M-16 -11 l6 15 M-4 -11 l6 15 M8 -11 l6 15");
        private static readonly Geometry irisClip = new EllipseGeometry(new Point(0, -8), 36, 50);

        private static GradientStop Stop(int hex, double location, double alpha = 1) =>
            new(Color.FromArgb((byte)Round(255 * alpha), (byte)(hex >> 16), (byte)(hex >> 8), (byte)hex), location);

        private static readonly Brush lid = new LinearGradientBrush(new GradientStopCollection
        {
            Stop(0xfce4d6, 0), Stop(0xfbe2d4, 1)
        }, new Point(90, 54), new Point(90, 95))
        { MappingMode = BrushMappingMode.Absolute };

        private static readonly Brush green = new LinearGradientBrush(new GradientStopCollection
        {
            Stop(0x061423, 0), Stop(0x07515c, .4), Stop(0x0c969a, .71), Stop(0x87efcb, 1)
        }, new Point(0, -39), new Point(0, 42))
        { MappingMode = BrushMappingMode.Absolute };

        private static readonly Brush lipSkin = new RadialGradientBrush(new GradientStopCollection
        {
            Stop(0xfce4d6, 0), Stop(0xfce4d6, 60d / 73), Stop(0xfce4d6, 1, 0)
        });

        private static readonly Brush blush = new RadialGradientBrush(new GradientStopCollection
        {
            Stop(0xff6976, 0, .42), Stop(0xff8b90, .53, .21), Stop(0xff8687, 1, 0)
        });

        private static Point Offset(Point p, double x, double y) => new(p.X + x, p.Y + y);

        private static StreamGeometry Cubic(Point a, Point b, Point c, Point d)
        {
            var shape = new StreamGeometry();
            using var path = shape.Open();
            path.BeginFigure(a, false, false);
            path.BezierTo(b, c, d, true, true);
            return shape;
        }

        // Two tapered curves meet at their tips. The return curve controls
        // pressure along the middle of the brush stroke.
        private static StreamGeometry Contour(Point a, Point b, Point c, Point d, Point e, Point f)
        {
            var shape = new StreamGeometry();
            using var path = shape.Open();
            path.BeginFigure(a, true, true);
            path.BezierTo(b, c, d, true, true);
            path.BezierTo(e, f, a, true, true);
            return shape;
        }

        private static StreamGeometry Arc(Point a, Point b, Point c, Point d)
        {
            var shape = new StreamGeometry();
            using var path = shape.Open();
            path.BeginFigure(a, true, true);
            path.QuadraticBezierTo(b, c, true, true);
            path.QuadraticBezierTo(d, a, true, true);
            return shape;
        }

        private static readonly DrawingGroup pupil = Pupil();

        private static DrawingGroup Pupil()
        {
            var group = new DrawingGroup();
            using (var g = group.Open())
            {
                void Oval(double x, double y, double w, double h, string color) =>
                    g.DrawEllipse(Paint(color), null, new Point(x, y), w / 2, h / 2);

                Oval(0, -9, 84, 111, "131423");
                g.PushClip(irisClip);
                g.DrawRectangle(green, null, irisClip.Bounds);
                Oval(0, -10, 47, 77, "071620");
                Oval(0, -6, 41, 62, "308984");
                Oval(0, 35, 53, 34, "D676E9C6");
                Oval(0, 37, 34, 29, "A8C2F7D6");
                Oval(0, -1, 14, 24, "080D17");
                Oval(17, 11, 9, 9, "FCFDFF");
                Oval(12, 7, 4, 4, "FCFDFF");
                g.Pop();
            }
            group.Freeze();
            return group;
        }

        private static void Iris(DrawingContext g, bool left, Point look, double scowl)
        {
            int sign = left ? 1 : -1;
            g.PushTransform(new TranslateTransform((left ? 78 : 104) + sign * 18 * look.X, (left ? 36 : 34) + 10 * look.Y));
            Rotate(g, 0, 0, left ? .18 : -.13);
            g.PushTransform(new ScaleTransform(sign * (left ? .98 : 1.03), left ? 1 : 1.12));
            g.DrawDrawing(pupil);
            g.PushClip(irisClip);
            g.PushOpacity(.96 - .45 * scowl);
            g.DrawEllipse(Paint("F9FDFE"), null, new Point(-29, 0), 14.5, 6.5);
            g.Pop();
            g.Pop();
            g.Pop();
            g.Pop();
            g.Pop();
        }

        internal static void Eye(DrawingContext g, bool left, Motion m, double raw, double tight)
        {
            double blink = Clamp(raw / .96, 0, 1);
            double energy = Max(Max(blink, m.frown), Abs(m.look.X) + Abs(m.look.Y));
            if (energy <= 0) return;
            double scowl = m.grumpy;
            double worry = Max(0, m.frown - .92 * scowl);
            double pressure = Min(1, scowl + Min(1, worry * 1.5) + m.yawn + .41 * m.fond);
            double pinch = left ? scowl : .88 * scowl;
            double loose = m.restingLids * (1 - tight) * (1 - scowl);
            g.PushOpacity(Motion.Smooth(energy / .095));
            if (left) g.PushTransform(new TranslateTransform(370, 368));
            else g.PushTransform(new MatrixTransform(-.78, -.12, 0, .94, 742, 408));

            g.DrawGeometry(lid, null, left ? nearLid : farLid);
            if (pressure > 0)
            {
                g.PushOpacity(Min(1, pressure * 8));
                g.DrawGeometry(Paint("FCE4D6"), null, left ? nearBrow : farBrow);
                g.Pop();
            }

            // Close the upper and lower curves on the same cubic. A wink
            // raises the cheek, a sleepy eye settles closer to the lower rim.
            Point Mix(Point a, Point z) => a + (z - a) * blink;
            var outer = Mix(new Point(1, -5 * pinch + 17 * worry), new Point(19, 32 + 7 * loose + 24 * tight - 12 * pinch));
            var inner = Mix(new Point(158, 43 + 22 * pinch - 3 * worry), new Point(145 + 13 * tight, 54 + 18 * tight + 8 * pinch));
            var closed1 = new Point(42 + 14 * tight, 54 + 13 * loose - 23 * tight - 12 * pinch);
            var closed2 = new Point(105, 67 + 14 * loose - 29 * tight - 6 * pinch);
            var u1 = Mix(new Point(50, (left ? -5 : -15) + 20 * worry + 3 * pinch), closed1);
            var u2 = Mix(new Point(124, (left ? -1 : -11) + 30 * pinch + 3 * worry), closed2);
            var l1 = Mix(new Point(18, 86 + 6 * worry), closed1);
            var l2 = Mix(new Point(121, 94 + 7 * pinch), closed2);
            var lash = Paint("26131D");
            double open = 1 - blink;
            if (open > 0)
            {
                g.PushClip(Contour(outer, u1, u2, inner, l2, l1));
                g.DrawRectangle(Paint("FFFBF8"), null, new Rect(0, -12, 165, 112));
                Iris(g, left, m.look, scowl);
                g.DrawGeometry(null, Line("36381831", 35 * open), Cubic(outer, u1, u2, inner));
                g.DrawGeometry(Paint("C2343E"), null, Contour(outer, l1, l2, inner,
                    Offset(l2, -4, 7 * open), Offset(l1, 23, -5 * open)));
                g.Pop();

                g.PushOpacity(open);
                g.DrawGeometry(lash, null, Contour(outer, l1, l2, inner, Offset(l2, 0, 6 * open), Offset(l1, 0, 2 * open)));
                var lashes = new StreamGeometry();
                using (var path = lashes.Open())
                {
                    for (int i = 0; i < 3; i++)
                    {
                        double t = .42 + i * .14, s = 1 - t;
                        double x = s * s * s * outer.X + 3 * s * s * t * l1.X + 3 * s * t * t * l2.X + t * t * t * inner.X;
                        double y = s * s * s * outer.Y + 3 * s * s * t * l1.Y + 3 * s * t * t * l2.Y + t * t * t * inner.Y;
                        path.BeginFigure(new Point(x - 8, y - 1), true, true);
                        path.LineTo(new Point(x, y + 9 * open), true, true);
                        path.LineTo(new Point(x + 8, y + 1), true, true);
                    }
                }
                g.DrawGeometry(lash, null, lashes);
                g.Pop();
            }

            double wing = blink * (1 - tight) * (1 - .32 * loose);
            double lift = 8 * wing - 9 * tight;
            g.DrawGeometry(lash, null, Contour(Offset(outer, -3, 0), Offset(u1, 0, -10), Offset(u2, 0, -10),
                Offset(inner, 3, 1), Offset(u2, -4, 2), Offset(u1, 0, 11)));
            g.DrawGeometry(lash, null, Arc(Offset(outer, -8, -5 + 16 * wing), Offset(outer, 6, 8 + lift),
                Offset(outer, 29, lift), Offset(outer, 8, -2 + lift)));
            g.DrawGeometry(lash, null, Arc(Offset(outer, 4, -10 + 28 * wing), Offset(outer, 15, 5 + lift),
                Offset(outer, 31, lift), Offset(outer, 15, -5 + lift)));
            g.DrawGeometry(Paint("A6B6615B"), null, Contour(Offset(outer, 19, -14 - 7 * tight + 7 * wing),
                Offset(u1, 10, -13), Offset(u2, -9, -19), Offset(inner, -16, -17 - 5 * tight + 5 * wing),
                Offset(u2, -9, -15), Offset(u1, 10, -9)));

            if (pressure > 0)
            {
                double y = 27 * scowl - 22 * worry - 8 * m.yawn;
                double rise = left ? -56 : -63;
                var start = new Point(left ? 43 : 12, rise + (left ? 14 : 21) * pressure + 21 * worry);
                var mid = new Point(left ? 91 : 51, rise - 4 + 12 * pressure + 15 * worry);
                var end = new Point(128, rise + 13 + 31 * pressure + y);
                double weight = 4.5 + 2.5 * pressure;
                g.PushOpacity(Min(1, pressure * 8));
                g.DrawGeometry(Paint("642431"), null, Arc(start, Offset(mid, 0, -weight), end, Offset(mid, 0, weight)));
                g.Pop();
            }
            g.Pop();
            g.Pop();
        }

        internal static void Cheeks(DrawingContext g, Motion m)
        {
            var puff = m.puff;
            if (puff > 0)
            {
                // Paint only the edge between the old jaw and the full cheek
                // so the blush from the source plate remains visible.
                StreamGeometry Jaw(bool fill)
                {
                    var shape = new StreamGeometry();
                    using var path = shape.Open();
                    path.BeginFigure(new Point(727, 470), fill, fill);
                    path.BezierTo(new(711 + 3 * puff, 506), new(715 + 24 * puff, 529), new(695 + 15 * puff, 549 + 4 * puff), true, true);
                    path.BezierTo(new(673 + 7 * puff, 566 + 6 * puff), new(644, 576), new(612, 582), true, true);
                    if (fill)
                    {
                        path.BezierTo(new(639, 561), new(672, 552), new(696, 520), true, true);
                        path.QuadraticBezierTo(new(708, 493), new(727, 470), true, true);
                    }
                    return shape;
                }
                g.PushOpacity(Min(1, puff * 10));
                g.DrawGeometry(Paint("FCE1D3"), null, Jaw(true));
                g.DrawGeometry(null, Line("21141A", 5.1), Jaw(false));
                g.Pop();
            }
            for (int i = 0; i < 2; i++)
            {
                bool left = i == 0;
                g.PushTransform(new TranslateTransform(left ? 438 - 5 * puff : 670 + 10 * puff, (left ? 480 : 498) + 10 * puff));
                Rotate(g, 0, 0, left ? .20 : -.09);
                g.PushTransform(new ScaleTransform(1 + .13 * puff, .60 + .15 * puff));
                g.PushOpacity(Clamp(m.cheeks, 0, 1));
                g.DrawEllipse(blush, null, default, 50, 50);
                g.Pop();
                if (m.fond > 0)
                {
                    g.PushOpacity(m.fond);
                    g.DrawGeometry(null, Line("9EE65265", 2.7), freckles);
                    g.DrawEllipse(Paint("D1FFFCF6"), null, new Point(-17, 9.5), 6, 3.5);
                    g.Pop();
                }
                if (puff > 0)
                {
                    g.PushOpacity(puff);
                    g.DrawEllipse(Paint("E6FFFFFF"), null, new Point(-6, -9), 6, 6);
                    g.PushTransform(new ScaleTransform(left ? -1 : 1, 1));
                    g.DrawGeometry(null, Line("D9E49188", 3.4), jawLight);
                    g.Pop();
                    g.Pop();
                }
                g.Pop();
                g.Pop();
                g.Pop();
            }
        }

        internal static void Temper(DrawingContext g, double strength)
        {
            g.PushTransform(new MatrixTransform(strength, 0, 0, strength, 354, 263));
            for (int i = 0; i < 4; i++)
            {
                Rotate(g, 0, 0, -.21 - .16 * strength + i * PI / 2);
                g.DrawGeometry(Paint("CD3043"), Line("FFF4DE", 4), anger);
                g.Pop();
            }
            g.Pop();
        }

        internal static void Mouth(DrawingContext g, Motion m)
        {
            double u = Clamp(m.lip, 0, 1);
            double yawn = Clamp(m.yawn, 0, u);
            double close = yawn < 1 ? (u - yawn) / (1 - yawn) : 0;
            double width = (1 - u) * (1 + .45 * close);
            double gap = (1 - u) * (1 - close) * (1 + .55 * close);
            double bend = 3.5 + 11 * m.fond - 10 * m.frown - 2.25 * m.sleepy - 2 * m.grumpy;
            double radius = 21 + 10 * m.fond - 3 * m.frown - 3 * m.sleepy + 2 * m.puff + 3 * m.grumpy;
            double press = m.grumpy * (1 - yawn) + .42 * m.fond;
            g.PushOpacity(Motion.Smooth(u / .046));

            // The opaque core erases the original smile including the two
            // corners. Only the 13-unit border feathers into the cheek.
            g.PushTransform(new TranslateTransform(545, 528));
            Rotate(g, 0, 0, .165);
            g.DrawEllipse(lipSkin, null, default, 73, 73 * .625);
            g.Pop();
            g.Pop();
            g.PushTransform(new TranslateTransform(546 + 2 * m.puff + 3 * m.grumpy,
                514.5 + 11 * u - 4 * m.fond - 2 * m.puff + 2 * yawn));
            Rotate(g, 0, 0, .165 - .19 * m.grumpy);

            // Interpolate every handle between its smile, closed and yawn
            // positions. Both lip contours share the closed control points.
            Point Pt(double sx, double sy, double x, double y, double yx, double yy) =>
                new(sx * width + radius * x * (1 - width - yawn) + yx * yawn,
                    sy * gap + bend * y * (1 - gap - yawn) + yy * yawn);
            var left = Pt(-45.5, 0, -1, 0, -22, 0);
            var right = Pt(45.5, 0, 1, 0, 22, 0);
            var outline = new StreamGeometry();
            using (var path = outline.Open())
            {
                path.BeginFigure(left, true, true);
                path.BezierTo(Pt(-34, -2.8, -.67, .7, -22, -15), Pt(-13, -3.9, -.35, 1 + .2 * press, -14, -19),
                    Pt(0, -3.9, 0, 1 - .33 * press, 0, -19), true, true);
                path.BezierTo(Pt(14, -3.9, .35, 1 + .15 * press, 14, -19), Pt(36, -1.4, .67, .7, 22, -15), right, true, true);
                path.BezierTo(Pt(37, 27, .67, .7, 22, 18), Pt(24, 39, .35, 1 + .15 * press, 14, 29),
                    Pt(0, 39, 0, 1 - .33 * press, 0, 29), true, true);
                path.BezierTo(Pt(-26, 39, -.35, 1 + .2 * press, -14, 29), Pt(-49, 24, -.67, .7, -22, 18), left, true, true);
            }
            if (gap + yawn > 0)
            {
                g.PushClip(outline);
                g.DrawRectangle(Paint("B3534F"), null, new Rect(-50, -24, 100, 68));
                var shade = new StreamGeometry();
                using (var path = shade.Open())
                {
                    path.BeginFigure(Pt(18, -12, 0, 1, -31, -22), true, true);
                    path.BezierTo(Pt(29, 0, .45, 1, -25, 10), Pt(38, 12, 1, 0, 30, 6), Pt(31, 36, 1, 0, 31, -22), true, true);
                    path.LineTo(new(54, 36), true, true);
                    path.LineTo(new(54, -30), true, true);
                    path.LineTo(new(-32, -30), true, true);
                }
                g.DrawGeometry(Paint("5D1C22"), null, shade);
                var tongue = new StreamGeometry();
                using (var path = tongue.Open())
                {
                    path.BeginFigure(Pt(-49, 17, -1, 0, -28, 20), true, true);
                    path.BezierTo(Pt(-43, 0, -.6, 1, -19, 5), Pt(22, -1, .6, 1, 12, 1), Pt(32, 29, 1, 0, 28, 23), true, true);
                    path.LineTo(new(38, 42), true, true);
                    path.LineTo(new(-49, 42), true, true);
                }
                g.DrawGeometry(Paint("F2A08F"), null, tongue);
                g.Pop();
            }
            var edge = Line("25131B", 2.45 + 2.05 * u - 1.1 * yawn);
            edge.LineJoin = PenLineJoin.Round;
            g.DrawGeometry(null, edge, outline);
            g.Pop();
            g.Pop();
            g.Pop();
        }
    }
}
