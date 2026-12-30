using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using static Darling.Ui;

namespace Darling;

internal static partial class Connect
{
    // Swift's darkAqua job counters and the rose accent of ChatView.
    static readonly SolidColorBrush teal = Tone("#0A706B", "#4DD1C2"), amber = Tone("#AD5908", "#FFBA4D"),
        rose = Tone("#C82F4D", "#FF99A8"), secondary = Tone("#7F7F82", "#B0ADB2"),
        charcoal = Tone("#28282A", "#F1EFF1"), placeholder = Tone("#99999E", "#A19EA4");
    static readonly ControlTemplate bare = (ControlTemplate)XamlReader.Parse("""
        <ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="{x:Type Button}">
          <Border x:Name="chrome" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}" CornerRadius="6">
            <ContentPresenter RecognizesAccessKey="False" HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="chrome" Property="Opacity" Value=".8"/></Trigger>
            <Trigger Property="IsPressed" Value="True"><Setter TargetName="chrome" Property="Opacity" Value=".55"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="chrome" Property="Opacity" Value=".4"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
        """);
    static Button Plain(UIElement content, string name, Action? click = null)
    {
        var button = new Button
        {
            Content = content,
            Template = bare,
            Cursor = Cursors.Hand,
            Padding = new(0),
            Margin = new(0),
            MinWidth = 0,
            MinHeight = 0,
            Height = double.NaN,
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            Background = Brushes.Transparent,
            BorderThickness = new(0),
            Foreground = charcoal
        };
        if (name.Length > 0) { AutomationProperties.SetName(button, name); button.ToolTip = name; }
        if (click != null) button.Click += (_, _) => click();
        return button;
    }
    static Button GlyphButton(string icon, string name, Action? click = null, double size = 15, Brush? color = null)
    {
        var button = Plain(Icon(icon, size, color ?? secondary), name, click);
        button.Width = Math.Max(25, size + 6);
        button.Height = Math.Max(25, size + 6);
        button.HorizontalContentAlignment = HorizontalAlignment.Center;
        button.VerticalAlignment = VerticalAlignment.Center;
        return button;
    }
    static FrameworkElement Gap(double width = 0, double height = 0) => new Border { Width = width, Height = height };
    static TextBlock Label(string title, double font = 13, Brush? ink = null, bool bold = false)
    {
        var t = Text(title, font, ink ?? charcoal, bold);
        t.TextWrapping = TextWrapping.NoWrap;
        t.TextTrimming = TextTrimming.CharacterEllipsis;
        if (bold) t.FontWeight = FontWeights.Bold;
        return t;
    }
    static Brush Tint(SolidColorBrush color, double alpha)
    {
        var brush = color.Clone();
        brush.Opacity = alpha;
        brush.Freeze();
        return brush;
    }
    static Border Round(UIElement child, Brush fill, double radius = 8, double x = 0, double y = 0)
        => new() { Child = child, Background = fill, CornerRadius = new(radius), Padding = new(x, y, x, y), VerticalAlignment = VerticalAlignment.Center };
    static Border Rule() => new() { Height = 1, Background = Tone("#1C000000", "#23FFFFFF") };
    static DropShadowEffect Shade(double opacity = .16, double radius = 4, double offset = 1)
        => new() { BlurRadius = radius, Opacity = opacity, Direction = 270, ShadowDepth = offset, Color = Color.FromRgb(39, 13, 32) };
    static DockPanel Edge(UIElement body, UIElement side, Dock placement = Dock.Right)
    {
        var panel = new DockPanel();
        DockPanel.SetDock(side, placement);
        panel.Children.Add(side);
        panel.Children.Add(body);
        return panel;
    }
    static TextBlock Hint(string text)
    {
        var label = Text(text, 11.5, secondary);
        label.Margin = new(0, 3, 0, 3);
        return label;
    }
    static Button Small(string text, Action action)
    {
        var button = Btn(text, action);
        button.FontSize = 12;
        button.Padding = new(9, 3, 9, 3);
        return button;
    }

    // The face occupies this square in the same source plate as the pet.
    static readonly Lazy<BitmapSource> face = new(() =>
    {
        var original = new BitmapImage(new Uri("pack://application:,,,/Portrait.png"));
        var crop = new CroppedBitmap(original, new Int32Rect(173, 0, 683, 683));
        crop.Freeze();
        return crop;
    });
    static FrameworkElement Avatar(double size = 33, bool ring = false)
    {
        var picture = new System.Windows.Shapes.Ellipse { Fill = new ImageBrush(face.Value) };
        RenderOptions.SetBitmapScalingMode(picture, BitmapScalingMode.HighQuality);
        return new Border
        {
            Width = size,
            Height = size,
            CornerRadius = new(size / 2),
            Background = ring ? Brush("#FFD7CC") : Tone("#FDE5EC", "#432232"),
            BorderThickness = new(ring ? 1.25 : 0),
            BorderBrush = Brush("#FFEADB"),
            Child = picture,
            VerticalAlignment = VerticalAlignment.Center
        };
    }

    // Local vector glyphs for signals specific to the work overlay.
    static FrameworkElement Mark(string key, double size, Brush color)
    {
        var view = new Canvas { Width = 24, Height = 24 };
        void Path(string curve, bool fill = false, double weight = 1.85)
        {
            view.Children.Add(new System.Windows.Shapes.Path
            {
                Data = Geometry.Parse(curve),
                Stroke = fill ? null : color,
                Fill = fill ? color : null,
                StrokeThickness = weight,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round,
                StrokeLineJoin = PenLineJoin.Round
            });
        }
        void Dot(double x, double y, double radius, bool solid = true)
        {
            var shape = new System.Windows.Shapes.Ellipse
            {
                Width = 2 * radius,
                Height = 2 * radius,
                Fill = solid ? color : null,
                Stroke = solid ? null : color,
                StrokeThickness = 1.8
            };
            Canvas.SetLeft(shape, x - radius);
            Canvas.SetTop(shape, y - radius);
            view.Children.Add(shape);
        }
        switch (key)
        {
            case "chat":
                Path("M8 13H6L2 16V12Q1 11 1 9V5Q1 2 4 2H13Q16 2 16 5V6M13 8H20Q23 8 23 11V16Q23 19 20 19V22L16 19H13Q10 19 10 16V11Q10 8 13 8Z");
                break;
            case "network":
                Path("M10.3 8 L7.3 13.2 M13.7 8 L16.7 13.2 M9.1 16.8 L14.9 16.8", weight: 1.55);
                Dot(12, 5.1, 3.55, false); Dot(5.55, 16.8, 3.55, false); Dot(18.45, 16.8, 3.55, false);
                break;
            case "tray":
                Path("M2 13L6 5H18L22 13V19Q22 20 21 20H3Q2 20 2 19Z M2 13H8Q9 17 12 17T16 13H22");
                break;
            case "pulse":
                Path("M1 13H6.5L9.2 2L13.6 22L16.7 7L18.4 13H23", weight: 2.1);
                break;
            case "spark":
                Path("M12 0C13.3 9.9 14.1 10.7 24 12C14.1 13.3 13.3 14.1 12 24C10.7 14.1 9.9 13.3 0 12C9.9 10.7 10.7 9.9 12 0Z", true);
                break;
            case "sparkles":
                Path("M14.5 5C15.4 12.5 16.4 13.5 24 14.5C16.4 15.5 15.4 16.5 14.5 24C13.5 16.5 12.5 15.5 5 14.5C12.5 13.5 13.5 12.5 14.5 5Z M5 2C5.6 6 6 6.4 10 7C6 7.6 5.6 8 5 12C4.4 8 4 7.6 0 7C4 6.4 4.4 6 5 2Z M10 0Q10 2.5 13 3Q10 3.5 10 6Q10 3.5 7 3Q10 2.5 10 0", true);
                break;
            case "pin":
                Path("M6 1H18Q21 1 20 4L16 6V12L20 15Q21 17 19 17H13L12 24L11 17H5Q3 17 4 15L8 12V6L4 4Q3 1 6 1Z", true);
                break;
            case "alert":
            case "help":
                Dot(12, 12, 10.7, false);
                Path(key == "alert" ? "M12 6V13" : "M8.6 8.3C8.6 4.1 16 4 16 8Q16 10 14 11Q12 12 12 13.5", weight: 2.3);
                Dot(12, 17.7, 1.35);
                break;
            case "check":
                Path("M4 12.6L10 18.5L20.5 5.6", weight: 3.3);
                break;
            case "arrow":
                Path("M4 20L20 4M7 4H20V17", weight: 3.5);
                break;
            case "hand":
                Path("M6 12V5C6 2 9 2 9 5V10V3C9 0.5 12 0.5 12 3V10V4C12 1 15 1 15 4V10V6C15 3 18 3 18 6V14L20 11C21.5 9 24 11 22 13.5L18 20C16 23.5 9 24 6 20L2 13C1 11 3 9 5 12L6 13Z", weight: 1.55);
                break;
            case "checklist":
                Path("M2 5H14M2 10H10M2 15H7M2 20H7M18.5 17.5L23 22");
                Dot(15.2, 14, 4.7, false);
                break;
            case "pause": Dot(12, 12, 10.5, false); Path("M9 8V16M15 8V16", weight: 2.8); break;
            case "flag":
                Path("M4 22V4Q8 1 12 4Q16 7 20 4V14Q16 17 12 14Q8 11 4 14", weight: 1.9);
                break;
            case "dots":
                Dot(5, 12, 2.3); Dot(12, 12, 2.3); Dot(19, 12, 2.3); break;
            case "fold": Path("M3 16.5L12 7.5L21 16.5", weight: 3.75); break;
            default: return Icon(key, size, color);
        }
        return new Viewbox { Width = size, Height = size, Child = view, VerticalAlignment = VerticalAlignment.Center };
    }

    static ContextMenu Menu() => new()
    {
        BorderThickness = new(0),
        Background = Tone("#FFFAFAFA", "#333135"),
        BorderBrush = Tone("#25000000", "#36FFFFFF"),
        Foreground = charcoal,
        Template = menuStyle.Value
    };
    static readonly Lazy<ControlTemplate> menuStyle = new(() => (ControlTemplate)XamlReader.Parse("""
            <ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="ContextMenu">
              <Border Margin="6" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" Padding="5" CornerRadius="10">
                <Border.Effect><DropShadowEffect Color="Black" Opacity=".2" BlurRadius="8" ShadowDepth="1"/></Border.Effect>
                <ItemsPresenter/>
              </Border>
            </ControlTemplate>
            """));
    static readonly Lazy<ControlTemplate> menuItemStyle = new(() => (ControlTemplate)XamlReader.Parse("""
        <ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="MenuItem">
          <Border Name="fill" CornerRadius="5" Background="Transparent" Padding="10,4,18,4"><ContentPresenter Name="caption" TextElement.Foreground="{TemplateBinding Foreground}" ContentSource="Header" RecognizesAccessKey="False"/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="fill" Property="Background" Value="#C82F4D"/><Setter TargetName="caption" Property="TextElement.Foreground" Value="White"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="fill" Property="Opacity" Value=".45"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
        """));
    static void Option(ContextMenu menu, string label, Action action)
    {
        var option = new MenuItem { Header = label, Template = menuItemStyle.Value, FontSize = 13, Foreground = menu.Foreground };
        option.Click += (_, _) => action();
        menu.Items.Add(option);
    }
    static void Pop(ContextMenu menu, FrameworkElement owner)
    {
        menu.PlacementTarget = owner;
        menu.Placement = PlacementMode.Bottom;
        menu.IsOpen = true;
    }
    static FrameworkElement Placeholder(TextBox box, string title)
    {
        var hint = Label(title, 12.5, placeholder);
        hint.IsHitTestVisible = false;
        hint.Margin = new(box.Margin.Left + box.Padding.Left + 3, 0, 5, 0);
        void Sync() => hint.Visibility = box.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        box.TextChanged += (_, _) => Sync();
        Sync();
        return new Grid { Children = { box, hint } };
    }

    // A small anchored sheet with keyboard dismissal. It never touches the system taskbar.
    static Window Sheet(string title, FrameworkElement source, FrameworkElement body, bool above = false)
    {
        var owner = Window.GetWindow(source) ?? Active;
        var sheet = new Window
        {
            Title = title,
            ShowInTaskbar = false,
            Owner = owner,
            SizeToContent = SizeToContent.WidthAndHeight,
            WindowStyle = WindowStyle.None,
            AllowsTransparency = true,
            Background = Brushes.Transparent,
            ResizeMode = ResizeMode.NoResize
        };
        var panel = Round(body, Tone("#FFFDFDFD", "#302E32"), 15);
        panel.BorderBrush = Tone("#22000000", "#32FFFFFF");
        panel.BorderThickness = new(1);
        panel.Margin = new(10);
        panel.Effect = Shade(.20, 14, 3);
        sheet.Content = panel;
        sheet.PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) { e.Handled = true; sheet.Close(); } };
        sheet.Loaded += (_, _) =>
        {
            if (owner == null || !source.IsLoaded) return;
            var offset = source.TranslatePoint(new Point(), owner);
            var anchor = new Rect(owner.Left + offset.X, owner.Top + offset.Y, source.ActualWidth, source.ActualHeight);
            var area = Hub.WorkArea(anchor);
            double x = above ? anchor.Left - 12 : anchor.Left - sheet.ActualWidth + 4;
            double y = above ? anchor.Top - sheet.ActualHeight + 6 : anchor.Top + (anchor.Height - sheet.ActualHeight) / 2;
            if (!above && x < area.Left && anchor.Right + sheet.ActualWidth <= area.Right) x = anchor.Right;
            sheet.Left = Math.Clamp(x, area.Left, Math.Max(area.Left, area.Right - sheet.ActualWidth));
            sheet.Top = Math.Clamp(y, area.Top, Math.Max(area.Top, area.Bottom - sheet.ActualHeight));
        };
        return sheet;
    }
}
