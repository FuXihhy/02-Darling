using System.Windows.Input;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using static Darling.Ui;
using static System.Math;

namespace Darling;

internal readonly record struct OrbitArc(Point Origin, double Radius, double Axis, double Step, double Scale)
{
    public double Button => Round(36 * Scale);
    public double Hit => Max(24, Button + 4);
    public Point At(double index)
    {
        double angle = Axis + (1 - index) * Step;
        return Origin + new Vector(Radius * Cos(angle), -Radius * Sin(angle));
    }
    public static OrbitArc Fit(Rect pet, string edge, Rect area, double scale, Rect avoid)
    {
        const double rad = PI / 180;
        var head = new Point(pet.Left + pet.Width * .5, pet.Top + pet.Height * (edge == "" ? 1d / 3 : .5));
        double direction = edge switch { "left" => 0, "right" => 180, "top" => -90, _ => 90 };
        Rect face = edge == "" ? new(head.X - pet.Width * .27, head.Y - pet.Height * .19, pet.Width * .54, pet.Height * .38) :
            Rect.Inflate(pet, -pet.Width * .06, -pet.Height * .08);
        var body = Rect.Inflate(pet, -pet.Width * .23, -pet.Height * .125);
        double inset = Round(36 * scale) + 10, hit = Max(24, inset - 6);
        double clearance = edge == "" ? Max((face.Width * .5 + inset) / Sin(65 * rad), pet.Height * .24 + inset) : 0;
        double reach = (edge == "" ? pet.Height * .34 : Max(pet.Width, pet.Height) * .55) + 39;
        double ideal = Max(clearance, Max(96, reach) * scale);
        double minimum = Asin(Min(1, (inset + hit + 2) / (2 * ideal))) * 2 / rad;
        double preferred = edge == "" ? 65 : Min(65, Max(minimum, 44 + 33 * (scale - .7)));
        double depth = (edge is "left" or "right" ? pet.Width : pet.Height) * .56;
        double shift = edge == "" ? 0 : Max(0, depth + inset + 1 - ideal * Cos(preferred * rad));
        var pivot = head + new Vector(shift * Cos(direction * rad), -shift * Sin(direction * rad));
        var safe = Rect.Inflate(area, -inset, -inset);
        double Cost(Point p, Rect rect)
        {
            if (rect.IsEmpty) return 0;
            var v = new Vector(Max(0, Max(rect.Left - p.X, p.X - rect.Right)), Max(0, Max(rect.Top - p.Y, p.Y - rect.Bottom)));
            return Max(0, inset - v.Length);
        }
        double low = double.MaxValue;
        var result = new OrbitArc(head, ideal, direction * rad, 1.1, scale);
        foreach (double r in new[] { ideal, ideal + 34 * scale, ideal * .83, ideal + 78 * scale, 102 * scale })
            foreach (double degrees in new[] { preferred, 65, 54, 44, 36, 28, 23 })
            {
                if (2 * r * Sin(degrees * rad / 2) <= inset + hit + 1) continue;
                for (int delta = 0; delta < 40; delta++)
                {
                    double turn = (delta + 1) / 2 * (delta % 2 == 0 ? -9 : 9), axis = (direction + turn) * rad;
                    bool reverse = Abs(Cos(axis)) > Abs(Sin(axis)) ? Cos(axis) < 0 : Sin(axis) < 0;
                    var arc = new OrbitArc(pivot, r, axis, (reverse ? -1 : 1) * degrees * rad, scale);
                    Rect range = new(arc.At(0), arc.At(2)); range.Union(arc.At(1));
                    if (range.Width > safe.Width || range.Height > safe.Height) continue;
                    var drift = new Vector(Clamp(0, safe.Left - range.Left, safe.Right - range.Right), Clamp(0, safe.Top - range.Top, safe.Bottom - range.Bottom));
                    double score = Abs(turn) * .8 + Abs(r - ideal) + Abs(preferred - degrees) * 1.6 + 2.5 * drift.Length;
                    if (score >= low) continue;
                    arc = arc with { Origin = pivot + drift };
                    for (int i = 0; i < 3; i++) score += 110 * Cost(arc.At(i), face) + 8 * Cost(arc.At(i), body) + 28 * Cost(arc.At(i), avoid);
                    if (score == 0) return arc;
                    if (score < low) { low = score; result = arc; }
                }
            }
        return result;
    }
}

internal static partial class Hub
{
    static void Locate(Canvas c, FrameworkElement el, Point center, double d)
    {
        el.Width = el.Height = d;
        Canvas.SetLeft(el, center.X - d / 2); Canvas.SetTop(el, center.Y - d / 2); c.Children.Add(el);
    }
    static FrameworkElement Disk(int index, OrbitArc arc, bool hot)
    {
        double d = arc.Button * 2, s = Max(17, Round(28 * arc.Scale)), font = Max(9.5, Round(26 * Sqrt(arc.Scale)) / 2);
        var color = hot ? Brushes.White : Red;
        string label = index == 0 ? "互动" : index == 1 ? "工作台" : "隐藏02";
        var mark = index == 2 ? Cargo.Mark(s) : Icon(index == 0 ? "horn.fill" : "dashboard", s, color);
        var text = Text(label, font, hot ? Brushes.White : Tone("#472B39", "#FDF5F9"), true);
        text.HorizontalAlignment = HorizontalAlignment.Center;
        var content = Col(mark, text); content.VerticalAlignment = VerticalAlignment.Center;
        var disk = new Border
        {
            Background = hot ? new LinearGradientBrush(Brush("#F65E76").Color, Brush("#C8254A").Color, 90) : Tone("#FFFCF9", "#312831"),
            BorderBrush = Brushes.White,
            BorderThickness = new Thickness(1.3),
            CornerRadius = new CornerRadius(d),
            Effect = Shadow(5 * arc.Scale, 3 * arc.Scale, .22),
            Child = new Border
            {
                Margin = new Thickness(1.5),
                CornerRadius = new CornerRadius(d),
                BorderThickness = new Thickness(d >= 48 ? .8 : 0),
                BorderBrush = Brush(hot ? "#FFB0BF" : "#F4CDD1"),
                Child = content
            }
        };
        var panel = new Grid(); panel.Children.Add(disk);
        if (hot) panel.Children.Add(new Ellipse { Margin = new Thickness(-3.5), Stroke = Brushes.White, StrokeThickness = 1.3 });
        return panel;
    }
    static Canvas OrbitLayer(OrbitArc arc, int hot, double side)
    {
        var canvas = new Canvas { Width = side, Height = side, Background = Brushes.Transparent };
        double tail = (arc.Button + Max(10, 19 * arc.Scale)) / (arc.Radius * Abs(arc.Step));
        var curve = new PointCollection();
        for (int i = 0; i <= 96; i++) curve.Add(arc.At(-tail + (2 + 2 * tail) * i / 96));
        foreach (var (color, thick) in new[] { ("#1F662D52", 4 * Sqrt(arc.Scale)), ("#FFF9ED", 2 * Sqrt(arc.Scale)), ("#DB7F93", .85) })
            canvas.Children.Add(new Polyline { Points = curve, Stroke = Brush(color), StrokeThickness = thick, StrokeDashArray = thick < 1 ? new DoubleCollection { 1, 6 * Sqrt(arc.Scale) } : null });
        foreach (var p in new[] { curve[0], curve[^1] }) Locate(canvas, Icon("sparkle", 10, Brushes.White), p, 10);
        for (int i = 0; i < 3; i++) Locate(canvas, Disk(i, arc, hot == i), arc.At(i), arc.Button * 2);
        return canvas;
    }
    internal static FrameworkElement OrbitSample(double scale)
    {
        double radius = 96 * scale, y = (208 + radius + Round(36 * scale) + 10 - 34) / 2;
        var arc = new OrbitArc(new Point(170, y), radius, PI / 2, 65 * PI / 180, scale);
        var c = OrbitLayer(arc, -1, 340); c.Height = 208;
        var portrait = new Portrait
        {
            Width = 90,
            Height = 126,
            Pose = new Motion("", 0, 1, 0, default, 0, 0, false, 1, 0, 0),
            Clip = new EllipseGeometry(new Point(45, 43), 26, 26)
        };
        Locate(c, new Ellipse { Fill = Brush("#CCFFFFFF"), Stroke = Brushes.White }, arc.Origin, 52);
        Canvas.SetLeft(portrait, 125); Canvas.SetTop(portrait, y - 43); c.Children.Add(portrait);
        return new Border { CornerRadius = new CornerRadius(12), Child = c, Background = new LinearGradientBrush(Tone("#CCD4F0", "#292A42").Color, Tone("#FFE6D9", "#523947").Color, 90) };
    }
    static void OpenOrbit()
    {
        CloseOrbit(); InterruptPointer(); bubble?.Hide();
        var pointer = PhysicalPointer(); var work = WorkArea(PetBounds);
        var arc = OrbitArc.Fit(PetBounds, O.Edge, work, O.Orbit, badge?.IsVisible == true ? Connect.ThoughtBounds() : Rect.Empty);
        double half = arc.Radius + arc.Button + 13;
        var panel = arc with { Origin = new Point(half, half) };
        var area = OrbitLayer(panel, -1, 2 * half);
        var win = Overlay(area, true); orbit = win; win.Topmost = true;
        win.Left = arc.Origin.X - half; win.Top = arc.Origin.Y - half;
        var choices = new Action[] { Interact, () => Go("我的 02"), () => Visible(false) };
        int At(Point p)
        {
            for (int i = 0; i < 3; i++) if ((p - panel.At(i)).Length <= arc.Hit) return i;
            return -1;
        }
        int hot = -1;
        void Select(Point p) { int i = At(p); CloseOrbit(); if (i >= 0) choices[i](); }
        win.PreviewMouseMove += (_, e) =>
        {
            int i = At(e.GetPosition(win)); if (i == hot) return;
            hot = i;
            area.Cursor = hot >= 0 ? Cursors.Hand : Cursors.Arrow;
            area.Children.RemoveRange(area.Children.Count - 3, 3);
            for (int j = 0; j < 3; j++) Locate(area, Disk(j, arc, hot == j), panel.At(j), arc.Button * 2);
        };
        win.PreviewMouseDown += (_, e) => { e.Handled = true; if (e.ChangedButton == MouseButton.Left) Select(e.GetPosition(win)); else CloseOrbit(); };
        win.PreviewMouseRightButtonUp += (_, e) => { e.Handled = true; if ((PhysicalPointer() - pointer).Length > 10) Select(e.GetPosition(win)); };
        win.KeyDown += (_, e) => { if (e.Key == Key.Escape) CloseOrbit(); };
        win.Deactivated += (_, _) => { if (orbit == win) CloseOrbit(); };
        win.Closed += (_, _) => { if (orbit == win) orbit = null; };
        win.Show(); win.Activate(); win.CaptureMouse();
        if (SystemParameters.ClientAreaAnimation) area.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromSeconds(.15)));
    }
    static FrameworkElement Speech(string message, bool link)
    {
        var lines = message.Split('\n', 2);
        var body = Col(Text(lines[0], 14, Tone("#542C38", "#FFEDF3"), true)); body.MaxWidth = 253;
        if (lines.Length > 1) body.Children.Add(Text(lines[1], 12, Muted));
        var dot = new Border { Background = Pale, Width = 25, Height = 25, CornerRadius = new CornerRadius(13), Child = Icon("heart.fill", 14, Red), Margin = new Thickness(0, 0, 8, 0), VerticalAlignment = VerticalAlignment.Center };
        var contents = Row(dot, body);
        if (link) { var arrow = Icon("chevron.right", 12, Red); arrow.Margin = new Thickness(8, 0, 0, 0); contents.Children.Add(arrow); }
        var ivory = Tone("#FFFCF9", "#312831"); var line = Tone("#F1A4A6", "#A75D72");
        var card = new Border
        {
            Background = ivory,
            BorderBrush = line,
            BorderThickness = new Thickness(1),
            Padding = new Thickness(10, 8, 13, 8),
            CornerRadius = new CornerRadius(15),
            Child = contents
        };
        var tail = new System.Windows.Shapes.Path { Data = Geometry.Parse("M0,0 Q3,0 6,6 Q8,9 10,6 Q13,0 16,0"), Stroke = line, Fill = ivory, StrokeThickness = 1, Margin = new Thickness(0, -1.5, 0, 0), HorizontalAlignment = HorizontalAlignment.Center };
        var box = Col(card, tail); box.Margin = new Thickness(5); box.Effect = Shadow(4, 1.7, .16);
        return box;
    }
}
