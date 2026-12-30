global using System;
global using System.Collections.Generic;
global using System.IO;
global using System.Linq;
global using System.Threading.Tasks;
global using System.Windows;
global using System.Windows.Controls;
global using System.Windows.Media;
using System.Text.Json;
using System.Windows.Input;
using System.Windows.Threading;

namespace Darling;

internal static partial class Ui
{
    public static SolidColorBrush Brush(string hex)
    {
        var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex));
        brush.Freeze();
        return brush;
    }
    public static readonly SolidColorBrush Red = Tone("#C43548", "#FF8191"), Ink = Tone("#222122", "#F6F3F5"), Muted = Tone("#787779", "#B9B4BD"),
        Paper = Tone("#FEFDFC", "#1D1B20"), Pale = Tone("#F7E2E4", "#522C38"), Surface = Tone("#FFFFFF", "#2B292F"),
        AccentFill = Brush("#C43548");
    public static TextBlock Text(string text, double size = 13, Brush? color = null, bool bold = false) => new()
    {
        Text = text,
        FontSize = size,
        Foreground = color ?? Ink,
        FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal,
        TextWrapping = TextWrapping.Wrap,
        VerticalAlignment = VerticalAlignment.Center
    };
    public static Button Btn(string text, Action click, bool primary = false)
    {
        var button = new Button { Content = text, Margin = new Thickness(3) };
        if (primary) { button.BorderBrush = AccentFill; button.Background = AccentFill; button.Foreground = Brushes.White; }
        button.Click += (_, _) => click();
        return button;
    }
    public static TextBox Input(string text = "", double width = double.NaN) => new() { Text = text, Width = width, Margin = new Thickness(3) };
    // Pointer, keyboard and UI Automation all use OnToggle. Refreshing a
    // view from its model via IsChecked must not write the model again.
    sealed class SettingSwitch(Action<bool> change) : CheckBox
    {
        protected override void OnToggle()
        {
            base.OnToggle();
            change(IsChecked == true);
        }
    }
    public static CheckBox Check(string text, bool value, Action<bool> change) => new SettingSwitch(change)
    {
        Style = (Style)Application.Current.FindResource(typeof(CheckBox)),
        Content = text,
        IsChecked = value,
        Margin = new Thickness(5, 7, 14, 7),
        VerticalContentAlignment = VerticalAlignment.Center,
        VerticalAlignment = VerticalAlignment.Center,
        Cursor = Cursors.Hand
    };
    static T Populate<T>(T panel, IEnumerable<UIElement> items) where T : Panel
    {
        foreach (var element in items) panel.Children.Add(element);
        return panel;
    }
    public static StackPanel Row(params UIElement[] items) => Populate(new StackPanel { Orientation = Orientation.Horizontal }, items);
    public static WrapPanel Wrap(params UIElement[] items) => Populate(new WrapPanel(), items);
    public static StackPanel Col(params UIElement[] items) => Populate(new StackPanel(), items);
    public static Border Card(UIElement content, double padding = 14) => new()
    {
        Background = Surface,
        BorderBrush = Tone("#EBE3E0", "#48444B"),
        BorderThickness = new Thickness(1),
        CornerRadius = new CornerRadius(14),
        Padding = new Thickness(padding),
        Margin = new Thickness(4),
        Child = content
    };
    public static ScrollViewer Scroll(UIElement content) => new()
    {
        Content = content,
        VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
        HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
        PanningMode = PanningMode.VerticalOnly
    };
    public static Window? Active => Application.Current.Windows.OfType<Window>().FirstOrDefault(w => w.IsActive && w.IsVisible);
    public static string? Prompt(string title, string label, string initial = "")
    {
        if (Hub.Testing) throw new InvalidOperationException("Unexpected prompt: " + title);
        var box = Input(initial);
        var dialog = new Window
        {
            Title = title,
            Owner = Active,
            WindowStartupLocation = Active == null ? WindowStartupLocation.CenterScreen : WindowStartupLocation.CenterOwner,
            Width = 420,
            SizeToContent = SizeToContent.Height,
            ResizeMode = ResizeMode.NoResize,
            ShowInTaskbar = false
        };
        var ok = Btn("确定", () => dialog.DialogResult = true, true);
        ok.IsDefault = true;
        var cancel = Btn("取消", () => dialog.DialogResult = false);
        cancel.IsCancel = true;
        var footer = Row(cancel, ok); footer.HorizontalAlignment = HorizontalAlignment.Right;
        var body = Col(Text(label), box, footer); body.Margin = new Thickness(20);
        dialog.Content = body;
        dialog.Loaded += (_, _) => { box.Focus(); box.SelectAll(); };
        return dialog.ShowDialog() == true ? box.Text : null;
    }
    static bool Alert(string text, bool confirm)
    {
        if (Hub.Testing) throw new InvalidOperationException("Unexpected message: " + text);
        var owner = Active;
        var dialog = new Window
        {
            Title = "02 · Darling",
            Width = 367,
            SizeToContent = SizeToContent.Height,
            ResizeMode = ResizeMode.NoResize,
            ShowInTaskbar = false,
            Owner = owner,
            WindowStartupLocation = owner == null ?
                WindowStartupLocation.CenterScreen : WindowStartupLocation.CenterOwner
        };
        var icon = Icon("heart.fill", 28, Red); icon.HorizontalAlignment = HorizontalAlignment.Center;
        var message = Text(text, 14); message.TextAlignment = TextAlignment.Center; message.Margin = new Thickness(0, 13, 0, 17);
        var buttons = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1 };
        if (confirm)
        {
            var cancel = Btn("取消", () => dialog.DialogResult = false); cancel.IsCancel = true; buttons.Children.Add(cancel);
        }
        var ok = Btn("确定", () => dialog.DialogResult = true, true); ok.IsDefault = true; buttons.Children.Add(ok);
        var content = Col(icon, message, buttons); content.Margin = new Thickness(23, 16, 23, 19);
        dialog.Content = content;
        return dialog.ShowDialog() == true;
    }
    public static bool Confirm(string text) => Alert(text, true);
    public static void Info(string text) => Alert(text, false);
    public static ComboBox Choice(string[] labels, int index, Action<int> change)
    {
        var picker = new ComboBox
        {
            ItemsSource = labels,
            SelectedIndex = Math.Clamp(index, 0, labels.Length - 1),
            Margin = new Thickness(5),
            Padding = new Thickness(8, 3, 6, 3),
            VerticalAlignment = VerticalAlignment.Center,
            MinWidth = 94
        };
        picker.SelectionChanged += (_, _) => { if (picker.SelectedIndex >= 0) change(picker.SelectedIndex); };
        return picker;
    }
    public static Slider Scale(double min, double max, double value, double step, Action<double> update)
    {
        var slider = new Slider
        {
            Minimum = min,
            Maximum = max,
            Value = value,
            TickFrequency = step,
            IsSnapToTickEnabled = true,
            IsMoveToPointEnabled = true,
            SmallChange = step,
            LargeChange = step * 5,
            VerticalAlignment = VerticalAlignment.Center,
            Margin = new Thickness(10, 6, 10, 6)
        };
        slider.ValueChanged += (_, _) => update(slider.Value);
        return slider;
    }
    public static TextBlock Heading(string name)
    {
        var t = Text(name, 17, Ink, true); t.Margin = new Thickness(3, 0, 0, 8); return t;
    }
    public static DispatcherTimer Every(int ms, Action action)
    {
        var timer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromMilliseconds(ms) };
        timer.Tick += (_, _) => action();
        timer.Start(); return timer;
    }
    public static void Later(int ms, Action action)
    {
        DispatcherTimer? t = null;
        t = Every(ms, () => { t!.Stop(); action(); });
    }
}

internal static partial class Hub
{
    public static string Root { get; private set; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "02-Darling");
    public static Window Main { get; private set; } = null!;
    public static bool Testing { get; private set; }
    public static bool Presenting { get; private set; }
    public static T Load<T>(string filename, T fallback)
    {
        var path = Path.Combine(Root, filename);
        try
        {
            using var stream = File.OpenRead(path);
            return JsonSerializer.Deserialize<T>(stream) ?? throw new InvalidDataException("空数据文件 " + Path.GetFileName(path));
        }
        catch (FileNotFoundException) { return fallback; }
        catch (DirectoryNotFoundException) { return fallback; }
    }
    public static void Save<T>(string filename, T data)
    {
        var path = Path.Combine(Root, filename);
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var tmp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            using (var stream = new FileStream(tmp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                JsonSerializer.Serialize(stream, data);
                stream.Flush(true);
            }
            File.Move(tmp, path, true);
        }
        finally { if (File.Exists(tmp)) File.Delete(tmp); }
    }
    public static string Source(string name)
    {
        using var reader = new StreamReader(typeof(Hub).Assembly.GetManifestResourceStream(name + ".swift")!);
        return reader.ReadToEnd();
    }
}
