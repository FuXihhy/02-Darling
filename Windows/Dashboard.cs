using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using static Darling.Ui;

namespace Darling;

internal static partial class Hub
{
    static TextBlock? heightLabel;
    static Slider? heightSlider;
    static Button? playButton, stopButton, minus, plus;
    static DockPanel Beside(UIElement first, UIElement trailing)
    {
        var row = new DockPanel();
        DockPanel.SetDock(trailing, Dock.Right); row.Children.Add(trailing); row.Children.Add(first);
        return row;
    }
    static FrameworkElement Home()
    {
        var title = Text("我的 02", 25, Ink, true); title.FontWeight = FontWeights.Bold;
        var find = Btn("", FindPet);
        find.Content = Caption("scope", "找回桌宠", 16);
        find.Margin = new Thickness(0, 0, 14, 0);
        find.ToolTip = "移到主屏幕右下角并关闭鼠标穿透";
        var show = Switch(visible ? "显示桌宠" : "召回02", visible, Visible);
        show.ToolTip = visible ? "隐藏02" : "召回02，回到上次的位置";
        var header = Beside(title, Row(find, show));
        header.Margin = new Thickness(0, 0, 0, 20); header.Height = 30;
        var stage = new Grid { ClipToBounds = true };
        stage.Children.Add(new WindowScene());
        var code = Text("002", 17, Tone("#ABC43548", "#B3FFFFFF"), true);
        code.FontFamily = new FontFamily("Segoe UI Black"); code.FontStyle = FontStyles.Italic;
        var emblem = Beside(code, Icon("sparkle", 16, code.Foreground));
        emblem.Margin = new Thickness(17, 15, 17, 0); emblem.VerticalAlignment = VerticalAlignment.Top;
        stage.Children.Add(emblem);
        preview = new Portrait { Margin = new Thickness(18, 8, 18, 38), Pose = actor.Pose };
        stage.Children.Add(preview);
        WireDrop(stage); HookPinch(preview); AttachPreview(preview);
        statusText = Text("自然待机", 12, Ink, true); statusText.VerticalAlignment = VerticalAlignment.Bottom;
        statusText.HorizontalAlignment = HorizontalAlignment.Center; statusText.Margin = new Thickness(0, 0, 0, 14); stage.Children.Add(statusText);
        var left = new DockPanel();
        var controls = SizeControls();
        DockPanel.SetDock(controls, Dock.Bottom); left.Children.Add(controls); left.Children.Add(stage);
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(23) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { MinWidth = 307 });
        var right = Gallery();
        grid.Children.Add(left); Grid.SetColumn(right, 2); grid.Children.Add(right);
        var body = new DockPanel { Margin = new Thickness(25) };
        DockPanel.SetDock(header, Dock.Top); body.Children.Add(header); body.Children.Add(grid);
        return body;
    }

    static void UpdateSize()
    {
        if (heightLabel != null) heightLabel.Text = O.Height + " pt";
        if (plus != null) plus.IsEnabled = O.Height < 520;
        if (minus != null) minus.IsEnabled = O.Height > 120;
    }
    static FrameworkElement SizeControls()
    {
        var presets = new ContextMenu();
        foreach (var (name, height) in new[] { ("小号", 160), ("默认", 242), ("大号", 360), ("特大", 480) })
        {
            var choice = new MenuItem { Header = name + "　" + height + " pt", Tag = height };
            choice.Click += (_, _) => Resize(height);
            presets.Items.Add(choice);
        }
        heightLabel = Text("", 12); heightLabel.Width = 48;
        var sizes = Btn("", () =>
        {
            foreach (MenuItem item in presets.Items) item.IsChecked = O.Height == (int)item.Tag;
            presets.IsOpen = true;
        });
        sizes.Content = Row(heightLabel, Icon("chevron.down", 10));
        sizes.Height = 21; sizes.Padding = new Thickness(9, 0, 7, 0);
        sizes.Margin = new Thickness(0, 0, 6, 0); sizes.ToolTip = "选择常用尺寸";
        AutomationProperties.SetName(sizes, "选择常用尺寸");
        presets.PlacementTarget = sizes; presets.Placement = PlacementMode.Bottom;
        var reset = Symbol("arrow.counterclockwise", "恢复默认大小（242 pt）", () => Resize(242), 15);
        reset.Width = 18;
        var top = Beside(Text("桌宠大小", 13, Ink, true), Row(sizes, reset));
        heightSlider = Scale(120, 520, O.Height, 1, Resize);
        heightSlider.Margin = new Thickness(9, 0, 9, 0);
        AutomationProperties.SetName(heightSlider, "桌宠大小");
        var sizing = new DockPanel { Margin = new Thickness(0, 6, 0, 11) };
        minus = Symbol("minus", "缩小桌宠", () => Resize(O.Height - 10), 14);
        plus = Symbol("plus", "放大桌宠", () => Resize(O.Height + 10), 14);
        minus.Width = plus.Width = 16;
        DockPanel.SetDock(minus, Dock.Left); DockPanel.SetDock(plus, Dock.Right);
        sizing.Children.Add(minus); sizing.Children.Add(plus); sizing.Children.Add(heightSlider);
        UpdateSize();
        var pace = Segments(["静态", "安静", "自然"], O.Pace, i => { O.Pace = i; SaveOptions(); });
        pace.HorizontalAlignment = HorizontalAlignment.Center;
        AutomationProperties.SetName(pace, "待机模式");
        var controls = Col(top, sizing, pace);
        controls.Margin = new Thickness(4, 14, 4, 0);
        return controls;
    }

    static readonly Dictionary<string, (Border cell, Border line)> cells = new();
    static readonly string[] actionIcons = ["circle.hexagongrid", "eye", "ear", "cloud", "heart", "arrow.down", "figure.run.left", "figure.run", "moon.zzz", "party.popper", "headphones", "sparkles", "arrow.up", "hand.raised", "mouth", "binoculars", "wind", "butterfly"];
    static readonly SolidColorBrush cellIdle = Tone("#F4F4F3", "#2C2A2F"), cellOver = Tone("#EAE9E8", "#3A373E");
    static void UpdateGallery()
    {
        foreach (var (name, (cell, line)) in cells)
        {
            cell.Background = name == action ? Pale : cell.IsMouseOver ? cellOver : cellIdle;
            line.Visibility = name == action ? Visibility.Visible : Visibility.Hidden;
            ((ScaleTransform)line.RenderTransform).ScaleX = 0;
        }
        if (playButton != null)
        {
            string label = playlist ? "结束连播" : "连播";
            playButton.Content = Caption(playlist ? "stop.fill" : "play.fill", label, 13);
            playButton.IsEnabled = playlist || cells.Count != 0;
            AutomationProperties.SetName(playButton, label);
        }
        if (stopButton != null) stopButton.Visibility = action != "" && !playlist ? Visibility.Visible : Visibility.Collapsed;
    }
    static FrameworkElement Gallery()
    {
        cells.Clear();
        var keys = gallery.Keys.Where(k => !onlyFavorites || O.Favorites.Contains(k)).ToArray();
        var filter = Link("", () => { onlyFavorites = !onlyFavorites; Navigate(current); });
        filter.Content = Caption(onlyFavorites ? "square.grid.2x2" : "heart", onlyFavorites ? "全部" : "收藏", 14, Muted);
        var head = Beside(Text("动作图鉴", 17, Ink, true), filter);
        head.Margin = new Thickness(0, 0, 0, 8);
        var list = new UniformGrid { Columns = 2, Rows = Math.Max(1, (keys.Length + 1) / 2), Margin = new Thickness(-4, -2.5, -4, -2.5) };
        list.MaxHeight = list.Rows * 41; list.MinHeight = list.Rows * 31;
        foreach (var key in keys)
        {
            var item = gallery[key]; bool fav = O.Favorites.Contains(key);
            var play = Link("", () => Play(key));
            var label = Row(Text(item.Label, 13, Ink, true));
            var symbol = Icon(actionIcons[gallery.Keys.ToList().IndexOf(key)], 16, Red);
            symbol.Margin = new Thickness(1, 0, 9, 0);
            label.Children.Insert(0, symbol);
            play.Content = label; play.HorizontalContentAlignment = HorizontalAlignment.Left;
            play.Padding = new Thickness(11, 0, 0, 0);
            play.ToolTip = key == "sleepy" ? "每次有 2/3 的机会侧躺，1/3 站着睡。安睡约 31 秒，摸摸头可叫醒她" : $"播放{item.Label} · {item.Duration:F1} 秒";
            AutomationProperties.SetName(play, item.Label);
            var heart = Symbol(fav ? "heart.fill" : "heart", (fav ? "取消收藏" : "收藏") + item.Label, () =>
            {
                if (!O.Favorites.Remove(key)) O.Favorites.Add(key);
                SaveOptions(); Navigate(current);
            }, 12, fav ? Red : Tone("#B7B6B6", "#858189"));
            heart.Width = 29;
            var line = new Border { Height = 2, Background = Red, Opacity = .75, RenderTransform = new ScaleTransform(0, 1), Margin = new Thickness(10, 0, 10, 0), CornerRadius = new CornerRadius(1), VerticalAlignment = VerticalAlignment.Bottom, IsHitTestVisible = false };
            var group = new Grid(); group.Children.Add(Beside(play, heart)); group.Children.Add(line);
            var cell = new Border { CornerRadius = new CornerRadius(10), Margin = new Thickness(4, 2.5, 4, 2.5), Child = group };
            cell.MouseEnter += (_, _) => { if (key != action) cell.Background = cellOver; };
            cell.MouseLeave += (_, _) => { if (key != action) cell.Background = cellIdle; };
            cells.Add(key, (cell, line)); list.Children.Add(cell);
        }
        playButton = Btn("", () =>
        {
            if (playlist) { Play(""); return; }
            if (keys.Length == 0) return;
            next.Clear(); playlist = true; patSide = 1; wakeOnLanding = false;
            foreach (var k in keys) next.Enqueue(k);
            StartNext(); UpdateGallery();
        });
        playButton.Margin = new Thickness(0);
        stopButton = Btn("停止", () => Play("")); stopButton.Margin = new Thickness(8, 0, 0, 0);
        var playback = Beside(Row(playButton, stopButton), Text(keys.Length + " 个动作", 12, Muted));
        playback.Margin = new Thickness(0, 10, 0, 9); playback.Height = 25;
        UpdateGallery();
        var track = Switch("视线跟随", O.Track, v => { O.Track = v; SaveOptions(); });
        track.HorizontalAlignment = HorizontalAlignment.Left;
        var switches = Beside(track, Switch("待机呼吸", O.Breathing, v => { O.Breathing = v; SaveOptions(); }));
        switches.Margin = new Thickness(0, 10, 0, 9);
        var guide = Text("右键展开圆环，双击写便签。\n停在头顶听她说话，左右轻扫摸摸头。\n拖给她暂存资料，按住 Alt 滚动调大小。", 12, Muted);
        guide.LineHeight = 16;
        var foot = Col(Rule(), switches, guide);
        var content = new Grid { VerticalAlignment = VerticalAlignment.Top };
        content.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        content.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        if (keys.Length > 0)
        {
            content.Children.Add(list);
            content.VerticalAlignment = VerticalAlignment.Stretch;
            content.RowDefinitions[0].MaxHeight = list.Rows * 41 - 5;
        }
        else
        {
            var empty = Col(Icon("heart", 27, Muted), Text("点动作旁的爱心就能收藏", 13, Muted), Btn("查看全部动作", () => { onlyFavorites = false; Navigate(current); }));
            foreach (FrameworkElement el in empty.Children) { el.HorizontalAlignment = HorizontalAlignment.Center; el.Margin = new Thickness(0, 5, 0, 5); }
            empty.VerticalAlignment = VerticalAlignment.Center;
            content.VerticalAlignment = VerticalAlignment.Stretch;
            content.Children.Add(empty);
        }
        Grid.SetRow(playback, 1); content.Children.Add(playback);
        var right = new DockPanel(); DockPanel.SetDock(head, Dock.Top); DockPanel.SetDock(foot, Dock.Bottom);
        right.Children.Add(head); right.Children.Add(foot); right.Children.Add(content);
        return right;
    }
}

internal sealed class WindowScene : FrameworkElement
{
    protected override void OnRender(DrawingContext g)
    {
        double w = ActualWidth, h = ActualHeight, span = Math.Min(w * .8, h * .82), top = .1 * h, r = span / 2;
        var bounds = new Rect(RenderSize);
        var gradient = new LinearGradientBrush(Tone("#F9DCDB", "#2B2B42").Color, Tone("#FFF2DE", "#523947").Color, new Point(), new Point(1, 1));
        g.DrawRoundedRectangle(gradient, null, bounds, 18, 18);
        var rim = Tone("#ABFFFFFF", "#33FFFFFF");
        var arch = new StreamGeometry();
        using (var c = arch.Open())
        {
            c.BeginFigure(new(w / 2 - r, h), true, false);
            c.LineTo(new(w / 2 - r, top + r), true, false);
            c.ArcTo(new(w / 2 + r, top + r), new Size(r, r), 0, false, SweepDirection.Clockwise, true, false);
            c.LineTo(new(w / 2 + r, h), true, false);
        }
        var light = new LinearGradientBrush(new GradientStopCollection { new(Tone("#38FFFFFF", "#11FFFFFF").Color, 0), new(Tone("#1C827572", "#08827572").Color, .48), new(Brush("#00FFFFFF").Color, 1) }, 90);
        g.DrawGeometry(light, new Pen(rim, 2), arch);
        g.DrawLine(new Pen(rim, 1.5), new Point(w / 2, h * .102), new Point(w / 2, h));
        g.DrawLine(new Pen(rim, 1.5), new Point(w / 2 - r, top + r), new Point(w / 2 + r, top + r));
        for (int n = 1; n <= 16; n++)
        {
            var p = new Point(n * 37 % 101 / 101d * w, n * 67 % 95 / 110d * h);
            g.PushTransform(new RotateTransform(n * 1.4 * 180 / Math.PI, p.X, p.Y));
            g.DrawEllipse(Brush(n % 2 == 0 ? "#8CFFFFFF" : "#2EFF377A"), null, p, 3, 6); g.Pop();
        }
        g.DrawEllipse(Tone("#1C73263B", "#3B150F17"), null, new Point(w * .5, h - 46.5), w * .22, 4.5);
    }
}
