using static System.Math;

namespace Darling;

// The rig is in source pixels, y down, even when the OS scales the window.
internal readonly record struct CarryPose(Point Grip, double Angle, double Trail)
{
    public Matrix Transform
    {
        get
        {
            var m = Matrix.Identity;
            if (Angle != 0) m.RotateAt(Angle * 180 / PI, Grip.X, Grip.Y);
            return m;
        }
    }
    public static bool CanFlex(Point grip, int side) =>
        grip.Y < 1090 || (grip.X - 502) * side < 0 || grip.X is < 280 or > 735;

    public void Flex(ref Motion.Foot foot, int side)
    {
        if (Angle == 0 || !CanFlex(Grip, side)) return;
        bool lowRight = Angle + foot.toe > 0;
        var top = side < 0 ? new Point(402, 1232) : new Point(635, 1236);
        double edge = side < 0 ? lowRight ? 460 : 317 : lowRight ? 699 : 540;
        var sole = Motion.Rotate(new Point(edge, 1455), top.X, top.Y, foot.toe) + new Vector(foot.travel, -foot.lift);
        double extra = Max(0, Transform.Transform(sole).Y - 1455);
        foot.lift += extra * extra / (extra + 6) / Cos(Angle);
    }
}

// MotionCarry.swift. Only pointer displacement drives the pendulum. Sampling
// the display clock must still settle it when the pointer has stopped moving.
internal sealed class CarrySwing
{
    const double Smoothing = .043;
    readonly double height, lever, offset, positive, negative;
    double last, speed, velocity, theta;
    double? released;
    CarryPose pose;
    public bool Active { get; private set; } = true;
    public CarrySwing(Point grip, double size, double time)
    {
        pose = new(grip, 0, 0); last = time; height = Max(1, size);
        lever = Tanh((815 - grip.Y) / 140);
        offset = Clamp((502 - grip.X) / 375, -1, 1);
        positive = Limit(grip, 1); negative = Limit(grip, -1);
    }
    static double Limit(Point grip, int sign)
    {
        ReadOnlySpan<Point> outline = [
            new(99, 1060),
            new(98, 812),
            new(202, 190),
            new(362, 0),
            new(688, 0),
            new(816, 120),
            new(912, 145),
            new(914, 492),
            new(943, 700),
            new(940, 968),
            new(906, 1060),
            new(sign < 0 ? 306 : 470, CarryPose.CanFlex(grip, -1) ? 1399 : 1455),
            new(sign < 0 ? 530 : 713, CarryPose.CanFlex(grip, 1) ? 1399 : 1455)];
        var frame = new Rect(-89, -206, 1182, 1670);
        double lo = 0, hi = .46;
        for (int i = 0; i < 9; i++)
        {
            double mid = (lo + hi) / 2;
            var turn = new CarryPose(grip, sign * mid, 0).Transform;
            bool fits = true;
            foreach (var p in outline) if (!frame.Contains(turn.Transform(p))) { fits = false; break; }
            if (fits) lo = mid; else hi = mid;
        }
        return lo;
    }
    public void Move(Vector delta, double time)
    {
        if (!Active || released.HasValue) return;
        Sample(time);
        // Windows screen Y grows downward. AppKit screen Y grows upward.
        speed = Clamp(speed + (lever * delta.X - offset * delta.Y * .53) / (height * Smoothing), -14, 14);
    }
    public void Release(double time)
    {
        if (!Active || released.HasValue) return;
        Sample(time); released = last; speed = 0;
    }
    public CarryPose Sample(double time)
    {
        if (!Active || time <= last) return pose;
        if (released.HasValue && time - released.Value >= .34)
        {
            Active = false;
            return pose = default;
        }
        double remaining = Min(1.5, time - last);
        last = time;
        double spring = released.HasValue ? 305 : 182, damping = released.HasValue ? 21 : 9.2;
        while (remaining > 0)
        {
            double dt = Min(remaining, 1d / 240);
            remaining -= dt;
            double drive = .31 * Tanh(speed / 2.65);
            speed *= Exp(-dt / Smoothing);
            velocity += (spring * (drive - Sin(theta)) - damping * velocity) * dt;
            theta += velocity * dt;
        }
        double cap = theta < 0 ? negative : positive;
        double weight = 1 - Motion.Smooth((time - (released ?? time)) / .34);
        return pose = new(pose.Grip, weight * cap * Tanh(theta / Max(.001, cap)), weight * Tanh(velocity / 3));
    }
}
