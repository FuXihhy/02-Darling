using static System.Math;

namespace Darling;

// Numeric timing curves and joint targets from Motion.swift and MotionEveryday.swift.
internal sealed class Motion
{
    public readonly record struct Beat(double t)
    {
        public double curve(params (double t, double y)[] k)
        {
            if (t <= k[0].t) return k[0].y;
            int j = 1;
            while (j < k.Length && k[j].t < t) j++;
            if (j == k.Length) return k[^1].y;
            int i = j - 1;
            double h = k[j].t - k[i].t, u = (t - k[i].t) / h;
            double Slope(int a)
            {
                if (a == 0 || a == k.Length - 1) return 0;
                double l = (k[a].y - k[a - 1].y) / (k[a].t - k[a - 1].t), r = (k[a + 1].y - k[a].y) / (k[a + 1].t - k[a].t);
                return l * r <= 0 ? 0 : 2 * l * r / (l + r);
            }
            return k[i].y + (k[j].y - k[i].y) * Smooth(u) + h * u * (1 - u) * ((1 - u) * Slope(i) - u * Slope(j));
        }
        public double gate(double a, double b, double c, double d) => curve((a, 0), (b, 1), (c, 1), (d, 0));
    }
    public struct Foot
    {
        public double lift, travel, toe, forward, bearing;
        public Foot(double cycle, double power, double heading, double turn)
        {
            var u = cycle - Floor(cycle);
            var beat = new Beat(u);
            double back = u < .5 ? -760 * u : 760 * (1 - u);
            double swing = beat.curve((.095, -72.2), (.15, -114), (.325, -208), (.468, -145), (.615, 30), (.755, 157), (.85, 114), (.905, 72.2));
            travel = heading * turn * (u >= .15 && u <= .85 ? swing : back);
            lift = power * beat.curve((.15, 0), (.252, 77), (.39, 181), (.49, 170), (.635, 118), (.75, 60), (.85, 0));
            toe = heading * turn * power * beat.curve((.16, 0), (.293, .51), (.394, .84), (.526, .61), (.646, .17), (.76, -.135), (.85, 0));
            forward = turn; bearing = heading * turn;
        }
        public static Foot Toes(bool left, double angle)
        {
            double dx = left ? -28 : 57, dy = left ? -211 : -208;
            return new Foot { toe = angle, travel = dx * (Cos(angle) - 1) - dy * Sin(angle), lift = dy * (1 - Cos(angle)) - dx * Sin(angle) };
        }
    }
    public double hipsX, hipsY, roll, ribOffset, headTilt, hair, puff, frown, leftArm, leftElbow, rightArm, rightElbow, wrist, spin, heading, turn, bed;
    public CarryPose Carry;
    public List<Ornament>? Fading;
    public double otherLid, palm;
    public double lids, lip, sleepy, yawn, grumpy, freeWrist, fond, restingLids, cheeks, cover, music;
    public Foot left, right;
    public Point look;
    public readonly double clock;
    public static double Smooth(double t) => t <= 0 ? 0 : t >= 1 ? 1 : t * t * (3 - 2 * t);
    static double hypot(double x, double y) => Sqrt(x * x + y * y);
    static double Max(double x, double y, double z) => Math.Max(Math.Max(x, y), z);
    static double Max(double x, double y) => Math.Max(x, y);
    public static double Blink(double t, bool wink = false) => wink
        ? Smooth(Min(t / .075, (.270 - t) / .130)) : Smooth(Min(t / .050, (.147 - t) / .088));
    public static Point Rotate(Point p, double x, double y, double a) => new(x + (p.X - x) * Cos(a) - (p.Y - y) * Sin(a), y + (p.Y - y) * Cos(a) + (p.X - x) * Sin(a));
    void HoldCandy(Point target, double angle, double weight)
    {
        double dx = target.X + 20 * Cos(angle) - 131 * Sin(angle) - 604, dy = target.Y + 20 * Sin(angle) + 131 * Cos(angle) - 657;
        double upper = hypot(71, 109), lower = hypot(86, 54), range = hypot(dx, dy);
        double shoulder = Atan2(dy, dx) + Acos(Clamp((upper * upper + range * range - lower * lower) / (2 * upper * range), -1, 1));
        double forearm = Atan2(dy - upper * Sin(shoulder), dx - upper * Cos(shoulder));
        double lift = shoulder - Atan2(109, 71), bend = forearm - Atan2(-54, 86);
        rightArm = lift * weight; rightElbow += (bend - lift - rightElbow) * weight; wrist += (angle - bend - wrist) * weight;
    }
    public double ReachLoss => heading is < 0 and > -1 ? .41 * Pow(Sin(PI * heading), 2) : 0;
    public double ShoulderShift => 18 * Min(0, heading) + 26 * Max(0, heading);
    public Point Candy()
    {
        var candy = Rotate(new Point(741, 581), 761, 712, wrist) + new Vector(-86, 54) * ReachLoss;
        return Rotate(Rotate(candy, 675, 766, rightElbow), 604, 657, rightArm) + new Vector(ShoulderShift, 0);
    }
    public static Point Butterfly(double t, Point candy) => AccessoryArt.ButterflyCenter(t, candy);
    // Blend joints at action boundaries, never two full portraits. An
    // interrupted candy spin follows the shorter arc during the handoff.
    public double ReleaseTime => .185 + .175 * Smooth((Max(Max(Abs(leftArm), Abs(rightArm)),
        Max(Abs(leftArm + leftElbow) * .57, Abs(rightArm + rightElbow) * .72)) - .28) / 1.50);
    public void Blend(Motion old, double weight)
    {
        double Mix(double a, double b) => a + (b - a) * weight;
        Foot Interpolate(Foot a, Foot b) => new()
        {
            lift = Mix(a.lift, b.lift),
            travel = Mix(a.travel, b.travel),
            toe = Mix(a.toe, b.toe),
            forward = Mix(a.forward, b.forward),
            bearing = Mix(a.bearing, b.bearing)
        };
        left = Interpolate(left, old.left); right = Interpolate(right, old.right);
        look = new Point(Mix(look.X, old.look.X), Mix(look.Y, old.look.Y));
        spin += IEEERemainder(old.spin - spin, 2 * PI) * weight;
        hipsX = Mix(hipsX, old.hipsX);
        hipsY = Mix(hipsY, old.hipsY);
        roll = Mix(roll, old.roll);
        ribOffset = Mix(ribOffset, old.ribOffset);
        headTilt = Mix(headTilt, old.headTilt);
        hair = Mix(hair, old.hair);
        puff = Mix(puff, old.puff);
        frown = Mix(frown, old.frown);
        leftArm = Mix(leftArm, old.leftArm);
        leftElbow = Mix(leftElbow, old.leftElbow);
        rightArm = Mix(rightArm, old.rightArm);
        rightElbow = Mix(rightElbow, old.rightElbow);
        wrist = Mix(wrist, old.wrist);
        heading = Mix(heading, old.heading);
        turn = Mix(turn, old.turn);
        bed = Mix(bed, old.bed);
        lids = Mix(lids, old.lids);
        otherLid = Mix(otherLid, old.otherLid);
        lip = Mix(lip, old.lip);
        sleepy = Mix(sleepy, old.sleepy);
        yawn = Mix(yawn, old.yawn);
        grumpy = Mix(grumpy, old.grumpy);
        freeWrist = Mix(freeWrist, old.freeWrist);
        palm = Mix(palm, old.palm);
        fond = Mix(fond, old.fond);
        restingLids = Mix(restingLids, old.restingLids);
        cheeks = Mix(cheeks, old.cheeks);
        cover = Mix(cover, old.cover);
        music = Mix(music, old.music);
    }
    public Motion(string action, double t, double duration, double time, Point glance, double blink, double breath, bool inBed, double patSide, double grip, double trail)
    {
        clock = time;
        var b = new Beat(t);
        var w = b.gate(0, .18, .78, 1);
        look = glance; lids = blink; headTilt = glance.X * .017; ribOffset = -breath * .80; hair = -.004 * glance.X;
        rightElbow = -.004 * breath; wrist = .002 * breath;
        if (action == "music") music = w;
        void gaze(double x, double y, double f) { look.X += (x - look.X) * f; look.Y += (y - look.Y) * f; }
        switch (action)
        {

            case "taste":
                {
                    var reach = b.curve((0, 0), (0.10, -0.045), (0.29, 0.78), (0.393, 1), (0.544, 1), (0.616, 0.79), (0.77, 0.18), (0.88, -0.024), (1, 0));
                    var lean = b.curve((0, 0), (0.09, -0.09), (0.37, 1), (0.51, 0.93), (0.69, -0.52), (0.8, -0.40), (1, 0));
                    var enjoy = b.gate(0.42, 0.605, 0.752, 0.984);
                    gaze(0.82, 0.82, b.gate(0.008, 0.076, 0.51, 0.70));
                    headTilt += 0.071 * lean;
                    roll += 0.038 * lean;
                    hipsX += 10 * lean;
                    hipsY += 10 * lean - 8 * enjoy;
                    hair += b.curve((0, 0), (0.29, -0.021), (0.492, 0.045), (0.78, -0.032), (0.92, 0.008), (1, 0));
                    leftElbow += 0.044 * reach;
                    lip = b.curve((0.078, 0), (0.238, 0.53), (0.346, 0.26), (0.432, 0.77), (0.62, 1), (0.80, 1), (1, 0));
                    cheeks = b.gate(0.32, 0.59, 0.743, 0.993) * 0.79;
                    fond = enjoy;
                    lids = Max(lids, b.curve((0.328, 0), (0.39, 0.53), (0.44, 1), (0.648, 1), (0.712, 0.22), (0.766, 0)));
                    var touch = Rotate(new Point(570, 534), 508, 578, headTilt);
                    var arc = reach * (1 - reach);
                    var target = new Point(741 + (touch.X - 741) * reach + 27 * arc, 581 + (touch.Y - 581) * reach - 69 * arc);
                    HoldCandy(target, -0.84 * reach + 0.14 * arc, b.gate(0, 0.09, 0.89, 1));
                    break;
                }
            case "tiptoe":
                {
                    var reach = b.curve((0.036, 0), (0.122, -0.095), (0.268, 0.98), (0.38, 0.86), (0.58, 0.91), (0.70, 1), (0.858, 0), (0.91, -0.08), (1, 0));
                    var scan = b.curve((0, 0), (0.08, -0.96), (0.305, -0.84), (0.433, 0.03), (0.522, 1), (0.708, 0.82), (0.85, 0.2), (0.95, 0));
                    var weight = b.curve((0, 0), (0.13, -0.14), (0.306, -0.84), (0.47, -0.58), (0.66, 1), (0.76, 0.85), (0.935, -0.06), (1, 0));
                    var tilt = b.curve((0, 0), (0.19, -0.82), (0.325, -0.95), (0.572, 0.87), (0.703, 1), (0.933, -0.09), (1, 0));
                    gaze(scan, -0.87, b.gate(0, 0.084, 0.789, 0.96));
                    headTilt += 0.068 * tilt;
                    roll += 0.070 * weight;
                    hipsX += 32 * weight;
                    hipsY -= 35 * reach;
                    hair += 0.083 * weight - 0.055 * tilt;
                    leftArm += 0.14 * reach;
                    leftElbow -= 0.22 * reach;
                    rightArm += 0.18 * reach;
                    rightElbow += 0.33 * reach;
                    wrist -= 0.35 * reach;
                    lip = b.gate(0.05, 0.18, 0.73, 0.94) * 0.91;
                    lids = Max(lids, Blink((b.t - 0.385) * 3.85));
                    var a = b.gate(0.137, 0.265, 0.719, 0.86);
                    var c = b.gate(0.155, 0.30, 0.695, 0.84);
                    left = Foot.Toes(true, a * (0.201 + 0.032 * weight));
                    right = Foot.Toes(false, -c * (0.201 - 0.032 * weight));
                    break;
                }
            case "sneeze":
                {
                    var inhale = b.curve((0, 0), (0.116, 0.47), (0.185, 0.14), (0.336, 1), (0.396, 0.87), (0.49, 0));
                    var dip = b.curve((0.387, 0), (0.49, 1), (0.556, 0.64), (0.628, 0.71), (0.817, -0.08), (1, 0));
                    var recoil = b.curve((0.407, 0), (0.518, 1), (0.602, 0.52), (0.68, 0.56), (0.854, -0.07), (1, 0));
                    var fold = b.curve((0.072, 0), (0.19, 0.17), (0.27, 0.64), (0.393, 0.99), (0.497, 1), (0.605, 0.96), (0.676, 0.91), (0.872, 0.094), (0.956, -0.016), (1, 0));
                    gaze(-0.53, 0.58, b.gate(0, 0.107, 0.68, 0.93));
                    hipsY += 44 * dip - 21 * inhale;
                    hipsX -= 13 * dip;
                    roll += 0.025 * inhale - 0.075 * dip;
                    headTilt += 0.043 * inhale - 0.105 * recoil;
                    hair += 0.025 * inhale + 0.106 * dip - 0.15 * recoil;
                    leftArm = -1.91 * fold;
                    leftElbow = -0.678 * fold;
                    freeWrist = 1.47 * fold;
                    cover = b.gate(0.121, 0.209, 0.833, 0.919);
                    rightArm -= 0.23 * fold;
                    rightElbow += 0.51 * fold + 0.14 * recoil;
                    wrist += 0.16 * fold - 0.08 * recoil;
                    lids = Max(lids, b.curve((0, 0), (0.142, 0.68), (0.213, 0.30), (0.359, 0.73), (0.42, 1), (0.58, 1), (0.683, 0.52), (0.731, 0.63), (0.828, 0)));
                    lip = b.gate(0, 0.155, 0.706, 0.978);
                    yawn = 0.55 * inhale + 0.73 * dip;
                    frown = 0.84 * fold;
                    cheeks = b.gate(0.251, 0.5, 0.723, 1) * 0.71;
                    break;
                }
            case "butterfly":
                {
                    var raise = b.curve((0.202, 0), (0.26, -0.062), (0.394, 0.93), (0.451, 1), (0.486, 0.975), (0.563, 1), (0.659, 0.974), (0.726, 1.034), (0.903, 0.04), (0.956, -0.033), (1, 0));
                    var tilt = b.curve((0.027, 0), (0.134, -0.93), (0.247, -0.09), (0.392, 0.99), (0.563, 0.55), (0.619, 0.79), (0.771, 0.99), (0.844, 0.58), (0.947, -0.51), (1, 0));
                    var shift = b.curve((0.055, 0), (0.19, -0.71), (0.299, 0), (0.432, 0.8), (0.631, 0.66), (0.793, 1), (0.966, -0.14), (1, 0));
                    headTilt += 0.087 * tilt;
                    roll += 0.043 * shift;
                    hipsX += 16 * shift;
                    hipsY += 8 * raise - 19 * b.gate(0.67, 0.763, 0.816, 0.957);
                    hair += 0.092 * shift - 0.053 * tilt;
                    leftElbow += 0.055 * shift;
                    HoldCandy(new Point(741 + 111 * raise, 581 - 96 * raise), 0.525 * raise, b.gate(0.19, 0.278, 0.913, 1));
                    var focus = Butterfly(t, Candy());
                    var dx = (focus.X - 548) / 288; var dy = (focus.Y - 410) / 325;
                    var distance = Max(1, hypot(dx, dy));
                    gaze(dx / distance, dy / distance, b.gate(0, 0.069, 0.913, 1));
                    lids = Max(lids, Blink((b.t - 0.619) * 5.6));
                    lip = b.curve((0, 0), (0.133, 0.62), (0.316, 0.29), (0.49, 0.99), (0.649, 1), (0.733, 0.041), (1, 0));
                    fond = b.gate(0.419, 0.56, 0.645, 0.78);
                    cheeks = 0.52 * fond;
                    break;
                }
            case "sweet":
                {
                    var attend = b.gate(0, 0.075, 0.79, 0.94);
                    var raise = b.curve((0.03, 0), (0.12, -0.12), (0.275, 1), (0.38, 0.9), (0.65, 1), (0.76, 0.87), (0.93, -0.06), (1, 0));
                    var swivel = b.curve((0.15, 0), (0.25, -0.33), (0.41, 1), (0.52, 0.53), (0.635, -0.31), (0.765, 0.64), (0.88, -0.055), (0.98, 0));
                    rightArm -= 0.235 * raise;
                    rightElbow += -0.15 * raise + 0.095 * swivel;
                    wrist += 0.42 * swivel + 0.76 * raise;
                    spin = b.curve((0.23, 0), (0.45, 3.8), (0.56, 4.35), (0.72, 7.1), (0.87, 2 * PI));
                    gaze(0.80 + 0.16 * swivel, 0.74 - 0.33 * raise, attend);
                    headTilt += 0.052 * raise - 0.014 * swivel;
                    roll += 0.017 * raise;
                    hipsY += 3 * swivel;
                    hair += 0.035 * raise;
                    lids = Max(lids, b.gate(0.754, 0.775, 0.78, 0.81));
                    break;
                }
            case "sleepy":
            case "wake":
            case "grumpyWake":
                {
                    var nap = action == "sleepy";
                    var cross = action == "grumpyWake";
                    var elapsed = t * duration;
                    var settle = new Beat(nap ? Min(elapsed, 2.6) : 2.6);
                    var rise = new Beat(nap ? Max(0, (elapsed - 34.1) / 3.3) : t);
                    if (inBed)
                    {
                        bed = settle.curve((0.14, 0), (0.59, 0.12), (1.71, 0.81), (2.44, 1)) * rise.curve((0.028, 1), (0.12, 0.88), (0.36, 0.08), (0.44, 0));
                    }
                    var d = settle.curve((0, 0), (0.43, 0.08), (1.21, 0.51), (1.57, 0.46), (2.55, 1)) * rise.curve((0, 1), (0.08, 0.92), (0.31, 0.11), (0.51, 0), (1, 0));
                    var loose = settle.curve((0.16, 0), (1.35, 0.43), (2.56, 1)) * rise.curve((0, 1), (0.19, 0.83), (0.45, 0.18), (0.86, 0));
                    var sleep = settle.curve((0.55, 0), (2.51, 1)) * rise.curve((0, 1), (0.285, 0));
                    var lookDown = settle.curve((0, 0), (0.63, 1)) * rise.curve((0, 1), (0.74, 0));
                    var fatigue = settle.curve((0, 0), (0.54, 1)) * rise.curve((0.64, 1), (0.96, 0));
                    var eyes = settle.curve((0, 0), (0.51, 0.16), (1.16, 0.74), (1.49, 0.57), (2.14, 1));
                    var opening = rise.curve((0, 1), (0.075, 0.91), (0.16, 0.49), (0.28, 1), (0.52, 1), (0.664, 0.30), (0.76, 0.17), (0.791, 0.95), (0.844, 0), (1, 0));
                    var stretch = rise.curve((0.066, 0), (0.245, 0.43), (0.409, 0.96), (0.499, 1), (0.588, 0.89), (0.786, 0.15), (0.91, 0));
                    var release = rise.gate(0.54, 0.746, 0.79, 0.95);
                    yawn = rise.curve((0.146, 0), (0.266, 0.49), (0.41, 1), (0.51, 0.93), (0.61, 0.25), (0.696, 0));
                    grumpy = cross ? rise.gate(0.50, 0.655, 0.833, 0.969) : 0;
                    var sigh = 0.5 - 0.5 * Cos(time * (2 * PI / 4.5));
                    var exhale = sigh * sleep;
                    headTilt *= 1 - lookDown;
                    hair *= 1 - lookDown;
                    headTilt += 0.083 * d + 0.008 * exhale - 0.050 * stretch - 0.030 * grumpy;
                    roll += 0.053 * d + 0.039 * stretch - 0.024 * grumpy;
                    hipsX += 21 * d + 7 * stretch - 5 * grumpy;
                    hipsY += 25 * d + 8 * exhale - 18 * stretch + 4 * release;
                    ribOffset *= 1 - 0.92 * sleep;
                    leftArm += -0.17 * loose + 1.83 * stretch;
                    leftElbow += 0.66 * loose + 1.36 * rise.curve((0.124, 0), (0.33, 0.64), (0.462, 1), (0.545, 0.95), (0.72, 0.24), (0.879, 0));
                    freeWrist = rise.curve((0.091, 0), (0.24, 0.52), (0.36, 0.81), (0.505, 0.93), (0.68, 0.78), (0.81, 0.18), (0.905, 0));
                    rightArm += 0.17 * loose - 0.24 * stretch;
                    rightElbow += 0.52 * loose + 0.027 * exhale + 0.27 * stretch;
                    wrist += 0.34 * loose + 0.23 * stretch;
                    if (bed > 0)
                    {
                        var tuck = Smooth((bed - 0.02) / 0.57);
                        var curl = Smooth((bed - 0.42) / 0.54);
                        headTilt -= 0.164 * curl;
                        leftArm += (0.05 - leftArm) * tuck - 0.81 * curl;
                        leftElbow += (-0.47 - leftElbow) * tuck - 1.04 * curl;
                        freeWrist += (0.52 - freeWrist) * curl;
                        rightArm += (0.95 - rightArm) * tuck;
                        rightElbow += (1.13 - rightElbow) * tuck;
                        wrist += (1.06 - wrist) * tuck;
                        left.lift += 112 * Sin(PI * bed);
                        right.lift += 93 * Sin(PI * bed);
                    }
                    hair += -0.055 * loose - 0.021 * stretch + 0.017 * release;
                    gaze(0.12, 0.71, lookDown);
                    gaze(-0.83, 0.08, grumpy);
                    lids = Max(lids, eyes * opening, 0.45 * grumpy);
                    restingLids = fatigue * (1 - 0.77 * stretch) * (1 - 0.81 * grumpy);
                    sleepy = sleep;
                    lip = settle.curve((0.08, 0), (0.71, 0.41), (1.35, 0.90), (1.71, 1)) * rise.curve((cross ? 0.882 : 0.775, 1), (1, 0));
                    frown = 0.92 * grumpy;
                    cheeks = 0.29 * yawn + 0.63 * grumpy;
                    break;
                }
            case "run":
            case "runLeft":
                {
                    var d = action == "run" ? 1 : -1;
                    var drive = b.gate(0.025, 0.16, 0.79, 0.953);
                    var cycle = (t - 0.15) / 0.145;
                    var angle = cycle * 2 * PI;
                    left = new Foot(cycle, drive, d, b.gate(0.049, 0.119, 0.769, 0.842));
                    right = new Foot(cycle + 0.5, drive, d, b.gate(0.119, 0.19, 0.84, 0.912));
                    heading = d * drive;
                    if (d < 0)
                    {
                        turn = b.gate(0.005, 0.123, 0.831, 0.977);
                        lids = Max(lids, b.gate(0.035, 0.052, 0.070, 0.091), b.gate(0.878, 0.893, 0.907, 0.93));
                    }
                    var prep = b.curve((0, 0), (0.073, 19), (0.15, 0), (0.89, 0), (0.946, 12), (0.984, -1.8), (1, 0));
                    hipsX = (d > 0 ? -32 : -49) * heading;
                    hipsY = prep + (23 * Cos(2 * angle - 0.16) - 7) * drive;
                    roll = heading * (0.172 + 0.012 * Cos(2 * angle - 0.49));
                    headTilt -= heading * (0.076 + 0.011 * Cos(2 * angle - 1.06));
                    hair += heading * (0.33 + 0.048 * Cos(2 * angle - 1.48));
                    gaze(0.985 * d, 0.03, b.gate(0, 0.09, 0.85, 1));
                    var swing = d * Sin(angle + 0.17); var follow = d * Sin(angle - 0.11);
                    leftArm = drive * (-0.56 - 0.69 * swing);
                    rightArm = drive * (0.51 + 0.69 * swing);
                    var foreL = d > 0 ? -0.36 - 0.77 * follow : 3.50 - 0.73 * follow;
                    var foreR = d > 0 ? -0.23 + 0.48 * follow : -3.01 + 0.48 * follow;
                    leftElbow = (foreL - 0.973) * drive - leftArm;
                    rightElbow += (foreR + 0.561) * drive - rightArm;
                    freeWrist = drive * (d > 0 ? 0.85 : 1.095);
                    var gripAngle = 0.15 + d * 0.60 + 0.13 * follow;
                    wrist += drive * (gripAngle - foreR - 0.561);
                    break;
                }
            case "hop":
            case "cheer":
                {
                    var high = action == "cheer";
                    var launch = high ? 0.23 : 0.205; var touch = high ? 0.61 : 0.72;
                    var air = Max(0, Min(1, (t - launch) / (touch - launch)));
                    var flight = 4 * air * (1 - air);
                    var recovery = high ? 0.17 : 0.218;
                    var crouch = b.curve((0, 0), (launch * 0.69, 38), (launch, 0), (touch, 0), (touch + 0.08, high ? 33 : 28), (touch + recovery, high ? -3 : -1.5), (1, 0));
                    var height = flight * (high ? 162 : 131);
                    hipsY = crouch - height;
                    headTilt += (high ? 0.042 : -0.029) * flight;
                    roll += (high ? -0.042 : 0.023) * flight;
                    hair += flight * 0.051 - crouch * 0.0008;
                    left.lift = height + (high ? 102 : 25) * flight;
                    right.lift = height + (high ? 21 : 43) * flight;
                    left.toe = 0.22 * flight;
                    right.toe = -0.18 * flight;
                    left.travel = -31 * flight;
                    right.travel = 21 * flight;
                    leftArm = flight * 0.46;
                    leftElbow = -flight * (high ? 2.48 : 0.44);
                    rightArm = -flight * (high ? 0.41 : 0.29);
                    rightElbow += flight * (high ? -0.23 : 0.4);
                    wrist += (high ? 0.98 : 0.32) * flight;
                    if (high) { lids = Max(lids, b.gate(0.25, 0.30, 0.48, 0.55)); }
                    gaze(0, -0.7, flight);
                    break;
                }
            case "music":
                {
                    var a = 2 * PI * 6 * t; var sway = Sin(a) * w;
                    hipsX = 26 * sway; roll = 0.046 * sway;
                    headTilt += Sin(a - 0.75) * w * 0.038;
                    hipsY += w * 9 * Cos(2 * a);
                    hair += 0.047 * w * Sin(a - 1.34);
                    rightElbow += 0.14 * w * Sin(2 * a - 0.45);
                    wrist += 0.14 * w * Sin(2 * a - 0.94);
                    lids = Max(lids, b.gate(0.29, 0.32, 0.48, 0.52), b.gate(0.69, 0.72, 0.77, 0.81));
                    break;
                }
            case "stars":
                {
                    var scan = b.curve((0, 0), (0.115, 0.96), (0.545, -0.99), (0.635, -0.83), (0.9, 0.92), (1, 0));
                    var watch = b.gate(0, 0.11, 0.90, 1);
                    gaze(scan, -1, watch);
                    headTilt += 0.069 * scan;
                    hipsY -= watch * 5;
                    roll += 0.026 * scan;
                    rightElbow += 0.22 * watch;
                    hair += 0.035 * scan;
                    break;
                }
            case "nod":
                {
                    var dip = b.curve((0, 0), (0.095, -0.21), (0.29, 1), (0.465, 0.13), (0.64, 0.73), (0.87, -0.056), (1, 0));
                    hipsY += 15 * dip; roll += 0.012 * dip;
                    hair -= dip * 0.022; headTilt += 0.033 * dip;
                    gaze(0, 0.73, Max(0, dip));
                    lids = Max(lids, b.gate(0.21, 0.285, 0.32, 0.404));
                    break;
                }
            case "tilt":
            case "ask":
            case "busy":
                {
                    var lean = b.curve((0.03, 0), (0.19, 0.17), (0.38, 1), (0.62, 0.89), (0.735, 0.99), (0.96, -0.05), (1, 0));
                    var dir = action == "tilt" ? -1.0 : 0.74;
                    gaze(dir * 0.79, action == "busy" ? -0.65 : -0.17, b.gate(0, 0.13, 0.74, 0.98));
                    headTilt += dir * 0.097 * lean;
                    roll += dir * 0.04 * lean;
                    rightElbow += 0.23 * lean;
                    hair -= dir * 0.051 * lean;
                    lip = action == "busy" ? w : 0;
                    break;
                }
            case "shy":
            case "wink":
                {
                    var shy = action == "shy";
                    var flick = b.curve((0, 0), (0.14, -0.17), (0.398, 1), (0.68, 0.72), (1, 0));
                    headTilt += (shy ? -0.064 : 0.052) * flick;
                    roll += 0.025 * flick;
                    rightElbow += (shy ? -0.22 : 0.13) * flick;
                    cheeks = w * (shy ? 1 : 0.45);
                    if (shy)
                    {
                        gaze(-0.81, 0.62, b.gate(0, 0.145, 0.68, 0.94));
                        hipsY += flick * 9;
                        lids = Max(lids, b.gate(0.26, 0.29, 0.36, 0.435));
                    }
                    else { lids = Blink(t * duration - 0.105, true); }
                    break;
                }
            case "pout":
                {
                    var seal = b.gate(0.018, 0.174, 0.795, 0.971);
                    var fill = b.curve((0.132, 0), (0.34, 0.36), (0.56, 0.33), (0.704, 0.29), (0.862, 0));
                    var swivel = b.curve((0.09, 0), (0.41, 1), (0.69, 0.93), (0.934, -0.03), (1, 0));
                    lip = seal; frown = 0.62 * seal; puff = fill; cheeks = 0.23 * seal + 0.86 * fill;
                    headTilt -= 0.036 * swivel;
                    roll -= 0.012 * swivel;
                    hipsX -= 6 * swivel; hipsY -= 5 * fill;
                    rightElbow += 0.086 * swivel;
                    wrist += 0.045 * fill;
                    hair += 0.017 * swivel;
                    gaze(-0.83, -0.15, b.gate(0.052, 0.204, 0.706, 0.913));
                    lids = Max(lids, b.gate(0.702, 0.73, 0.74, 0.79));
                    break;
                }
            case "upset":
                {
                    cheeks = w * 0.6;
                    lip = b.gate(0, 0.14, 0.81, 1); frown = lip;
                    headTilt -= 0.034 * w;
                    hipsY += 16 * w;
                    rightElbow += 0.19 * w;
                    gaze(-0.55, 0.75, w);
                    break;
                }
            case "pat":
                {
                    var side = patSide;
                    var reach = b.curve((0, 0), (0.11, -0.085), (0.34, 1), (0.48, 0.65), (0.62, 0.93), (0.84, 0.18), (0.94, -0.035), (1, 0));
                    var settle = b.curve((0, 0), (0.12, 5), (0.32, -8), (0.50, 6), (0.65, -4), (0.85, 2), (1, 0));
                    var follow = b.gate(0.05, 0.38, 0.57, 0.98);
                    gaze(0.64 * side, -0.66, b.gate(0, 0.085, 0.77, 1));
                    headTilt += side * 0.109 * reach;
                    roll += side * 0.041 * follow;
                    hipsX += side * 9 * follow;
                    hipsY += settle;
                    hair += side * 0.069 * (follow - reach);
                    rightElbow -= 0.071 * follow;
                    wrist += 0.10 * follow;
                    lids = Max(lids, b.curve((0.115, 0), (0.20, 0.66), (0.265, 1), (0.55, 1), (0.69, 0.46), (0.79, 0.26), (0.925, 0)));
                    fond = b.curve((0.055, 0), (0.28, 0.90), (0.41, 1), (0.59, 0.91), (0.78, 0.67), (1, 0));
                    cheeks = b.curve((0.09, 0), (0.28, 0.91), (0.45, 1), (0.66, 0.85), (0.88, 0.38), (1, 0));
                    lip = b.curve((0.055, 0), (0.21, 0.65), (0.35, 1), (0.55, 1), (0.75, 0.60), (1, 0));
                    break;
                }
            case "lifted":
                {
                    var ease = Smooth(t * duration / 0.14);
                    var freedom = Smooth((1110 - grip) / 230);
                    var lift = freedom * ease; var drag = trail * freedom;
                    left.travel = -13 * lift + 18 * drag; right.travel = 13 * lift + 21 * drag;
                    left.toe = 0.078 * lift; right.toe = -0.078 * lift;
                    left.lift = 14 * lift; right.lift = 19 * lift;
                    hair -= 0.028 * drag;
                    if (grip < 510)
                    {
                        leftArm -= 0.043 * drag;
                        rightElbow += 0.072 * drag;
                    }
                    break;
                }
            case "land":
                {
                    var settle = b.curve((0, 0), (0.21, 34), (0.47, -6), (0.72, 3), (1, 0));
                    hipsY = settle; hair += 0.00038 * settle;
                    rightElbow += settle * 0.003;
                    break;
                }
        }
        otherLid = action == "wink" ? 0 : lids;
    }
}
