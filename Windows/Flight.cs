using System.Text.RegularExpressions;
using System.Text.Json;
using static System.Math;

namespace Darling;

// The ship's static paths are shared with RigShuttle.swift. The two passes
// straddle the pilot, whose nose bridge is the common point (520, 417).
internal sealed class Shuttle : FrameworkElement
{
    static readonly Dictionary<string, string> inks = new()
    {
        ["wine"] = "B00839",
        ["plum"] = "431932",
        ["ruby"] = "F32240",
        ["white"] = "FFFDFB",
        ["lilac"] = "DCD8EC",
        ["coral"] = "FF8590"
    };
    static readonly DrawingGroup engine = Layer("engine");
    static readonly DrawingGroup rear = Layer("hull", "crest", "seat");
    static readonly DrawingGroup well = Layer("well");
    static readonly DrawingGroup guard = Layer("door");
    static readonly DrawingGroup nose = Layer("mask");
    static readonly Geometry glass = Geometry.Parse("M-448,233 C-474,-555 253,-700 478,-80 L524,183 Q118,367 -448,233Z");
    static readonly Geometry arch = Geometry.Parse("M-448,233 C-474,-555 253,-700 478,-80 L524,183");
    static readonly Geometry shine = Geometry.Parse("M-436,223 C-467,-433 126,-685 429,-163 C130,-585 -374,-401 -381,216Z M43,-397 C230,-389 432,-233 489,167 L438,183 C334,-220 266,-317 43,-397Z");
    static readonly Geometry sparkle = Geometry.Parse("M112,0 Q8,8 0,112 Q-8,8 -112,0 Q-8,-8 0,-112 Q8,-8 112,0Z");
    static DrawingGroup Layer(params string[] names)
    {
        var art = Hub.Source("RigShuttle");
        var picture = new DrawingGroup();
        using (var g = picture.Open())
        {
            foreach (string name in names)
            {
                var body = art.Split("private func " + (name == "well" ? "seat" : name) + "(")[1].Split("private func ")[0];
                if (name is "seat" or "well") body = body.Split("g.translateBy(x:0,y:125)")[name == "seat" ? 0 : 1];
                foreach (Match match in Regex.Matches(body, @"fill\((\w+),\s*(\[\[[\d,\s\[\]-]+\]\])(?:,\s*(\d+))?\)"))
                {
                    var ink = match.Groups[1].Value;
                    var rows = JsonSerializer.Deserialize<double[][]>(match.Groups[2].Value)!;
                    var shape = new StreamGeometry();
                    using (var c = shape.Open())
                    {
                        c.BeginFigure(new Point(rows[0][0], rows[0][1]), true, true);
                        foreach (var p in rows.Skip(1))
                        {
                            Point end = new(p[^2], p[^1]);
                            if (p.Length == 6) c.BezierTo(new(p[0], p[1]), new(p[2], p[3]), end, true, true);
                            else if (p.Length == 4) c.QuadraticBezierTo(new(p[0], p[1]), end, true, true);
                            else c.LineTo(end, true, true);
                        }
                    }
                    var edge = int.TryParse(match.Groups[3].Value, out var width) ? new Pen(Ui.Brush("#431932"), width) { LineJoin = PenLineJoin.Round } : null;
                    g.DrawGeometry(Ui.Brush("#" + (inks.TryGetValue(ink, out var value) ? value : ink[2..])), edge, shape);
                }
            }
        }
        if (picture.Children.Count == 0) throw new InvalidDataException("Missing shuttle artwork");
        picture.Freeze(); return picture;
    }
    public const double Duration = 2.46;
    public double Progress;
    public readonly bool Inbound;
    readonly Portrait pilot = new() { Width = 1220, Height = 1710 };
    readonly Point stance, dock;
    readonly double scale, lane, initialScale;
    readonly Motion resting;
    readonly Ornament? effect;
    readonly Matrix tucked;
    public readonly Rect Home;
    public readonly string Edge;
    public double Reveal => Edge == "" ? 0 : .39;
    public double End => Duration + Reveal;
    public Shuttle(Rect area, Rect home, int height, bool inbound, Portrait? actor = null, double duration = 1)
    {
        Width = area.Width; Height = area.Height; Inbound = inbound; Home = home;
        Edge = actor?.Edge ?? ""; Progress = inbound ? End : 0;
        resting = !inbound && actor?.Pose != null ? actor.Pose : new Motion("", 0, 1, 0, default, 0, 0, false, 1, 0, 0);
        if (!inbound && actor != null && actor.Action != "")
            effect = new(actor.Action, actor.Phase, duration, actor.PatSide, 1, resting.bed);
        initialScale = actor?.Unit > 0 ? actor.Unit : height / 1435d;
        scale = Min(initialScale, Min(Width / 2400, Height / 2220));
        var center = new Point(home.Left - area.Left + home.Width / 2, home.Top - area.Top + home.Height / 2);
        // Portrait.Stage puts the nose bridge 18 units right and 213 above center.
        stance = center + new Vector(18, -213) * initialScale;
        if (Edge != "")
        {
            tucked = actor!.HeadTransform();
            tucked.Translate(home.Left - area.Left, home.Top - area.Top);
            stance = new(Clamp(center.X, 930 * scale, Width - 930 * scale), Clamp(center.Y, 790 * scale, Height - 1060 * scale));
        }
        lane = stance.X < Width / 2 ? 1 : -1;
        dock = new(Clamp(stance.X + lane * 284 * scale, 1120 * scale, Width - 1120 * scale), Clamp(stance.Y + 245 * scale, 1020 * scale, Height - 885 * scale));
        pilot.Measure(new Size(1220, 1710)); pilot.Arrange(new Rect(0, 0, 1220, 1710));
        RenderOptions.SetBitmapScalingMode(this, BitmapScalingMode.HighQuality);
    }
    internal Motion Joints(double u)
    {
        double t = Max(0, u - Reveal), direction = Inbound ? -lane : lane;
        var b = new Motion.Beat(t);
        var m = new Motion("", 0, 1, resting.clock + u, default, 0, 0, false, 1, 0, 0);
        m.music = Sound.Playing ? 1 : 0;
        double settle = 1 - Motion.Smooth(u / (resting.bed > 0 ? .52 : .32));
        if (settle > 0)
        {
            m.Blend(resting, settle);
            m.Carry = resting.Carry with { Angle = resting.Carry.Angle * settle };
            void Fade(Ornament item)
            {
                var phase = item.Phase + u / item.Duration;
                if (phase < 1) (m.Fading ??= new()).Add(item with { Phase = phase, Opacity = item.Opacity * settle });
            }
            if (resting.Fading != null) foreach (var item in resting.Fading) Fade(item);
            if (effect.HasValue) Fade(effect.Value);
        }
        var lift = b.gate(.585, .77, .86, 1.043);
        var greet = b.gate(.012, .215, .355, .576) * Motion.Smooth(u / .185);
        var ready = b.curve((.6, 0), (1, 1));
        var lower = b.curve((.353, 0), (.508, 54), (.60, 0));
        m.hipsY += lower;
        m.roll += .064 * lower / 54 + .028 * lift;
        m.headTilt += b.curve((0, 0), (.203, -.078), (.445, .086), (.65, -.03), (.99, .075), (1.18, -.048), (1.5, .012)) * (1 - settle);
        m.look.X += direction * b.curve((.307, 0), (.48, .82), (.72, .53), (1, .15), (1.46, .83));
        m.look.Y += b.curve((.29, 0), (.58, .60), (.94, .81), (1.3, -.38));
        m.lip += b.gate(.38, .515, .56, .76) * .96;
        double squeeze = b.gate(.957, 1.026, 1.085, 1.17);
        m.lids = Max(m.lids, Max(squeeze, b.gate(.119, .196, .308, .389) * (1 - settle)));
        m.otherLid = Max(m.otherLid, squeeze);
        m.cheeks = Max(m.cheeks, .39 * greet);
        m.hair += (Inbound ? -1 : 1) * b.curve((.28, 0), (.538, -.048), (.736, .139), (.839, .036), (1, -.113), (1.173, .037), (1.36, 0));
        m.left.lift += b.curve((.565, 0), (.725, 111), (.83, 130), (1.06, 65));
        m.right.lift += b.curve((.594, 0), (.793, 84), (.904, 99), (1.06, 74));
        m.left.travel += 24 * lift; m.right.travel += 44 * lift;
        m.left.toe += .24 * lift; m.right.toe -= .16 * lift;
        m.leftArm += greet * (Inbound ? 1.28 : 1.55) + .32 * lift - .22 * ready;
        m.leftElbow += greet * (Inbound ? 2.37 : 1.71) - .89 * lift - .21 * ready;
        m.freeWrist += greet * (Inbound ? 1.54 : 1.34 + .27 * Sin((t - .179) * 36));
        m.palm = Max(m.palm, greet);
        m.rightArm += .13 * greet - .37 * lift + .4 * ready;
        m.rightElbow += .19 * greet + .33 * lift + .79 * ready;
        m.wrist += .22 * lift + .52 * ready;
        return m;
    }
    static void Canopy(DrawingContext g, double closed, bool front)
    {
        double mix = Motion.Smooth(closed / .48);
        if (front && mix == 0) return;
        g.PushTransform(new RotateTransform((1 - closed) * 1.08 * 180 / PI, 495, 185));
        if (!front) g.DrawGeometry(Ui.Brush("#C7174F6D"), new Pen(Ui.Brush("#431932"), 18), glass);
        g.PushOpacity(front ? mix : 1 - mix);
        g.DrawGeometry(Ui.Brush("#2E0BA2B9"), null, glass);
        g.DrawGeometry(Ui.Brush("#908BF4FF"), null, shine);
        g.Pop();
        if (front) g.PushOpacity(mix);
        g.DrawGeometry(null, new Pen(Ui.Brush("#431932"), 40), arch);
        g.DrawGeometry(null, new Pen(Ui.Brush("#DCD8EC"), 24), arch);
        g.DrawGeometry(null, new Pen(Ui.Brush("#FFFDFB"), 13), arch);
        if (front) g.Pop();
        g.Pop();
    }
    readonly record struct PathSample(Matrix Hull, double Zoom, Point Axis, double Rise, double Lift, double Pitch);
    PathSample PathAt(double t)
    {
        var b = new Motion.Beat(t); double direction = Inbound ? -lane : lane;
        var f = Clamp((t - 1.61) / .66, 0, 1); var travel = f * f * (1.57 - .57 * f);
        var rise = b.curve((.27, 1260), (.54, 645), (.80, 220), (.98, 2), (1.07, 38), (1.22, -9), (1.4, 0), (1.61, 46), (1.77, -35));
        var surge = b.curve((.33, -152), (.8, -35), (1.12, 0), (1.38, 0), (1.61, -56), (1.78, 14));
        var pitch = b.curve((.32, .14), (.90, 0), (1.09, .024), (1.3, 0), (1.53, .055), (1.76, -.072), (2.06, -.14));
        var dx = Min(Width * .62, Max(240, scale * 2760)); var dy = Min(Height * .65, Max(155, scale * 1980));
        var axis = new Point(dock.X + direction * scale * surge + lane * dx * travel, dock.Y + rise * scale - dy * travel);
        var zoom = scale * (1 - .71 * travel);
        var hull = Matrix.Identity;
        hull.Rotate(pitch * 180 / PI); hull.Scale(direction * zoom, zoom); hull.Translate(axis.X, axis.Y);
        return new(hull, zoom, axis, rise, dy * travel, pitch * direction);
    }
    static readonly Point[] jets = [new(-748, 546), new(-474, 654)];
    static readonly Brush bright = Ui.Brush("#F7FFFF"), cyan = Ui.Brush("#35ECF3"), glow = Ui.Brush("#05CEDD");
    static readonly Geometry plume = Geometry.Parse("M-22,-53 Q-150,-78 -348,0 Q-150,78 -22,53 C4,38 4,-38 -22,-53Z");
    static readonly Geometry flame = Geometry.Parse("M-18,-45 Q-153,-55 -327,-4 L-205,7 -125,34 -23,37Z");
    static readonly Geometry core = Geometry.Parse("M-25,-36 Q-118,-32 -268,0 Q-111,12 -25,33 C0,16 0,-16 -25,-36Z");
    static void Engines(DrawingContext g, double thrust)
    {
        for (int i = 0; i < jets.Length; i++)
        {
            var jet = jets[i];
            g.PushTransform(new TranslateTransform(jet.X, jet.Y));
            g.PushTransform(new RotateTransform(-32));
            g.DrawDrawing(engine);
            if (thrust > 0)
            {
                g.PushTransform(new ScaleTransform((12 + (i == 0 ? 314 : 252) * thrust) / 326, 1, -22, 0));
                g.DrawGeometry(glow, null, plume);
                g.DrawGeometry(cyan, null, flame);
                g.DrawGeometry(bright, null, core);
                g.Pop();
            }
            g.Pop(); g.Pop();
        }
    }
    void Exhaust(DrawingContext g, double t, Matrix hull)
    {
        if (t <= 1.60) return;
        var b = new Motion.Beat(t);
        double amplitude = b.gate(1.60, 1.90, 2.17, 2.45);
        var previous = hull;
        for (int i = 1; i <= 15; i++)
        {
            var next = PathAt(Min(Duration, t + (Inbound ? 1 : -1) * i * .016)).Hull;
            double width = 1 - i / 16d;
            void Trail(Brush color, double size, double alpha)
            {
                var pen = new Pen(color, Max(.55, size * scale * width)) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
                g.PushOpacity(alpha * width * amplitude);
                foreach (var jet in jets) g.DrawLine(pen, previous.Transform(jet), next.Transform(jet));
                g.Pop();
            }
            Trail(glow, 72, .22); Trail(cyan, 25, .85); Trail(bright, 9, .94);
            previous = next;
        }
        double flash = b.gate(2.058, 2.191, 2.208, 2.443);
        if (flash <= 0) return;
        var q = PathAt(2.115).Hull.Transform(new Point(495, -285));
        g.PushTransform(new TranslateTransform(q.X, q.Y));
        g.PushTransform(new ScaleTransform(scale * flash, scale * flash));
        g.PushOpacity(flash); g.DrawGeometry(Ui.Brush("#FFB82B"), null, sparkle);
        g.Pop(); g.Pop(); g.Pop();
    }
    protected override void OnRender(DrawingContext g)
    {
        var t = Max(0, Progress - Reveal); var b = new Motion.Beat(t);
        double visible = b.curve((.32, 0), (.57, 1), (2.08, 1), (2.27, 0)), board = b.curve((.81, 0), (1.17, 1)), closed = b.curve((1.06, 0), (1.5, 1));
        var (hull, zoom, axis, rise, height, pitch) = PathAt(t);
        Exhaust(g, t, hull);
        if (visible <= 0 && t >= .8) return;
        var vessel = new MatrixTransform(hull);
        bool seated = t >= .80;
        g.PushOpacity(visible);
        if (visible > 0)
        {
            g.PushTransform(vessel);
            double thrust = b.curve((1.34, 0), (1.54, .5), (1.69, 1), (2.23, .84));
            Engines(g, thrust);
            g.DrawDrawing(rear);
            g.PushTransform(new ScaleTransform(1, 1 - .6 * board, 0, 125));
            g.DrawDrawing(well); g.Pop();
            Canopy(g, closed, false);
            if (closed < .5) g.DrawDrawing(nose);
            g.Pop();
        }
        double cast = b.curve((.586, 0), (.813, .64), (1.025, 1)), depth = b.curve((.587, 0), (.85, .79), (1.025, 1));
        double ps = initialScale + (zoom - initialScale) * depth, ready = b.curve((.6, 0), (1, 1));
        var bend = b.curve((.58, 0), (.65, -165), (.765, -285), (.849, -235), (1.027, 0));
        var landed = b.curve((.97, 0), (1.064, 43), (1.158, -10), (1.27, 0));
        var pt = new Point(stance.X + (axis.X - stance.X) * cast, stance.Y + (dock.Y - stance.Y) * depth + bend * ps + (rise * ready + landed) * scale - height);
        pilot.Pose = Joints(Progress);
        var placement = Matrix.Identity;
        placement.Translate(-628, -642);
        placement.Scale(ps, ps); placement.Rotate(pitch * ready * 180 / PI);
        placement.Translate(pt.X, pt.Y);
        if (Progress < Reveal)
        {
            var start = pilot.HeadTransform(); start.Invert(); start *= tucked;
            var eye = new Point(628, 642);
            var first = start.Transform(eye);
            var f0 = Motion.Smooth(Progress / Reveal);
            var current = first + (stance - first) * f0;
            placement.RotateAt(Atan2(start.M12, start.M11) * (1 - f0) * 180 / PI, pt.X, pt.Y);
            placement.Translate(current.X - pt.X, current.Y - pt.Y);
        }
        void DrawPilot()
        {
            g.PushTransform(new MatrixTransform(placement)); pilot.RenderPose(g); g.Pop();
        }
        if (seated)
        {
            g.PushClip(new RectangleGeometry(new Rect(-1300, -1700, 2600, 2470 - 355 * board)) { Transform = vessel });
            DrawPilot(); g.Pop();
        }
        if (visible > 0)
        {
            g.PushTransform(vessel);
            Canopy(g, closed, true);
            if (closed > 0) { g.PushOpacity(Min(1, closed * 2)); g.DrawDrawing(nose); g.Pop(); }
            double bottom = 795 - 350 * board;
            var lip = new StreamGeometry();
            using (var line = lip.Open())
            {
                line.BeginFigure(new(-720, 30), true, true);
                line.PolyLineTo([new(570, 30),
                    new(567, 704 - 304 * board),
                    new(390, bottom),
                    new(210, bottom + 10),
                    new(-101, 811),
                    new(-472, 790),
                    new(-680, 731)], true, true);
            }
            g.PushClip(lip);
            g.PushTransform(new TranslateTransform(0, 462 * (1 - board) - 34 * closed));
            g.DrawDrawing(guard); g.Pop(); g.Pop(); g.Pop();
        }
        g.Pop();
        if (!seated) DrawPilot();
    }
}

internal static partial class Hub
{
    static Window? flight;
    static Shuttle? ship;
    static double lastFlight;
    static void EndFlight()
    {
        var old = flight;
        flight = null; ship = null;
        old?.Close();
    }
    static void Fly(bool show)
    {
        if (ship == null)
        {
            var area = WorkArea(PetBounds);
            ship = new Shuttle(area, PetBounds, O.Height, show, actor, Duration(actor.Action));
            flight = Overlay(ship); flight.Left = area.Left; flight.Top = area.Top;
            if (Testing) flight.Opacity = 0;
            flight.SourceInitialized += (_, _) => PassMouse(flight, true);
            // Show can synchronously run CompositionTarget.Rendering. The first
            // frame must never consume the idle time since the previous trip.
            lastFlight = double.PositiveInfinity;
            flight.Show(); FollowDesktop(flight);
        }
        // Do not change the shot's facing or curve when the user reverses
        // direction. Only the clock reverses, starting at the last drawn frame.
        lastFlight = Time;
        StartAnimation();
        pet.Hide(); badge?.Hide(); DismissSpeech(false);
    }
    static void StepFlight()
    {
        if (ship == null || !double.IsFinite(lastFlight)) return;
        double now = Time;
        if (PetBounds != ship.Home || O.Edge != ship.Edge || !Testing && (!SystemParameters.ClientAreaAnimation || Presenting || Fullscreen()))
        {
            EndFlight(); SyncPet(); return;
        }
        ship.Progress = Clamp(ship.Progress + Max(0, now - lastFlight) * (visible ? -.94 : 1), 0, ship.End);
        lastFlight = now;
        if (visible ? ship.Progress <= 0 : ship.Progress >= ship.End)
        {
            if (visible)
            {
                var landing = ship.Joints(0);
                handoff.Resume(landing, now, poseGeneration);
                actor.Action = ""; actor.Pose = landing; actor.InvalidateVisual();
                look = landing.look; lastGaze = now;
            }
            EndFlight(); SyncPet(); if (visible) Speak("recall");
        }
        else ship.InvalidateVisual();
    }
}
