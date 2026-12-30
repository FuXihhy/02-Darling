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

internal static class Ui
{
    public static SolidColorBrush Brush(string hex)
    {
        var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex));
        brush.Freeze();
        return brush;
    }
    public static readonly SolidColorBrush Red = Brush("#BF364F"), Ink = Brush("#362931"), Muted = Brush("#76676D"),
        Paper = Brush("#FFFCF9"), Pale = Brush("#FCE8E9");
    public static TextBlock Text(string text, double size = 14, Brush? color = null, bool bold = false) => new()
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
        if (primary) { button.Background = Red; button.Foreground = Brushes.White; }
        button.Click += (_, _) => click();
        return button;
    }
    public static TextBox Input(string text = "", double width = double.NaN) => new() { Text = text, Width = width, Margin = new Thickness(3) };
    public static CheckBox Check(string text, bool value, Action<bool> change)
    {
        var box = new CheckBox { Content = text, IsChecked = value, Margin = new Thickness(5, 7, 14, 7), VerticalContentAlignment = VerticalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Cursor = Cursors.Hand };
        box.Click += (_, _) => change(box.IsChecked == true);
        return box;
    }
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
        Background = Brushes.White,
        BorderBrush = Brush("#EBE3E0"),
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
    static MessageBoxResult Alert(string text, MessageBoxButton buttons)
    {
        if (Hub.Testing) throw new InvalidOperationException("Unexpected message: " + text);
        var owner = Active;
        return owner == null ? MessageBox.Show(text, "02 · Darling", buttons) : MessageBox.Show(owner, text, "02 · Darling", buttons);
    }
    public static bool Confirm(string text) => Alert(text, MessageBoxButton.YesNo) == MessageBoxResult.Yes;
    public static void Info(string text) => Alert(text, MessageBoxButton.OK);
    public static ComboBox Choice(string[] labels, int index, Action<int> change)
    {
        var picker = new ComboBox
        {
            ItemsSource = labels,
            SelectedIndex = Math.Clamp(index, 0, labels.Length - 1),
            Margin = new Thickness(5),
            Padding = new Thickness(9, 5, 9, 5),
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
