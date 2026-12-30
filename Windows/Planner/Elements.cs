using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Shapes;
using ShapePath = System.Windows.Shapes.Path;

namespace Darling;

internal static partial class Planner
{
    private static readonly SolidColorBrush Accent = Ui.Tone("#C83F50", "#FF8191"), AccentFill = Ui.Brush("#C83F50"),
        Secondary = Ui.Tone("#808080", "#B9B4BD"),
        Hairline = Ui.Tone("#E5E5E5", "#444047"), BodyInk = Ui.Tone("#262626", "#F6F3F5"), Soft = Ui.Tone("#F3F3F2", "#302E34"),
        Blue = Ui.Tone("#0879DD", "#58AEFF"), Rose = Ui.Tone("#FAEDEE", "#482930"), MidGrey = Ui.Tone("#ACACAC", "#918D96");
    private static T Space<T>(T item, double left = 0, double top = 0, double right = 0, double bottom = 0) where T : FrameworkElement
    {
        item.Margin = new Thickness(left, top, right, bottom);
        return item;
    }
    private static TextBlock Caption(string text, double size = 13, Brush? color = null, bool bold = false) => new()
    {
        Text = text,
        FontSize = size,
        FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal,
        Foreground = color ?? BodyInk,
        TextTrimming = TextTrimming.CharacterEllipsis,
        VerticalAlignment = VerticalAlignment.Center,
        TextWrapping = TextWrapping.NoWrap
    };
    private static Border Rule(double inset = 0) => new()
    {
        Height = 1,
        Background = Hairline,
        Margin = new Thickness(inset, 0, 0, 0),
        VerticalAlignment = VerticalAlignment.Center,
        IsHitTestVisible = false
    };
    private static Border Tile(UIElement content, Brush? fill = null, double radius = 8, Thickness? padding = null) => new()
    {
        Child = content,
        Background = fill ?? Brushes.Transparent,
        CornerRadius = new CornerRadius(radius),
        Padding = padding ?? new Thickness()
    };
    private static ControlTemplate? bareTemplate, fieldTemplate;
    private static ControlTemplate BareTemplate()
    {
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
        presenter.SetValue(ContentPresenter.HorizontalAlignmentProperty, new TemplateBindingExtension(Control.HorizontalContentAlignmentProperty));
        presenter.SetValue(ContentPresenter.VerticalAlignmentProperty, new TemplateBindingExtension(Control.VerticalContentAlignmentProperty));
        var frame = new FrameworkElementFactory(typeof(Border));
        frame.SetValue(Border.CornerRadiusProperty, new CornerRadius(6));
        frame.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BackgroundProperty));
        frame.SetValue(Border.PaddingProperty, new TemplateBindingExtension(Control.PaddingProperty));
        frame.AppendChild(presenter);
        return new ControlTemplate(typeof(Button)) { VisualTree = frame };
    }
    private static Button Plain(UIElement child, Action click, string tip, double horizontal = 0, double vertical = 0)
    {
        var button = new Button
        {
            Content = child,
            Style = null,
            Template = bareTemplate ??= BareTemplate(),
            Background = Brushes.Transparent,
            Padding = new Thickness(horizontal, vertical, horizontal, vertical),
            Cursor = Cursors.Hand,
            HorizontalContentAlignment = HorizontalAlignment.Center,
            VerticalContentAlignment = VerticalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
            ToolTip = tip,
            Tag = tip
        };
        AutomationProperties.SetName(button, tip);
        button.Click += (_, _) => click();
        button.IsEnabledChanged += (_, _) => button.Opacity = button.IsEnabled ? 1 : .44;
        button.MouseEnter += (_, _) => { if (button.IsEnabled) button.Opacity = .73; };
        button.MouseLeave += (_, _) => button.Opacity = button.IsEnabled ? 1 : .44;
        return button;
    }
    private static Button ActionText(string text, Action click, Brush? color = null, double size = 12) =>
        Plain(Caption(text, size, color ?? Blue), click, text, 3, 3);
    private static UIElement Field(TextBox input, string placeholder, double font = 13, Brush? placeholderColor = null)
    {
        if (fieldTemplate == null)
        {
            var scroll = new FrameworkElementFactory(typeof(ScrollViewer), "PART_ContentHost");
            fieldTemplate = new ControlTemplate(typeof(TextBox)) { VisualTree = scroll };
        }
        input.Style = null;
        input.Template = fieldTemplate;
        input.Background = Brushes.Transparent;
        input.BorderThickness = new Thickness(0);
        input.Margin = input.Padding = new Thickness(0);
        input.VerticalContentAlignment = VerticalAlignment.Center;
        input.FontSize = font;
        input.Foreground = BodyInk;
        input.SelectionBrush = Accent;
        input.CaretBrush = Accent;
        AutomationProperties.SetName(input, placeholder);
        var hint = Caption(placeholder, font, placeholderColor ?? Ui.Tone("#4A494B", "#BCBBC0"));
        hint.IsHitTestVisible = false;
        hint.Margin = new Thickness(2, 0, 0, 0);
        var container = new Grid { Background = Brushes.Transparent };
        container.Children.Add(input);
        container.Children.Add(hint);
        void Sync() => hint.Visibility = input.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        input.TextChanged += (_, _) => Sync();
        container.MouseLeftButtonDown += (_, _) => input.Focus();
        Sync();
        return container;
    }
    private static Border Search(TextBox input, string text, double width = 166)
    {
        var reset = Symbol("remove", input.Clear, "清空搜索", Secondary, 13);
        void Update() => reset.Visibility = input.Text.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        Update();
        input.TextChanged += (_, _) => Update();
        var box = Tile(Dock(Field(input, text), left: Space(Icon("search", 14), 0, 0, 6), right: reset),
            Soft, 8, new Thickness(10, 0, 7, 0));
        box.Height = 29;
        box.Width = width;
        return box;
    }
    private static ShapePath Art(string data, Brush? fill = null, Brush? stroke = null, double thickness = 1.6)
        => new()
        {
            Data = Geometry.Parse(data),
            Fill = fill,
            Stroke = stroke,
            StrokeThickness = thickness,
            StrokeLineJoin = PenLineJoin.Round,
            StrokeStartLineCap = PenLineCap.Round,
            StrokeEndLineCap = PenLineCap.Round
        };
    private static Viewbox VectorArt(Canvas surface, double width, double height) =>
        new() { Child = surface, Width = width, Height = height, VerticalAlignment = VerticalAlignment.Center };
    private static FrameworkElement Icon(string key, double size = 16, Brush? color = null)
    {
        var brush = color ?? Secondary;
        var surface = new Canvas { Width = 24, Height = 24 };
        void Stroke(string data, double width = 1.8) => surface.Children.Add(Art(data, null, brush, width));
        void Fill(string data) => surface.Children.Add(Art(data, brush));
        void Circle(double x, double y, double r, bool solid = false, double width = 1.8)
        {
            var dot = new Ellipse
            {
                Width = r * 2,
                Height = r * 2,
                Fill = solid ? brush : null,
                Stroke = solid ? null : brush,
                StrokeThickness = solid ? 0 : width
            };
            Canvas.SetLeft(dot, x - r);
            Canvas.SetTop(dot, y - r);
            surface.Children.Add(dot);
        }
        const string heart = "M12 21C5 16 1 12 1.5 7.4C2 1 9 1 12 6C15 1 22 1 22.5 7.4C23 12 19 16 12 21Z";
        const string star = "M12 1L15 8L23 9L17 14L19 22L12 18L5 22L7 14L1 9L9 8Z";
        const string bell = "M3 17Q6 14 6 9C6 5 8 4 10 4C10 1 14 1 14 4C17 5 18 7 18 9Q18 14 21 17Q22 19 19 19H5Q2 19 3 17Z";
        const string bookmark = "M6 3Q6 1 8 1H16Q18 1 18 3V22L12 17L6 22Z";
        switch (key)
        {
            case "grip": foreach (int x in new[] { 7, 15 }) foreach (int y in new[] { 4, 12, 20 }) Circle(x, y, 2.05, true); break;
            case "plus": Stroke("M12 3V21 M3 12H21", 2.2); break;
            case "search": Circle(10, 10, 9); Stroke("M16 16L22 22", 2.2); break;
            case "heart": Stroke(heart); break;
            case "heart.fill": Fill(heart); break;
            case "circle": Circle(12, 12, 11, false, 2.25); break;
            case "done": Circle(12, 12, 11, true); surface.Children.Add(Art("M6 12L10 16L18 8", null, Brushes.White, 2.6)); break;
            case "check": Stroke("M4 12L9 17L20 6", 2.3); break;
            case "info": Circle(12, 12, 11); Stroke("M10.5 10H12V17 M10 17H14"); Circle(12, 6.4, 1.3, true); break;
            case "more": Circle(4, 12, 1.9, true); Circle(12, 12, 1.9, true); Circle(20, 12, 1.9, true); break;
            case "star": Stroke(star); break;
            case "star.fill": Fill(star); break;
            case "calendar":
                Stroke("M4 3H20Q22 3 22 5V19Q22 21 20 21H4Q2 21 2 19V5Q2 3 4 3Z");
                Fill("M2 4H22V7H2Z");
                foreach (int y in new[] { 10, 14, 18 }) foreach (int x in new[] { 6, 10, 14, 18 })
                        if (!(x == 6 && y == 10 || x == 18 && y == 18)) Circle(x, y, .95, true);
                break;
            case "list":
                Circle(5, 6, 4.3, true); Circle(5, 18, 4.3);
                surface.Children.Add(Art("M3 6L4.5 7.5L7 4.5", null, Brushes.White, 1.2));
                Stroke("M12 6H22 M12 18H22"); break;
            case "left": Stroke("M16 3L7 12L16 21", 2.2); break;
            case "right": Stroke("M8 3L17 12L8 21", 2.2); break;
            case "down": Stroke("M4 8L12 16L20 8", 2.6); break;
            case "up": Stroke("M4 16L12 8L20 16", 2.6); break;
            case "return": Stroke("M14 3H20Q22 3 22 5V12Q22 14 20 14H3 M8 8L2 14L8 20"); break;
            case "paperclip": Stroke("M20 10L9.7 20.3C4 26 -2 18 3 13L13 3C17 -1 22 4 18 8L8 18C5.8 20.2 4 17.1 5.8 15.3L14 7"); break;
            case "note": Stroke("M4 2H20Q23 2 23 5V19Q23 22 20 22H4Q1 22 1 19V5Q1 2 4 2Z M5 10H19 M5 14H19 M5 18H15"); Fill("M1 3H23V7H1Z"); break;
            case "text": Stroke("M2 4H19 M2 9H22 M2 14H17 M2 19H12"); break;
            case "pulse": Stroke("M1 13H6L9 2L13 22L16 8L18 13H23"); break;
            case "pin": Stroke("M5 2H20L17 6V11L21 15H3L7 11V6Z M12 15V23"); break;
            case "unpin": Stroke("M8 2H20L17 6V11L21 15 M13 15H3L7 11V9 M12 16V23 M2 2L22 22"); break;
            case "bookmark": Stroke(bookmark); break;
            case "bookmark.fill": Fill(bookmark); break;
            case "bell": Stroke(bell); Stroke("M10 21Q12 24 14 21"); break;
            case "bell.fill": Fill(bell); Stroke("M10 21Q12 24 14 21", 2.4); break;
            case "trash": Stroke("M3 5H21 M8 5L9 2H15L16 5 M6 5L7 22H17L18 5 M10 9V18 M14 9V18"); break;
            case "edit": Stroke("M12 5H4Q2 5 2 7V20Q2 22 4 22H17Q19 22 19 20V12 M8 16L9 12L20 1L23 4L12 15Z"); break;
            case "redo": Stroke("M8 3L2 9L8 15 M2 9H14C23 9 23 20 15 20"); break;
            case "repeat": Stroke("M2 10Q2 5 7 5H21L17 1 M22 14Q22 19 17 19H3L7 23"); break;
            case "remove": Circle(12, 12, 11, true); surface.Children.Add(Art("M8 8L16 16 M16 8L8 16", null, Brushes.White, 2.1)); break;
            case "expand": Stroke("M2 3H22V21H2Z M2 9H22 M2 15H22"); break;
            case "link": Stroke("M5 19L20 4 M8 4H20V16"); break;
            default: Stroke("M5 5L19 19 M19 5L5 19", 2.2); break;
        }
        return VectorArt(surface, size, size);
    }
    private static Button Symbol(string key, Action action, string tip, Brush? color = null, double size = 16, double extent = 28)
    {
        var button = Plain(Icon(key, size, color), action, tip);
        button.Width = button.Height = extent;
        return button;
    }
    private static FrameworkElement Wings(double width = 29)
    {
        // Same 74 x 36 landmarks as TodoWings in the Swift board.
        var c = new Canvas { Width = 74, Height = 36 };
        c.Children.Add(Art("M40 14L72 3Q68 16 49 21Z M34 14L2 3Q6 16 25 21Z", Accent));
        c.Children.Add(Art("M42 21L60 19Q56 26 49 28Z M32 21L14 19Q18 26 25 28Z", Ui.Brush("#99C83F50")));
        c.Children.Add(Art("M32 20L37 26L43 11", null, Accent, 4));
        return VectorArt(c, width, width * .5);
    }
    private static FrameworkElement Handle(string format, Guid id)
    {
        var handle = Tile(Icon("grip", 15, Ui.Tone("#BABABA", "#78787E")));
        handle.Height = 31;
        handle.Width = 19;
        handle.Cursor = Cursors.SizeNS;
        handle.ToolTip = "拖动排序";
        Drag(handle, format, id);
        return handle;
    }
    private static FrameworkElement Empty(FrameworkElement symbol, string main, string detail, int height = 210)
    {
        var body = Ui.Col(symbol, Space(Caption(main, 14, BodyInk, true), 0, 9), Space(Caption(detail, 12, Secondary), 0, 7));
        foreach (FrameworkElement row in body.Children) row.HorizontalAlignment = HorizontalAlignment.Center;
        body.VerticalAlignment = VerticalAlignment.Center;
        return new Border { Height = height, Child = body };
    }
    private static void ShowMenu(FrameworkElement source, params MenuItem[] items)
    {
        var menu = new ContextMenu { PlacementTarget = source, Placement = PlacementMode.Bottom };
        foreach (var item in items) menu.Items.Add(item);
        menu.IsOpen = true;
    }
    private static void Popover(FrameworkElement anchor, Func<Action, UIElement> build)
    {
        var box = new Popup
        {
            PlacementTarget = anchor,
            Placement = PlacementMode.Bottom,
            StaysOpen = false,
            AllowsTransparency = true,
            PopupAnimation = PopupAnimation.Fade
        };
        var content = build(() => box.IsOpen = false);
        var layer = Tile(content, Ui.Surface, 13, new Thickness(12));
        layer.Effect = new System.Windows.Media.Effects.DropShadowEffect { Opacity = .19, BlurRadius = 15, ShadowDepth = 3 };
        layer.Margin = new Thickness(12);
        box.Child = layer;
        box.IsOpen = true;
    }
}
