using static System.Math;
namespace Darling;

// Rig.swift. The upper sleeves, forearms and candy grip change depth at
// different times. Keep the moving wrist at the end of the projected cuff.
internal sealed partial class Portrait
{
    static readonly Dictionary<string, Geometry> armShapes = new();
    static Geometry ArmShape(string data)
    {
        if (armShapes.TryGetValue(data, out var shape)) return shape;
        shape = Geometry.Parse(data); shape.Freeze(); return armShapes[data] = shape;
    }
    static void Shoulder(DrawingContext g, Motion m, bool left)
    {
        g.PushTransform(new TranslateTransform(left ? 18 * Max(0, m.heading) : m.ShoulderShift, 0));
        if (left) Rotate(g, 401, 655, m.leftArm); else Rotate(g, 604, 657, m.rightArm);
    }
    static void Cuff(DrawingContext g, Motion m)
    {
        Rotate(g, 675, 766, m.rightElbow);
        if (m.ReachLoss > 0)
        {
            var angle = Atan2(-54, 86);
            Rotate(g, 675, 766, angle);
            g.PushTransform(new ScaleTransform(1 - m.ReachLoss, 1, 675, 766));
            Rotate(g, 675, 766, -angle);
            Draw(g, "cuffR");
            g.Pop(); g.Pop(); g.Pop();
        }
        else Draw(g, "cuffR");
        g.Pop();
    }
    static void FreeHand(DrawingContext g, Motion m)
    {
        if (m.palm > 0)
        {
            if (m.palm < 1) { g.PushOpacity(1 - m.palm); Draw(g, "fist"); g.Pop(); }
            g.PushOpacity(m.palm);
            g.PushTransform(new TranslateTransform(389, 851));
            g.PushTransform(new ScaleTransform(.6 + .4 * m.palm, .87 + .13 * m.palm));
            g.DrawGeometry(Paint("FFEAD9"), Line("431E2E", 4.3), ArmShape("M-15,-20 L0,-19 C11,-24 17,-28 27,-28 L51,-46 C62,-54 72,-40 63,-33 L48,-20 77,-26 C90,-29 95,-12 82,-9 L54,-3 85,0 C98,2 96,19 83,18 L52,14 72,22 C84,28 76,42 65,37 L37,28 43,44 C46,59 30,62 26,51 L14,35 C3,29 -1,21 -9,21 L-18,22 Z"));
            g.DrawGeometry(Paint("F7BCB2"), null, ArmShape("M-7,8 C11,26 14,17 27,25 L37,47 C38,55 30,55 28,49 L16,34 C6,30 -1,19 -12,19 Z"));
            g.DrawGeometry(null, Line("AE554E", 2.6), ArmShape("M35,27 Q33,15 17,13"));
            g.Pop(); g.Pop(); g.Pop();
        }
        else if (Abs(m.heading) > .25)
        {
            g.PushTransform(new MatrixTransform(1, 0, 0, m.heading < 0 ? -1 : 1, 389, 851));
            g.DrawGeometry(Paint("FFECDF"), Line("34141D", 4), ArmShape("M-22,-23 L7,-21 C23,-24 25,-34 44,-30 C60,-28 68,-18 66,-7 C71,2 69,10 63,14 C61,22 56,26 50,26 C45,33 33,35 23,30 L5,23 -22,22 Z"));
            g.DrawGeometry(Paint("F5BDA8"), null, ArmShape("M-19,-19 L13,-20 C1,-7 2,8 12,21 C36,31 39,28 47,26 C42,33 31,32 23,28 L4,21 -20,20 Z"));
            g.DrawGeometry(null, Line("70332F", 2.7), ArmShape("M66,-7 Q61,-15 46,-16 M63,14 Q57,6 46,3 M50,26 Q47,21 39,17"));
            g.Pop();
        }
        else
        {
            g.DrawEllipse(Paint("F8CDB5"), null, new(390, 852), 22, 22);
            Draw(g, "fist");
        }
    }
    static void Fold(DrawingContext g, Motion m)
    {
        Shoulder(g, m, true); g.PushTransform(new TranslateTransform(401, 655));
        Rotate(g, 0, 0, Atan2(102, -76));
        g.PushOpacity(m.cover);
        g.DrawGeometry(Paint("AD2C38"), Line("33141F", 5), ArmShape("M-31,-1 C-29,-33 0,-41 31,-36 L99,-33 C129,-32 154,-25 156,-2 C156,26 139,39 110,37 L50,37 C21,42 -34,37 -31,-1 Z"));
        g.DrawGeometry(Paint("7E192A"), null, ArmShape("M-25,12 C6,26 46,24 72,20 L92,14 C79,24 98,26 131,21 L150,10 C144,31 128,35 110,34 L44,35 C0,36 -19,29 -25,12 Z"));
        g.DrawGeometry(Paint("CC464E"), null, ArmShape("M6,-32 C38,-36 85,-27 110,-29 L68,-21 C55,-22 31,-19 26,-16Z"));
        g.DrawGeometry(Paint("701C29"), null, ArmShape("M6,-28 L15,-33 17,30 6,33Z"));
        g.DrawGeometry(Paint("E79A31"), Line("33141F", 3), ArmShape("M-2,-20 L8,-26 18,-8 15,14 6,22 1,8Z"));
        g.DrawGeometry(Paint("FFDF86"), null, ArmShape("M0,-18 L7,-21 11,-9 6,10Z"));
        g.Pop(); g.Pop(); g.Pop(); g.Pop(); g.Pop();
    }
    static void Grip(DrawingContext g, Motion m)
    {
        Shoulder(g, m, false);
        Rotate(g, 675, 766, m.rightElbow);
        g.PushTransform(new TranslateTransform(-86 * m.ReachLoss, 54 * m.ReachLoss));
        Rotate(g, 761, 712, m.wrist);
        if (m.heading < -.34)
        {
            Rotate(g, 761, 712, -2 * Atan2(20, 131));
            g.PushTransform(new ScaleTransform(-1, 1, 761, 712));
        }
        double dx = 22.5 * (1 - Motion.Smooth(Abs(m.heading + .34) / .32)), dy = dx * 20 / 131;
        var sugar = new Point(741, 581);
        if (dx > 0)
        {
            g.DrawLine(Line("321823", 13), sugar, new(768 - dx, 654 + dy));
            g.DrawLine(Line("FFEFE3", 7), sugar, new(768 - dx, 654 + dy));
            g.PushClip(new EllipseGeometry(sugar, 32, 32)); Draw(g, "hand"); g.Pop();
            g.PushTransform(new TranslateTransform(-dx, dy)); g.PushClip(new RectangleGeometry(new Rect(726, 632, 112, 112)));
        }
        Draw(g, "hand");
        g.DrawGeometry(null, Line("31121E", 3), ArmShape("M763,733 Q733,698 744,667 M768,638 C782,625 791,629 795,646"));
        if (dx > 0) { g.Pop(); g.Pop(); }
        g.DrawEllipse(null, Line("2F141F", 3.7), sugar, 31.5, 31.5);
        double fade = Min(1, Abs(Sin(m.spin / 2)) * 2);
        if (fade > .001)
        {
            double wave = Sin(m.spin);
            g.PushTransform(new TranslateTransform(741, 581)); Rotate(g, 0, 0, -.394);
            g.PushOpacity(fade); g.PushClip(new EllipseGeometry(new Point(), 30, 30));
            var line = new StreamGeometry();
            using (var c = line.Open())
            {
                c.BeginFigure(new(-30, 9 * wave), false, false);
                c.BezierTo(new(-8 + wave * 9, 31 * wave), new(14, -20 * wave), new(30, -14 * wave), true, false);
            }
            g.DrawGeometry(null, Line("8AC4FFF3", 4), line);
            g.DrawEllipse(Paint("E8FFFFFF"), null, new(-2 + 19 * wave, -15.5 + 4 * wave), 3, 2.5);
            g.Pop(); g.Pop(); g.Pop(); g.Pop();
        }
        if (m.heading < -.34) { g.Pop(); g.Pop(); }
        g.Pop(); g.Pop(); g.Pop();
        if (m.heading < 0)
        {
            // Lip of the cuff goes over the knuckles, not the stick.
            var shape = ArmShape("M741,684 C745,720 769,757 785,763 L748,789 710,704 Z").Clone();
            var mat = Matrix.Identity;
            double angle = Atan2(-54, 86) * 180 / PI;
            mat.RotateAt(-angle, 675, 766);
            mat.ScaleAt(1 - m.ReachLoss, 1, 675, 766);
            mat.RotateAt(angle + m.rightElbow * 180 / PI, 675, 766);
            shape.Transform = new MatrixTransform(mat); g.PushClip(shape); Cuff(g, m); g.Pop();
        }
        g.Pop(); g.Pop();
    }
    static void UpperBody(DrawingContext g, Motion m, string key, double unit)
    {
        void FreeArm()
        {
            Shoulder(g, m, true);
            if (Abs(m.heading) < .2) g.DrawEllipse(Paint("95212C"), null, new(324.5, 760.5), 31.5, 30.5);
            Rotate(g, 325, 757, m.leftElbow); Rotate(g, 389, 851, m.freeWrist);
            FreeHand(g, m); g.Pop(); Draw(g, "cuffL"); g.Pop(); g.Pop(); g.Pop();
        }
        void CandySleeve()
        {
            Shoulder(g, m, false);
            if (Abs(m.heading) < .2) g.DrawEllipse(Paint("A12631"), null, new(675.5, 765), 30.5, 30);
            Cuff(g, m); g.Pop(); g.Pop();
        }
        void Sleeve(double opacity)
        {
            if (opacity <= 0) return;
            Shoulder(g, m, true); g.PushOpacity(opacity); Draw(g, "sleeveL"); g.Pop(); g.Pop(); g.Pop();
        }
        Sleeve(1 - m.cover);
        Shoulder(g, m, false);
        if (m.heading > 0)
        {
            g.PushOpacity(Min(1, m.heading * 4));
            g.DrawLine(Line("30131E", 65), new(604, 657), new(673, 764));
            g.DrawLine(Line("9D2535", 57), new(604, 657), new(673, 764)); g.Pop();
        }
        if (m.bed > 0) g.PushClip(new RectangleGeometry(new Rect(535, 610 + 32 * Min(1, m.bed * 1.6), 225, 244)));
        if (m.heading < .25) Draw(g, "sleeveR");
        if (m.bed > 0) g.Pop();
        g.Pop(); g.Pop();
        double left = Clamp(2 * m.heading, 0, 1), right = Clamp(-2 * m.heading, 0, 1);
        if (right > 0) FreeArm();
        if (left > 0) CandySleeve();
        Draw(g, "coat");
        Sleeve(left);
        if (m.cover > 0) Fold(g, m);
        if (right > 0)
        {
            Shoulder(g, m, false); g.PushOpacity(right);
            g.DrawLine(Line("30131E", 73), new(604, 657), new(675, 766));
            g.DrawLine(Line("A12532", 65), new(604, 657), new(675, 766));
            g.DrawLine(Line("C93846", 41), new(604, 657), new(675, 766));
            g.DrawGeometry(Paint("EFAF48"), Line("371229", 3), ArmShape("M578,662 L609,635 614,644 582,670 Z"));
            g.Pop(); g.Pop(); g.Pop();
        }
        Rotate(g, 508, 578, m.headTilt); TurningFace(g, m, key, unit); g.Pop();
        if (right < 1) { g.PushOpacity(1 - right); FreeArm(); g.Pop(); }
        if (left < 1) { g.PushOpacity(1 - left); CandySleeve(); g.Pop(); }
        Grip(g, m);
    }
}
