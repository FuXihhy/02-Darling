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
    static readonly DrawingGroup rear = Layer("hull", "crest", "seat");
    static readonly DrawingGroup guard = Layer("door");
    static readonly DrawingGroup nose = Layer("mask");
    static DrawingGroup Layer(params string[] names)
    {
        var art = Hub.Source("RigShuttle");
        var picture = new DrawingGroup();
        using (var g = picture.Open())
        {
            foreach (string name in names)
            {
                var body = art.Split("private func " + name + "(")[1].Split("private func ")[0];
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
    public bool Inbound;
    readonly Portrait pilot = new() { Width = 1220, Height = 1710 };
    readonly Point stance, dock;
    readonly double scale, lane;
    public Shuttle(Rect area, Rect home, int height, bool inbound)
    {
        Width = area.Width; Height = area.Height; Inbound = inbound; Progress = inbound ? Duration : 0;
        scale = Min(height / 1435d, Min(Width / 2400, Height / 2220));
        stance = new(home.Left - area.Left + home.Width / 2 + 10 * scale, home.Top - area.Top + home.Height / 2 - 223 * scale);
        lane = stance.X < Width / 2 ? 1 : -1;
        dock = new(Clamp(stance.X + lane * 284 * scale, 1120 * scale, Width - 1120 * scale), Clamp(stance.Y + 245 * scale, 1020 * scale, Height - 885 * scale));
        pilot.Measure(new Size(1220, 1710)); pilot.Arrange(new Rect(0, 0, 1220, 1710));
        RenderOptions.SetBitmapScalingMode(this, BitmapScalingMode.HighQuality);
    }
    protected override void OnRender(DrawingContext g)
    {
        var t = Progress; var b = new Motion.Beat(t); double direction = Inbound ? -lane : lane;
        double visible = b.curve((.32, 0), (.57, 1), (2.08, 1), (2.27, 0)), board = b.curve((.81, 0), (1.17, 1)), closed = b.curve((1.06, 0), (1.5, 1));
        var f = Clamp((t - 1.61) / .66, 0, 1); var travel = f * f * (1.57 - .57 * f);
        var rise = b.curve((.27, 1260), (.54, 645), (.80, 220), (.98, 2), (1.07, 38), (1.22, -9), (1.4, 0), (1.61, 46), (1.77, -35));
        var surge = b.curve((.33, -152), (.8, -35), (1.12, 0), (1.38, 0), (1.61, -56), (1.78, 14));
        var pitch = b.curve((.32, .14), (.90, 0), (1.09, .024), (1.3, 0), (1.53, .055), (1.76, -.072), (2.06, -.14));
        var dx = Min(Width * .62, Max(240, scale * 2760)); var dy = Min(Height * .65, Max(155, scale * 1980));
        var axis = new Point(dock.X + direction * scale * surge + lane * dx * travel, dock.Y + rise * scale - dy * travel);
        var zoom = scale * (1 - .71 * travel);
        void Hull()
        {
            g.PushOpacity(visible); g.PushTransform(new TranslateTransform(axis.X, axis.Y));
            g.PushTransform(new ScaleTransform(direction * zoom, zoom)); g.PushTransform(new RotateTransform(pitch * 180 / PI));
        }
        void EndHull() { g.Pop(); g.Pop(); g.Pop(); g.Pop(); }
        if (visible > 0)
        {
            Hull();
            double thrust = b.curve((1.34, 0), (1.54, .5), (1.69, 1), (2.23, .84));
            foreach (var x in new[] { new Point(-748, 546), new Point(-474, 654) })
            {
                g.DrawLine(new Pen(Ui.Brush("#07C8CF"), 94) { EndLineCap = PenLineCap.Round }, x, x + new Vector(-335, 209) * thrust);
                g.DrawEllipse(Ui.Brush("#A0F8FD"), new Pen(Ui.Brush("#64485F"), 26), x, 65, 80);
            }
            g.DrawDrawing(rear); EndHull();
        }
        double cast = b.curve((.586, 0), (.813, .64), (1.025, 1)), depth = b.curve((.587, 0), (.85, .79), (1.025, 1));
        double ps = scale + (zoom - scale) * depth, ready = b.curve((.6, 0), (1, 1));
        var bend = b.curve((.58, 0), (.65, -165), (.765, -285), (.849, -235), (1.027, 0));
        var pt = new Point(stance.X + (axis.X - stance.X) * cast, stance.Y + (dock.Y - stance.Y) * depth + bend * ps + rise * ready * scale - dy * travel);
        var lift = b.gate(.585, .77, .86, 1.043); var greet = b.gate(.012, .215, .355, .576);
        var m = new Motion("", 0, 1, t, new Point(direction * ready, 0), b.gate(.957, 1.026, 1.085, 1.17), 0, false, 1, 0, 0);
        m.leftArm += greet * (Inbound ? 1.28 : 1.55) + .32 * lift - .22 * ready;
        m.leftElbow += greet * (Inbound ? 2.37 : 1.71) - .89 * lift - .21 * ready;
        m.freeWrist += greet * (Inbound ? 1.54 : 1.34 + .27 * Sin((t - .179) * 36));
        m.rightArm += .13 * greet - .37 * lift + .4 * ready;
        m.rightElbow += .19 * greet + .33 * lift + .79 * ready;
        m.wrist += .22 * lift + .52 * ready; m.left.lift = 130 * lift; m.right.lift = 99 * lift;
        pilot.Pose = m;
        g.PushOpacity(1 - Motion.Smooth((t - 2.08) / .19));
        g.PushTransform(new TranslateTransform(pt.X, pt.Y)); g.PushTransform(new RotateTransform(pitch * direction * ready * 180 / PI));
        g.PushTransform(new ScaleTransform(ps, ps)); g.PushTransform(new TranslateTransform(-620, -632));
        g.PushClip(new RectangleGeometry(new Rect(0, 0, 1220, 1710 - board * 668))); pilot.RenderPose(g);
        g.Pop(); g.Pop(); g.Pop(); g.Pop(); g.Pop(); g.Pop();
        if (visible > 0)
        {
            Hull();
            g.PushOpacity(closed); g.DrawEllipse(Ui.Brush("#2A8BF4FF"), new Pen(Ui.Brush("#DAFFFF"), 18), new Point(20, -61), 468, 385); g.Pop();
            g.DrawDrawing(nose);
            g.PushTransform(new TranslateTransform(0, 462 * (1 - board) - 34 * closed));
            g.DrawDrawing(guard); g.Pop(); EndHull();
        }
    }
}

internal static partial class Hub
{
    static Window? flight;
    static Shuttle? ship;
    static double lastFlight;
    static void EndFlight()
    {
        flight?.Close(); flight = null; ship = null;
    }
    static void Fly(bool show)
    {
        if (ship == null)
        {
            var area = WorkArea(PetBounds);
            ship = new Shuttle(area, PetBounds, O.Height, show);
            flight = Overlay(ship); flight.Left = area.Left; flight.Top = area.Top;
            flight.SourceInitialized += (_, _) => PassMouse(flight, true);
            flight.Show(); FollowDesktop(flight);
        }
        lastFlight = Time;
        frames!.Interval = TimeSpan.FromMilliseconds(24);
        pet.Hide(); badge?.Hide(); bubble?.Hide();
    }
    static void StepFlight()
    {
        if (ship == null) return;
        double now = Time;
        ship.Progress = Clamp(ship.Progress + (now - lastFlight) * (visible ? -.94 : 1), 0, Shuttle.Duration);
        lastFlight = now;
        if (visible ? ship.Progress <= 0 : ship.Progress >= Shuttle.Duration)
        {
            EndFlight(); SyncPet(); if (visible) Speak("recall");
        }
        else ship.InvalidateVisual();
    }
}
