namespace Darling;

internal static partial class Cargo
{
    private static readonly SolidColorBrush Rose = Ui.Tone("#C63349", "#FF7A8A");
    private static readonly SolidColorBrush Accent = Ui.Tone("#C7354C", "#FF7A8A");
    private static readonly SolidColorBrush Secondary = Ui.Tone("#7C7B7B", "#B3B2B2");
    private static readonly SolidColorBrush Label = Ui.Tone("#292828", "#F2F1F1");
    private static readonly SolidColorBrush ActionFill = Ui.Tone("#18C63349", "#17FF7A8A");
    private static readonly SolidColorBrush IconFill = Ui.Tone("#0C000000", "#0CFFFFFF");
    private static readonly SolidColorBrush CardFill = Ui.Tone("#FFFFFF", "#303030");
    // CargoViewCard keeps the primary action and selected disk dark red under white glyphs.
    private static readonly SolidColorBrush PrimaryFill = Ui.Brush("#C63349");
    private static readonly SolidColorBrush DiskFill = Ui.Brush("#C7354C");

    // Keep the Swift canvas coordinates. A frozen DrawingImage scales cleanly across monitors.
    private static Image Vector(double width, double height, double unitsX, double unitsY, Action<DrawingContext> draw)
    {
        var group = new DrawingGroup();
        using (var g = group.Open())
        {
            g.DrawRectangle(Brushes.Transparent, null, new Rect(0, 0, unitsX, unitsY));
            draw(g);
        }
        var image = new DrawingImage(group);
        image.Freeze();
        return new Image
        {
            Source = image,
            Width = width,
            Height = height,
            Stretch = Stretch.Uniform,
            IsHitTestVisible = false,
            VerticalAlignment = VerticalAlignment.Center,
            HorizontalAlignment = HorizontalAlignment.Center,
            UseLayoutRounding = false,
            SnapsToDevicePixels = false
        };
    }

    private static Pen RoundPen(Brush brush, double width) => new(brush, width)
    {
        StartLineCap = PenLineCap.Round,
        EndLineCap = PenLineCap.Round,
        LineJoin = PenLineJoin.Round
    };

    // PlannerNotes.swift, PlannerPinSymbol 3. Small sizes use a wider visor and fewer plate seams.
    public static FrameworkElement Mark(double size) => Vector(size, size, 100, 100, g =>
    {
        bool small = size < 25;
        double edge = small ? 3.8 : 2.3;
        const string ink = "#401934", pearl = "#FFFDF9", shadow = "#D6D4E7",
            red = "#F32240", garnet = "#B10836", amber = "#FFB916";
        void Fill(string path, string color, string? outline = null, double? width = null) =>
            g.DrawGeometry(Ui.Brush(color), outline == null ? null : RoundPen(Ui.Brush(outline), width ?? edge),
                Geometry.Parse(path));

        Fill(small ? "M2 52 Q29 17 79 8 Q38 24 2 52 Z" : "M2 52 Q29 17 79 8 Q38 21 2 52 Z", "#0ABAC5");
        if (!small) Fill("M16 46 Q51 16 77 10 Q44 23 16 46 Z", "#44D7D1");
        Fill("M32 51 L60 29 77 29 84 36 81 40 87 43 84 47 85 54 68 60 57 68 36 66 Z", ink, ink);
        Fill("M59 42 L79 40 86 43 83 46 84 53 71 57 62 55 Z", pearl);
        Fill("M54 36 L70 37 81 39 77 45 60 48 Z", ink);
        Fill(small ? "M59 39 L79 37 75 43 70 44 Z" : "M62 39 L79 37 75 43 70 44 Z", amber);
        if (!small)
        {
            Fill("M68 40 L76 38 73 41 Z", "#FFFFBC");
            Fill("M77 49 L82 47.7 82 49 Z", garnet);
            Fill("M64 50 L73 55 83 53 71 57 63 55 Z", shadow);
        }
        Fill("M6 63 Q16 47 37 37 L19 39 Q42 20 66 22 Q79 23 84 34 L80 38 Q68 32 50 46 L42 54 Q26 54 6 63 Z", red, ink);
        Fill("M3 53 L24 37 46 33 27 44 Z", pearl, ink, edge * .84);
        if (!small)
        {
            Fill("M33 33 L54 24 65 24 48 29 Z", "#FF8886");
            Fill("M16 57 L33 49 48 46 41 53 26 54 Z", garnet);
            Fill("M76 27 L80 36 82 34 Z", pearl);
        }
        Fill("M47 35 L65 24 90 10 70 35 55 41 60 33 Z", amber, ink, edge * .87);
        if (!small)
        {
            Fill("M58 31 L87 12 69 29 65 28 Z", "#FFED7D");
            Fill("M71 21 L89 10 74 24 Z", pearl, ink, 1.2);
        }
        Fill("M90 1 L92 8 99 10 92 12 90 19 88 12 81 10 88 8 Z", "#FFC32E", "#BD550C", small ? 1.9 : 1.1);
        Fill("M47 46 L56 40 61 40 70 59 61 66 57 55 Z", pearl, ink, edge * .8);
        if (!small)
        {
            Fill("M57 47 L63 50 68 59 62 64 Z", shadow);
            Fill("M53 44 L61 45 64 50 Z", red);
        }
        Fill("M4 93 L17 75 4 78 Q24 56 51 51 Q60 53 63 65 Q53 78 33 94 L39 78 Z", pearl, ink);
        Fill("M8 75 Q21 63 44 57 L26 71 Z", red);
        Fill("M8 89 L35 64 52 58 56 66 47 65 39 76 Z", red);
        if (!small)
        {
            Fill("M35 90 L49 70 59 62 61 65 Z", shadow);
            Fill("M15 85 L35 64 48 60 33 70 Z", "#FF7377");
            Fill("M5 96 L32 84 26 90 Z", "#1EBEC4");
        }
    });

    private static FrameworkElement Wings(bool compact, bool large = false) =>
        Vector(large ? compact ? 110 : 164 : compact ? 34 : 47, large ? compact ? 74 : 112 : compact ? 31 : 43,
            148, 100, g =>
            {
                var shadow = Ui.Tone("#871D34", "#E0546E");
                var alloy = Ui.Tone("#FFFBF6", "#C7C7C7");
                void Fill(string path, Brush color) => g.DrawGeometry(color, null, Geometry.Parse(path));
                g.PushTransform(new TranslateTransform(74, 50));
                if (large)
                {
                    var ring = new Pen(Ui.Tone("#3AC63349", "#3AFF7A8A"), 1) { DashStyle = new DashStyle([8, 4, 2, 4], 0) };
                    g.DrawEllipse(Ui.Tone("#0EC63349", "#0EFF7A8A"), ring, new Point(), 43, 43);
                    g.DrawEllipse(null, new Pen(Ui.Tone("#33C63349", "#33FF7A8A"), .7), new Point(), 36, 36);
                }
                foreach (var side in new[] { -1, 1 })
                {
                    g.PushTransform(new ScaleTransform(side, 1));
                    Fill("M4 -3 L24 -13 72 -30 58 -9 20 2 43 -1 31 10 14 13 Z", shadow);
                    Fill("M7 -4 L27 -15 72 -30 48 -16 16 -4 Z", Rose);
                    Fill("M12 -1 L33 -10 64 -24 56 -14 24 -2 Z", alloy);
                    Fill("M12 5 L39 0 27 6 17 8 Z", alloy);
                    Fill("M6 8 L29 13 9 18 Z", Rose);
                    if (large)
                    {
                        Fill("M48 20 L50 25 55 27 50 29 48 34 46 29 41 27 46 25 Z", Ui.Tone("#8FC63349", "#8FFF7A8A"));
                        g.DrawEllipse(Ui.Tone("#80C63349", "#80FF7A8A"), null, new Point(59.5, 17.5), 1.5, 1.5);
                    }
                    g.Pop();
                }
                Fill("M0 -25 L18 -4 15 14 0 33 -15 14 -18 -4 Z", shadow);
                Fill("M0 -20 L15 -3 11 12 0 27 -11 12 -15 -3 Z", alloy);
                Fill("M0 -15 L11 -2 0 19 -11 -2 Z", Rose);
                Fill("M0 -8 L5 -1 0 6 -5 -1 Z", Brushes.White);
                g.Pop();
            });

    private static Grid Hatch(bool compact)
    {
        var span = compact ? 82 : 160;
        var grid = new Grid
        {
            Width = span,
            Height = span * .82,
            HorizontalAlignment = HorizontalAlignment.Right,
            VerticalAlignment = VerticalAlignment.Bottom,
            IsHitTestVisible = false,
            Margin = new Thickness(compact ? 8 : 13)
        };
        var mark = Mark(span * .77);
        mark.Opacity = compact ? .070 : .085;
        mark.HorizontalAlignment = HorizontalAlignment.Right;
        mark.VerticalAlignment = VerticalAlignment.Bottom;
        mark.RenderTransform = new TranslateTransform(-span * .09, -span * .018);
        grid.Children.Add(mark);
        grid.Children.Add(Vector(span, span * .82, 160, 131, g =>
        {
            g.DrawGeometry(null, RoundPen(Ui.Tone("#2EC63349", "#2EFF7A8A"), 1.25),
                Geometry.Parse("M0 127 L54 127 62 119 123 119 153 89 153 40 159 34 159 0"));
            for (int i = 0; i < 3; i++)
            {
                g.PushTransform(new TranslateTransform(117 - i * 9, 0));
                g.DrawGeometry(Ui.Tone("#38C63349", "#38FF7A8A"), null, Geometry.Parse("M0 124 L7 124 2 129 -5 129 Z"));
                g.Pop();
            }
        }));
        return grid;
    }

    private static FrameworkElement Glyph(string key, double size, Brush color)
    {
        string? path = key switch
        {
            "pin" => "M5 1 H15 Q17 1 15 3 L12 5 V9 Q16 10 16 14 H4 Q4 10 8 9 V5 L5 3 Q3 1 5 1 Z M10 14 V19",
            "expand" => "M3 9 V3 H9 M3 3 L8.5 8.5 M17 11 V17 H11 M17 17 L11.5 11.5",
            "stack" => "M3 8 Q3 6 5 6 H15 Q17 6 17 8 V16 Q17 18 15 18 H5 Q3 18 3 16 Z M5 3.5 H15 M7 1 H13",
            "window" => "M10 16 H4 Q2 16 2 14 V5 Q2 3 4 3 H16 Q18 3 18 5 V10 M2 7 H18 M11 14.5 H19 M15 10.5 V18.5",
            "clipboard" => "M4 11 V5 Q4 3 6 3 H7 M13 3 H15 Q17 3 17 5 V15 Q17 17 15 17 H13 M7 2 H13 V5 H7 Z M1 8 H7 L11 12 V19 H1 Z M7 8 V12 H11",
            "checklist" => "M7 5 A3 3 0 1 0 1 5 A3 3 0 1 0 7 5 Z M3 5 L4 6 6 3.5 M10 5 H19 M10 14.5 H19 M7 14.5 A3 3 0 1 0 1 14.5 A3 3 0 1 0 7 14.5 Z",
            "list" => "M7 4 H18 M7 10 H18 M7 16 H18 M2 4 H2.6 M2 10 H2.6 M2 16 H2.6",
            "grid" => "M2 2 H8 V8 H2 Z M12 2 H18 V8 H12 Z M2 12 H8 V18 H2 Z M12 12 H18 V18 H12 Z",
            "minus.circle" => "M18 10 A8 8 0 1 1 2 10 A8 8 0 1 1 18 10 M6 10 H14",
            "text" => "M2 4 H18 M2 8 H13 M2 12 H18 M2 16 H13",
            "photo" => "M2 3 H18 V17 H2 Z M2 14 L7 9 11 13 14 10 18 14 M14 7 A1.5 1.5 0 1 1 11 7 A1.5 1.5 0 1 1 14 7",
            _ => null
        };
        return path == null ? Ui.Icon(key, size, color) :
            Vector(size, size, 20, 20, g => g.DrawGeometry(null,
                RoundPen(color, key is "pin" or "checklist" or "stack" ? 1.65 : 1.9), Geometry.Parse(path)));
    }
}
