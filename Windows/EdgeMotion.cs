using static System.Math;

namespace Darling;

// Gestures.swift's EdgePlacement in Windows desktop coordinates (Y down).
// Focus is the screen position of the same landmark on the forehead in
// every orientation. Only the final conversion to window space is local.
internal readonly record struct EdgePose(string Edge, Point Focus, double Scale, double Angle, double Open, double? RestY = null)
{
    public static readonly Point Head = new(520, 345);
    static readonly Point Center = new(502, 630);
    public static double Turn(string edge) => edge switch
    {
        "left" => 1.02,
        "right" => -1.30,
        "top" => PI - .16,
        _ => -.085
    };
    public static double Depth(string edge) => edge switch { "left" => 555, "right" => 548, _ => 558 };
    public static Vector Inward(string edge) => edge switch
    {
        "left" => new(1, 0),
        "right" => new(-1, 0),
        "top" => new(0, 1),
        _ => new(0, -1)
    };

    public Matrix Map
    {
        get
        {
            var m = Matrix.Identity;
            m.Translate(-Head.X, -Head.Y);
            m.Rotate(Angle * 180 / PI);
            m.Scale(Scale, Scale);
            m.Translate(Focus.X, Focus.Y);
            return m;
        }
    }
    public Point Source(Point point)
    {
        var m = Map;
        m.Invert();
        return m.Transform(point);
    }
    public EdgePose Pin(Point source, Point point) => this with { Focus = Focus + (point - Map.Transform(source)) };
    public static EdgePose Upright(string edge, Rect frame) =>
        new EdgePose(edge, default, frame.Width / 1220, 0, 1).Pin(Center, new(frame.Left + frame.Width / 2, frame.Top + frame.Height / 2));
    public static EdgePose Tucked(string edge, Rect frame, double depth)
    {
        bool side = edge is "left" or "right";
        var anchor = new Point(side ? edge == "left" ? frame.Left : frame.Right : frame.Left + frame.Width / 2,
            side ? frame.Top + frame.Height / 2 : edge == "top" ? frame.Top : frame.Bottom);
        var p = new EdgePose(edge, default, frame.Width / (side ? 700 : 1030), Turn(edge), 0).Pin(new(520, depth), anchor);
        return p with { RestY = p.Focus.Y };
    }
    public Rect Canvas
    {
        get
        {
            var c = Map.Transform(Center);
            return new(c.X - 610 * Scale, c.Y - 855 * Scale, 1220 * Scale, 1710 * Scale);
        }
    }
    public Rect Envelope(Rect box)
    {
        double span = Ceiling(Sqrt(1220 * 1220 + 1710 * 1710) * Scale) + 2;
        double w = Min(box.Width, span), h = Min(box.Height, span);
        var c = Map.Transform(Center);
        return new(Clamp(Round(c.X - w / 2), box.Left, Max(box.Left, box.Right - w)),
            Clamp(Round(c.Y - h / 2), box.Top, Max(box.Top, box.Bottom - h)), w, h);
    }
    public EdgePose Blend(EdgePose end, double t) =>
        new(Edge, Focus + (end.Focus - Focus) * t, Scale + (end.Scale - Scale) * t,
            Angle + (end.Angle - Angle) * t, Open + (end.Open - Open) * t, end.RestY ?? RestY);

    // Rotate behind the top boundary. The inverted head exits before the
    // upright boots descend, so the body never sweeps across the desktop.
    public EdgePose Visible(Rect box)
    {
        if (Edge != "top" || Open >= 1) return this;
        if (Open < .32)
        {
            double u = Open / .32, y = RestY ?? box.Top + 220 * Scale;
            return this with { Focus = new(Focus.X, y + (box.Top - 326 * Scale - y) * u * u), Angle = Turn(Edge) };
        }
        double v = (Open - .32) / .68, hidden = box.Top - 1120 * Scale;
        return this with { Focus = new(Focus.X, hidden + (Focus.Y - hidden) * (v + v * v * (1 - v))), Angle = 0 };
    }
}

// A live dock follows the original full-panel grab. A pull starts at the
// currently painted angle, even if the user catches a release in progress.
internal sealed class EdgeMotion
{
    public readonly Rect Box;
    public readonly string Edge;
    public readonly Point Grip;
    readonly Point origin;
    readonly EdgePose start;
    readonly bool entering;
    readonly double depth;
    Point point;
    double began, last, baseAmount, duration;
    bool docking = true;
    EdgePose from, target;
    public EdgePose Pose { get; private set; }
    public bool Released { get; private set; }
    public bool Done { get; private set; }
    public Rect Destination { get; private set; }
    public string FinalEdge => target.Open == 0 ? Edge : "";
    public bool Free => entering && !docking && Pose.Open == 1 && !Released;
    public Point Pointer => point;
    public Vector Delta => point - origin;
    public Rect Panel(EdgePose view) => entering && !Released && Pose.Open == 0 ? DockFrame() : view.Envelope(Box);

    public EdgeMotion(EdgePose initial, Point pointer, Rect box, bool entering, double depth, double time)
    {
        if (!entering && initial.Edge == "top" && initial.Angle == 0) initial = initial with { Open = 1 };
        start = Pose = initial;
        origin = point = pointer;
        Edge = initial.Edge; Box = box; Grip = initial.Source(origin);
        this.entering = entering; this.depth = depth;
        began = last = time;
    }
    double Height => 1435 * start.Scale;
    double Travel => Clamp(Height * (Edge == "top" ? .67 : .44), 58, 215);
    double Inward => Vector.Multiply(Delta, EdgePose.Inward(Edge));
    bool OpenOnRelease => start.Open * Travel + Inward > 18;
    EdgePose Straight => (start with { Open = 1, Angle = 0 }).Pin(Grip, point);

    Rect DockFrame()
    {
        bool side = Edge is "left" or "right";
        double w = (side ? 700 : 1030) * start.Scale, h = (side ? 1030 : 700) * start.Scale;
        var c = Straight.Map.Transform(new Point(502, 630));
        if (entering) c.Y -= side ? Height * .20 : 0;
        else
        {
            // Solve the transverse origin from the grabbed point so a slide
            // parallel to the border ends without a recentering step.
            var local = EdgePose.Tucked(Edge, new(0, 0, w, h), depth).Map.Transform(Grip);
            c = point - new Vector(local.X - w / 2, local.Y - h / 2);
        }
        double x = Clamp(c.X - w / 2, Box.Left, Max(Box.Left, Box.Right - w));
        double y = Clamp(c.Y - h / 2, Box.Top, Max(Box.Top, Box.Bottom - h));
        return new(Edge == "left" ? Box.Left : Edge == "right" ? Box.Right - w : x,
            Edge == "top" ? Box.Top : Edge == "bottom" ? Box.Bottom - h : y, w, h);
    }
    double Amount(double now, bool animated)
    {
        double end = docking ? 1 : 0;
        double seconds = Max(.075, (Edge == "top" ? .335 : .225) * Abs(end - baseAmount));
        return animated ? baseAmount + (end - baseAmount) * Motion.Smooth((now - began) / seconds) : end;
    }

    public void Move(Point pointer, double now, bool animated)
    {
        point = pointer;
        if (entering)
        {
            var full = Straight.Canvas;
            double gap = Edge switch
            {
                "left" => full.Left - Box.Left,
                "right" => Box.Right - full.Right,
                "top" => full.Top - Box.Top,
                _ => Box.Bottom - full.Bottom
            };
            bool next = gap <= (docking ? 26 : 8);
            if (docking != next)
            {
                baseAmount = Amount(now, animated);
                began = now; docking = next;
            }
        }
        Advance(now, animated);
    }
    public void Hold(double now)
    {
        // The user can catch a settling pose. Keep the remaining glide
        // time intact until the press becomes a drag or a click.
        began += Max(0, now - last);
        last = now;
    }
    public void Advance(double now, bool animated)
    {
        if (Done) return;
        if (Released)
        {
            double t = animated ? (now - began) / duration : 1;
            Done = t >= 1;
            Pose = Done ? target : from.Blend(target, Motion.Smooth(t));
        }
        else if (entering)
            Pose = Straight.Blend(EdgePose.Tucked(Edge, DockFrame(), depth), Amount(now, animated));
        else if (!animated)
            Pose = start.Pin(Grip, point);
        else
        {
            double step = Clamp(now - last, 0, 1d / 30) / (Edge == "top" ? .32 : .17);
            double goal = Edge == "top" ? OpenOnRelease ? 1 : 0 :
                Inward >= 0 ? start.Open + (1 - start.Open) * Motion.Smooth(Inward / Travel) :
                Max(0, start.Open + Inward / Travel);
            double open = Pose.Open + Clamp(goal - Pose.Open, -step, step);
            double angle = start.Open < 1 && open >= start.Open ? start.Angle * (1 - open) / (1 - start.Open) :
                EdgePose.Turn(Edge) * (1 - open);
            Pose = (start with { Angle = angle, Open = open }).Pin(Grip, point);
            if (Edge == "top")
            {
                double x = start.Focus.X + Delta.X;
                Pose = Pose with { Focus = new(x + (Straight.Focus.X - x) * open, Straight.Focus.Y) };
            }
        }
        last = now;
    }
    public void Release(double now, bool animated, bool snap)
    {
        Advance(now, animated);
        bool tuck = entering ? docking : !OpenOnRelease;
        var frame = Straight.Canvas;
        double Align(double v, double low, double high)
        {
            high = Max(low, high);
            if (snap && v - low < 23) return low;
            if (snap && high - v < 23) return high;
            return Clamp(v, low, high);
        }
        Destination = tuck ? DockFrame() : new Rect(Align(frame.Left, Box.Left, Box.Right - frame.Width),
            Align(frame.Top, Box.Top, Box.Bottom - frame.Height), frame.Width, frame.Height);
        from = Pose;
        target = tuck ? EdgePose.Tucked(Edge, Destination, depth) : EdgePose.Upright(Edge, Destination);
        double distance = (target.Focus - from.Focus).Length, rotation = Abs(target.Angle - from.Angle);
        duration = entering ? Max(.085, Abs(target.Open - from.Open) * (Edge == "top" ? .32 : .21)) :
            Min(.43, .12 + Min(.16, distance / Height * .27) + .086 * rotation);
        Released = true; began = now;
        Advance(now, animated && (distance >= .75 || rotation >= .007));
    }
}
