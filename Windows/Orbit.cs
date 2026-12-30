using System.Windows.Input;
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
    public static OrbitArc Fit(Rect pet, string edge, Rect area, double scale, params Rect[] avoid)
    {
        var blockers = avoid.Where(r => !r.IsEmpty && area.IntersectsWith(r)).ToArray();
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
                    for (int i = 0; i < 3; i++)
                    {
                        var p = arc.At(i);
                        score += 110 * Cost(p, face) + 8 * Cost(p, body);
                        foreach (var rect in blockers) score += 28 * Cost(p, rect);
                    }
                    if (score == 0) return arc;
                    if (score < low) { low = score; result = arc; }
                }
            }
        return result;
    }
}

internal static partial class Planner
{
    internal static IEnumerable<Window> OrbitWindows()
    {
        foreach (var pin in pins.Values) if (pin.IsVisible) yield return pin;
        if (reminder?.IsVisible == true) yield return reminder;
    }
}

internal static partial class Connect
{
    internal static IEnumerable<Rect> OrbitFrames()
    {
        if (floatWindow is { IsVisible: true } w) yield return new Rect(w.Left, w.Top, w.ActualWidth, w.ActualHeight);
        // Cover only the travelling card, not its full transparent path.
        if (flying is { IsVisible: true } f && film.Source != null)
        {
            var rect = film.Box;
            rect.Offset(f.Left, f.Top);
            yield return rect;
        }
    }
}

internal static partial class Hub
{
    internal static Rect[] OrbitObstacles()
    {
        var frames = Connect.OrbitFrames().ToList();
        foreach (var w in Planner.OrbitWindows()) frames.Add(new(w.Left, w.Top, w.ActualWidth, w.ActualHeight));
        if (badge is { IsVisible: true } dot) frames.Add(new(dot.Left, dot.Top, dot.ActualWidth, dot.ActualHeight));
        return frames.Where(r => double.IsFinite(r.X + r.Y) && r.Width > 0 && r.Height > 0).ToArray();
    }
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
    static Window? orbitPanel;
    static OrbitArc orbitLayout;
    static OrbitInput? orbitInput;
    sealed class OrbitInput(Action<int> highlight, Action<int> select)
    {
        public int Hot { get; private set; } = -1;
        int pressed = -1;
        bool dragged, overHide;
        public void Reset()
        {
            pressed = -1;
            dragged = overHide = false;
            Hover(-1);
        }
        void Hover(int index)
        {
            if (Hot == index) return;
            Hot = index;
            highlight(index);
        }
        public void Move(int index, bool right, double distance)
        {
            if (right)
            {
                if (!dragged && distance <= 6) return;
                dragged = true;
                overHide = index == 2;
            }
            Hover(index);
        }
        public void ReleaseRight(int index, double distance)
        {
            if (!dragged && distance <= 6) return;
            // A distant up event alone must never hide the companion.
            select(index == 2 && !overHide ? -1 : index);
        }
        public void Press(int index)
        {
            pressed = index;
            if (index < 0) select(-1);
            else Hover(index);
        }
        public void ReleaseLeft(int index)
        {
            if (pressed >= 0) select(pressed == index ? index : -1);
        }
        public bool KeyDown(Key key, bool shift)
        {
            switch (key)
            {
                case Key.Escape: select(-1); return true;
                case Key.Enter: case Key.Space: select(Hot < 0 ? 1 : Hot); return true;
                case Key.Tab:
                case Key.Left:
                case Key.Up:
                case Key.Right:
                case Key.Down:
                    bool back = key is Key.Left or Key.Up || shift;
                    Hover(back ? (Hot < 0 ? 2 : (Hot + 2) % 3) : (Hot + 1) % 3);
                    return true;
                default: return false;
            }
        }
    }
    static Point orbitPointer;
    static readonly PanelAnimator orbitFade = new(.15, .13, t =>
    {
        if (orbitPanel?.Content is Canvas area)
        {
            double fade = Motion.Smooth(t);
            area.Opacity = fade;
            if (area.RenderTransform is ScaleTransform zoom) zoom.ScaleX = zoom.ScaleY = .91 + .09 * fade;
        }
    }, show =>
    {
        if (!show) { var old = orbitPanel; orbitPanel = null; orbitInput = null; old?.Close(); }
    });
    static void ForceCloseOrbit()
    {
        var w = orbitPanel;
        orbit = orbitPanel = null; orbitInput = null;
        orbitFade.Cancel();
        w?.ReleaseMouseCapture();
        w?.Close();
    }
    static void CloseOrbit()
    {
        if (!visible || Presenting || quitting) { ForceCloseOrbit(); return; }
        var w = orbit;
        orbit = null;
        if (w == null) return;
        w.ReleaseMouseCapture();
        PassMouse(w, true);
        orbitFade.Start(false, 1);
    }
    static void OpenOrbit()
    {
        if (orbit != null || !PetVisible || pass || Presenting || quitting) return;
        InterruptPointer(); DismissSpeech();
        orbitPointer = PhysicalPointer();
        var work = WorkArea(PetBounds);
        var arc = OrbitArc.Fit(PetBounds, O.Edge, work, O.Orbit, OrbitObstacles());
        if (orbitPanel is { } returning && orbitFade.Running && orbitLayout == arc)
        {
            orbit = returning;
            orbitInput!.Reset();
            PassMouse(returning, false);
            if (!panelProbe) { returning.Activate(); returning.Focus(); returning.CaptureMouse(); }
            orbitFade.Start(true, 0);
            return;
        }
        if (orbitPanel != null) ForceCloseOrbit();
        orbitLayout = arc;
        double half = arc.Radius + arc.Button + 13;
        var panel = arc with { Origin = new Point(half, half) };
        var area = OrbitLayer(panel, -1, 2 * half);
        area.RenderTransform = new ScaleTransform(.91, .91, half, half); area.Opacity = 0;
        var win = Overlay(area, !panelProbe); orbit = orbitPanel = win; win.Topmost = true;
        win.Focusable = true;
        if (Testing && Main.Opacity == 0) win.Opacity = 0;
        win.Left = arc.Origin.X - half; win.Top = arc.Origin.Y - half;
        var choices = new Action[] { Interact, () => Go("我的 02"), () => Visible(false) };
        int At(Point p)
        {
            for (int i = 0; i < 3; i++) if ((p - panel.At(i)).Length <= arc.Hit) return i;
            return -1;
        }
        // Build highlights once. Crossing a disk only changes visibility.
        var lights = new FrameworkElement[3];
        for (int j = 0; j < lights.Length; j++)
        {
            var light = lights[j] = Disk(j, arc, true);
            light.Visibility = Visibility.Hidden;
            Locate(area, light, panel.At(j), arc.Button * 2);
        }
        void Highlight(int hot)
        {
            area.Cursor = hot >= 0 ? Cursors.Hand : Cursors.Arrow;
            for (int j = 0; j < lights.Length; j++) lights[j].Visibility = hot == j ? Visibility.Visible : Visibility.Hidden;
        }
        void Select(int i)
        {
            if (orbit != win) return;
            CloseOrbit();
            if (i >= 0) choices[i]();
        }
        var input = orbitInput = new OrbitInput(Highlight, Select);
        double Distance() => (PhysicalPointer() - orbitPointer).Length / VisualTreeHelper.GetDpi(win).DpiScaleX;
        win.PreviewMouseMove += (_, e) =>
        {
            if (orbit == win) input.Move(At(e.GetPosition(area)), e.RightButton == MouseButtonState.Pressed, Distance());
        };
        win.PreviewMouseDown += (_, e) =>
        {
            if (orbit != win) return;
            e.Handled = true;
            if (e.ChangedButton == MouseButton.Left) input.Press(At(e.GetPosition(area)));
            else CloseOrbit();
        };
        win.PreviewMouseLeftButtonUp += (_, e) => { e.Handled = true; if (orbit == win) input.ReleaseLeft(At(e.GetPosition(area))); };
        win.PreviewMouseRightButtonUp += (_, e) => { e.Handled = true; if (orbit == win) input.ReleaseRight(At(e.GetPosition(area)), Distance()); };
        win.PreviewKeyDown += (_, e) =>
        {
            if (orbit == win) e.Handled = input.KeyDown(e.Key, Keyboard.Modifiers.HasFlag(ModifierKeys.Shift));
        };
        win.Deactivated += (_, _) => { if (orbit == win) CloseOrbit(); };
        win.Closed += (_, _) =>
        {
            if (orbit == win) orbit = null;
            if (orbitPanel == win) { orbitPanel = null; orbitInput = null; orbitFade.Cancel(); }
        };
        win.Show();
        if (!panelProbe) { win.Activate(); win.Focus(); win.CaptureMouse(); }
        if (orbit == win) orbitFade.Start(true, 0);
    }
}
