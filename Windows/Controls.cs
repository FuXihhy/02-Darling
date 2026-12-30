using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media.Effects;
using System.Windows.Shapes;

namespace Darling;

internal static partial class Ui
{
    public static DropShadowEffect Shadow(double blur = 3, double depth = 1, double opacity = .15) =>
        new() { Color = Colors.Black, BlurRadius = blur, ShadowDepth = depth, Direction = 270, Opacity = opacity };
    public static Button Link(string title, Action click)
    {
        var b = Btn(title, click);
        b.Style = (Style)Application.Current.FindResource("Plain");
        b.Margin = new Thickness(0); b.Padding = new Thickness(0);
        b.Foreground = Red;
        return b;
    }
    public static Button Symbol(string key, string name, Action click, double size = 15, Brush? brush = null)
    {
        var b = Link("", click);
        b.Content = Icon(key, size, brush);
        AutomationProperties.SetName(b, name);
        b.ToolTip = name;
        return b;
    }
    public static StackPanel Caption(string key, string label, double size = 14, Brush? color = null, double font = 13)
    {
        var icon = Icon(key, size, color);
        icon.Margin = new Thickness(0, 0, 7, 0);
        return Row(icon, Text(label, font, color));
    }
    public static CheckBox Switch(string label, bool on, Action<bool> change)
    {
        var item = Check(label, on, change);
        item.Style = (Style)Application.Current.FindResource("Switch");
        item.Margin = new Thickness(0);
        return item;
    }
    public static FrameworkElement Segments(string[] titles, int selected, Action<int> change)
    {
        var pane = new UniformGrid { Rows = 1 };
        var all = new List<Button>();
        void Select(int index)
        {
            selected = index;
            for (int j = 0; j < all.Count; j++)
            {
                var button = all[j];
                bool active = index == j;
                button.Background = active ? Tone("#FFFFFF", "#66616B") : Brushes.Transparent;
                button.Effect = active ? Shadow(2.5, .7, .18) : null;
                button.FontWeight = active ? FontWeights.SemiBold : FontWeights.Normal;
                AutomationProperties.SetItemStatus(button, active ? "已选择" : "");
            }
        }
        foreach (var title in titles)
        {
            int i = all.Count;
            var button = Link(title, () => { if (selected != i) { Select(i); change(i); } });
            button.Padding = new Thickness(10, 1, 10, 2);
            button.Foreground = Ink;
            button.MinHeight = 20;
            button.Tag = i;
            all.Add(button); pane.Children.Add(button);
        }
        Select(selected);
        return new Border { Background = Tone("#EAE9E8", "#39373D"), CornerRadius = new CornerRadius(6), Padding = new Thickness(2), Child = pane, VerticalAlignment = VerticalAlignment.Center };
    }
    public static void RegisterChrome()
    {
        void Register(RoutedCommand command, Action<Window> run) =>
            CommandManager.RegisterClassCommandBinding(typeof(Window), new CommandBinding(command, (s, e) => { run((Window)s); e.Handled = true; }));
        Register(SystemCommands.CloseWindowCommand, w => w.Close());
        Register(SystemCommands.MinimizeWindowCommand, w => w.WindowState = WindowState.Minimized);
        Register(SystemCommands.MaximizeWindowCommand, w => w.WindowState = w.WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized);
    }
    // Normalized 24-point vector paths. Icons keep the same stroke at any screen scale.
    public static FrameworkElement Icon(string key, double size = 16, Brush? color = null)
    {
        color ??= Ink;
        string data = key switch
        {
            "bubble" => "M13 15H9L5 18V15H4Q2 15 2 13V5Q2 3 4 3H15Q17 3 17 5V7M11 9H20Q22 9 22 11V18H19V21L15 18H11Q9 18 9 16V11Q9 9 11 9Z",
            "circle" => "M12 2A10 10 0 1 0 12.01 2",
            "speaker" => "M2 9H6L12 4V20L6 15H2Z M16 9Q19 12 16 15M19 6Q24 12 19 18",
            "dashboard" => "M5 3H19Q22 3 22 6V18Q22 21 19 21H5Q2 21 2 18V6Q2 3 5 3Z M2 9H22M9 9V21M5 6H5.1M8 6H8.1",
            "horn.fill" => "M12 9C5 1 -5 11 12 21C29 11 19 1 12 9Z M1 1Q3 7 7 5Q4 2 1 1M23 1Q21 7 17 5Q20 2 23 1",
            "heart" or "heart.fill" => "M12 21 C10 19 2 14 2 8 C2 2 9 1 12 6 C15 1 22 2 22 8 C22 14 14 19 12 21Z",
            "plus" => "M4 12H20 M12 4V20",
            "minus" => "M4 12H20",
            "xmark" => "M5 5L19 19M19 5L5 19",
            "checkmark" => "M3 13L9 19L21 5",
            "plus.circle" => "M12 2 A10 10 0 1 0 12.01 2 M7 12H17 M12 7V17",
            "checkmark.circle" => "M12 2 A10 10 0 1 0 12.01 2 M7 12L11 16L17 8",
            "pause.circle" => "M12 2 A10 10 0 1 0 12.01 2 M9 8V16M15 8V16",
            "trash" => "M3 5H21M6 5L7 21H17L18 5M9 5V2H15V5M10 9V17M14 9V17",
            "magnifyingglass" => "M10 2A8 8 0 1 0 10.01 2M16 16L22 22",
            "chevron.down" => "M4 8L12 16L20 8",
            "chevron.up" => "M4 16L12 8L20 16",
            "chevron.right" => "M8 4L16 12L8 20",
            "chevron.left" => "M16 4L8 12L16 20",
            "pencil" => "M4 16L18 2L22 6L8 20L2 22Z M15 5L19 9",
            "folder" => "M2 6Q2 4 4 4H9L12 7H20Q22 7 22 9V18Q22 20 20 20H4Q2 20 2 18Z M2 10H22",
            "paperclip" => "M19 11L10 20C4 26 -2 18 3 13L13 3C18 -2 24 4 20 8L10 18C7 21 5 18 7 16L16 7",
            "paperplane" => "M2 10L22 2L14 22L10 14Z M10 14L22 2",
            "ellipsis" => "M4 12h.1M12 12h.1M20 12h.1",
            "arrow.up.right" => "M4 20L20 4H6M20 4V18",
            "arrow.up" => "M12 22V2L5 9M12 2L19 9",
            "arrow.down" => "M12 2V22L5 15M12 22L19 15",
            "arrow.clockwise" or "arrow.counterclockwise" => "M12 2L8 6L12 10M8 6H14A8 8 0 1 1 4 13",
            "arrow.up.circle.fill" => "M12 2 A10 10 0 1 0 12.01 2Z M11 18V10L8 13L6.5 11.5L12 6L17.5 11.5L16 13L13 10V18Z",
            "pin.fill" => "M14 1L23 10L19 11L15 15L14 20L9 16L2 22L8 15L4 10L9 9L13 5Z",
            "bell.fill" => "M12 1Q14 1 14 3C21 5 17 13 22 16V18H2V16C7 13 3 5 10 3Q10 1 12 1Z M9 20H15Q12 25 9 20Z",
            "slider.horizontal.3" => "M2 5H6M10 5H22M2 12H14M18 12H22M2 19H9M13 19H22 M8 3A2 2 0 1 1 7.99 3M16 10A2 2 0 1 1 15.99 10M11 17A2 2 0 1 1 10.99 17",
            "square.and.pencil" => "M12 4H4Q2 4 2 6V20Q2 22 4 22H18Q20 22 20 20V12 M8 16L9 12L19 2L22 5L12 15Z",
            "scope" => "M12 3A9 9 0 1 0 12.01 3M12 1V6M12 18V23M1 12H6M18 12H23M12 12h.1",
            "waveform.path.ecg" => "M1 13H6L9 2L13 22L16 8L18 13H23",
            "waveform" => "M2 10V14M7 4V20M12 1V23M17 5V19M22 10V14",
            "calendar" => "M5 3H19Q22 3 22 6V19Q22 21 19 21H5Q2 21 2 19V6Q2 3 5 3Z M2 8H22M7 11H7.2M12 11H12.2M17 11H17.2M7 15H7.2M12 15H12.2M17 15H17.2M7 18H7.2M12 18H12.2",
            "calendar.badge.plus" => "M21 10V4H3V20H11M3 8H21M18 13V23M13 18H23",
            "book.closed" => "M5 20V5Q5 2 8 2H19V18H8Q3 20 8 22H20M9 2V18",
            "checklist" => "M2 5L4 7L8 2M2 13L4 15L8 10M11 5H22M11 13H22M11 20H22M5 18A2 2 0 1 0 5.01 18",
            "shippingbox" => "M2 7L12 2L22 7V18L12 23L2 18Z M2 7L12 12L22 7M12 12V23M7 4.5L17 9.5V14",
            "gearshape" => "M10 2H14L15 5L17 6L20 5L22 9L20 11V13L22 15L20 19L17 18L15 19L14 22H10L9 19L7 18L4 19L2 15L4 13V11L2 9L4 5L7 6L9 5Z M12 8A4 4 0 1 0 12.01 8",
            "headphones" => "M3 16V12A9 9 0 0 1 21 12V16M3 13H6Q8 13 8 15V20Q8 22 5 21Q3 20 3 16ZM21 13H18Q16 13 16 15V20Q16 22 19 21Q21 20 21 16Z",
            "timer" => "M12 3A9 9 0 1 1 5 6M12 1V5M12 13L8 9M19 6L21 4",
            "square.grid.2x2" => "M2 2H10V10H2Z M14 2H22V10H14Z M2 14H10V22H2Z M14 14H22V22H14Z",
            "play.fill" => "M5 2Q4 2 4 3V21Q4 23 6 22L21 13Q23 12 21 11Z",
            "stop.fill" => "M4 4H20V20H4Z",
            "sparkle" => "M12 1C13 10 14 11 23 12C14 13 13 14 12 23C11 14 10 13 1 12C10 11 11 10 12 1Z",
            "sparkles" => "M14 5Q14 13 22 14Q14 14 14 23Q13 14 6 14Q13 13 14 5Z M5 2V10M1 6H9M20 1V6M18 3H22",
            "eye" => "M1 12Q12 -3 23 12Q12 27 1 12Z M12 8A4 4 0 1 0 12.01 8 M12 11V13",
            "ear" => "M5 11C4 -2 22 0 19 10C18 14 12 15 12 19C11 23 5 24 5 18V11M9 10C10 4 17 7 14 11L10 14L10 17",
            "cloud" => "M6 19C0 19 0 12 4 11C5 3 15 2 17 10C24 9 25 19 19 19Z",
            "moon.zzz" => "M10 7C8 15 12 19 19 18A9 9 0 1 1 10 7Z M13 8H16L13 12H16M18 2H22L18 6H22",
            "figure.run" or "figure.run.left" => "M15 2A2 2 0 1 0 15.01 2 M4 11L8 7L14 8L17 12L21 11M14 8L10 14L15 17L18 22M10 14L7 19H2",
            "hand.raised" => "M5 13V6Q6 4 8 6V12V3Q10 1 11 3V11V2Q13 0 14 2V11V4Q16 2 17 4V14L20 10Q23 9 21 13L17 20C14 24 6 23 5 17Z",
            "party.popper" => "M2 22L7 8Q15 8 16 17Z M6 12L12 18M4 17L7 20M11 5Q15 4 13 1M16 9Q16 4 21 5M18 13L22 12M9 3h.1M21 8h.1",
            "circle.hexagongrid" => "M12 1A2.5 2.5 0 1 1 11.99 1M5 5A2.5 2.5 0 1 1 4.99 5M19 5A2.5 2.5 0 1 1 18.99 5M12 9.5A2.5 2.5 0 1 1 11.99 9.5M5 14A2.5 2.5 0 1 1 4.99 14M19 14A2.5 2.5 0 1 1 18.99 14M12 18A2.5 2.5 0 1 1 11.99 18",
            "mouth" => "M2 12Q10 5 12 8Q14 5 22 12Q12 24 2 12ZM2 12Q12 14 22 12",
            "binoculars" => "M6 13A4 4 0 1 0 6.01 13M18 13A4 4 0 1 0 18.01 13M2 17L6 4H10V17M22 17L18 4H14V17M10 12H14",
            "wind" => "M2 8H13C18 8 17 1 12 4M5 12H19C23 12 23 7 20 7M2 16H14C20 16 18 23 14 21",
            "butterfly" => "M12 13C14 8 21 1 22 5Q23 14 18 14C25 19 15 25 12 14Q10 24 4 19Q2 16 6 14Q0 13 2 5C3 1 10 8 12 13Q11 7 9 5M12 13Q13 7 15 5",
            _ => "M12 2A10 10 0 1 0 12.01 2M12 7V13M12 17h.1"
        };
        bool fill = key.EndsWith(".fill") || key == "sparkle";
        var path = new System.Windows.Shapes.Path
        {
            StrokeLineJoin = PenLineJoin.Round,
            StrokeStartLineCap = PenLineCap.Round,
            StrokeEndLineCap = PenLineCap.Round,
            Data = Geometry.Parse(data),
            Fill = fill ? color : null,
            Stroke = fill ? null : color,
            StrokeThickness = key == "ellipsis" ? 4 : key == "circle.hexagongrid" ? 1.45 : 1.85,
            Width = 24,
            Height = 24,
            RenderTransformOrigin = new Point(.5, .5)
        };
        if (key is "figure.run.left" or "arrow.clockwise") path.RenderTransform = new ScaleTransform(-1, 1);
        return new Viewbox { Width = size, Height = size, Child = path, VerticalAlignment = VerticalAlignment.Center };
    }
}
