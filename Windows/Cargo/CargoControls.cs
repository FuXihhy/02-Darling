using System.Windows.Automation;
using System.Windows.Input;

namespace Darling;

internal static partial class Cargo
{
    // Cargo controls use SwiftUI's plain button treatment, distinct from the dialog buttons.
    private static ControlTemplate? flatTemplate;

    private static Image Spinner()
    {
        var wheel = Vector(14, 14, 20, 20, g =>
        {
            for (int i = 0; i < 12; i++)
            {
                g.PushTransform(new RotateTransform(i * 30, 10, 10));
                g.PushOpacity(.15 + i * .07);
                g.DrawLine(RoundPen(Secondary, 1.8), new Point(10, 1.4), new Point(10, 5));
                g.Pop();
                g.Pop();
            }
        });
        var rotation = new RotateTransform();
        wheel.RenderTransformOrigin = new Point(.5, .5);
        wheel.RenderTransform = rotation;
        wheel.IsVisibleChanged += (_, _) =>
        {
            var spin = new System.Windows.Media.Animation.DoubleAnimation(0, 360, TimeSpan.FromSeconds(.9))
            {
                RepeatBehavior = System.Windows.Media.Animation.RepeatBehavior.Forever
            };
            rotation.BeginAnimation(RotateTransform.AngleProperty, wheel.IsVisible ? spin : null);
        };
        wheel.Visibility = Visibility.Collapsed;
        wheel.Margin = new Thickness(0, 0, 7, 0);
        return wheel;
    }

    private static System.Windows.Controls.Primitives.Thumb ResizeHandle()
    {
        var fill = new FrameworkElementFactory(typeof(Border));
        fill.SetValue(Border.BackgroundProperty, Brushes.Transparent);
        var handle = new System.Windows.Controls.Primitives.Thumb
        {
            Template = new ControlTemplate(typeof(System.Windows.Controls.Primitives.Thumb)) { VisualTree = fill },
            Width = 15,
            Height = 15,
            Cursor = Cursors.SizeNWSE,
            HorizontalAlignment = HorizontalAlignment.Right,
            VerticalAlignment = VerticalAlignment.Bottom,
            Margin = new Thickness(0, 0, -10, -10),
            Focusable = false
        };
        handle.DragDelta += (_, e) =>
        {
            if (Popup is not { } window) return;
            var area = Hub.WorkArea(new Rect(window.Left, window.Top, window.Width, window.Height));
            window.Width = Math.Clamp(window.Width + e.HorizontalChange, window.MinWidth,
                Math.Max(window.MinWidth, area.Right - window.Left));
            window.Height = Math.Clamp(window.Height + e.VerticalChange, window.MinHeight,
                Math.Max(window.MinHeight, area.Bottom - window.Top));
        };
        return handle;
    }

    private static ControlTemplate FlatTemplate()
    {
        if (flatTemplate != null) return flatTemplate;
        var content = new FrameworkElementFactory(typeof(ContentPresenter));
        content.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        content.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        content.SetValue(ContentPresenter.RecognizesAccessKeyProperty, false);
        var background = new FrameworkElementFactory(typeof(Border));
        background.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BackgroundProperty));
        background.SetValue(Border.PaddingProperty, new TemplateBindingExtension(Control.PaddingProperty));
        background.SetValue(Border.CornerRadiusProperty, new CornerRadius(8));
        background.AppendChild(content);
        var template = new ControlTemplate(typeof(Button)) { VisualTree = background };
        void OpacityWhen(DependencyProperty property, bool value, double alpha)
        {
            var trigger = new Trigger { Property = property, Value = value };
            trigger.Setters.Add(new Setter(UIElement.OpacityProperty, alpha));
            template.Triggers.Add(trigger);
        }
        OpacityWhen(UIElement.IsMouseOverProperty, true, .78);
        OpacityWhen(Button.IsPressedProperty, true, .58);
        OpacityWhen(UIElement.IsEnabledProperty, false, .42);
        return flatTemplate = template;
    }

    private static Button Flat(string name, Action click, UIElement? content = null, Brush? fill = null)
    {
        var button = new Button
        {
            Template = FlatTemplate(),
            Style = null,
            Margin = new Thickness(0),
            Padding = new Thickness(0),
            Background = fill ?? Brushes.Transparent,
            Content = content,
            Cursor = Cursors.Hand,
            VerticalAlignment = VerticalAlignment.Center,
            HorizontalContentAlignment = HorizontalAlignment.Center,
            VerticalContentAlignment = VerticalAlignment.Center,
            BorderThickness = new Thickness(0)
        };
        button.Click += (_, _) => click();
        AutomationProperties.SetName(button, name);
        return button;
    }

    private static Button IconButton(string icon, string title, Action click, double side = 27, Brush? ink = null,
        Brush? fill = null, double glyph = 14)
    {
        var button = Flat(title, click, Glyph(icon, glyph, ink ?? Secondary), fill ?? IconFill);
        button.Width = button.Height = side;
        button.ToolTip = title;
        return button;
    }

    private static StackPanel Caption(string key, string text, double size, Brush color, double glyph, bool bold = false,
        double gap = 5)
    {
        var icon = Glyph(key, glyph, color);
        icon.Margin = new Thickness(0, 0, gap, 0);
        var label = Ui.Text(text, size, color, bold);
        label.TextWrapping = TextWrapping.NoWrap;
        return Ui.Row(icon, label);
    }

    private static TextBlock Line(string text, double size, Brush? ink = null, bool bold = false)
    {
        var label = Ui.Text(text, size, ink ?? Label, bold);
        label.TextWrapping = TextWrapping.NoWrap;
        label.TextTrimming = TextTrimming.CharacterEllipsis;
        return label;
    }

    // Ellipsize the center, keeping both the beginning of a name and its extension.
    private static TextBlock Middle(string value, double size, Brush color, FontWeight weight)
    {
        var label = Line(value, size, color);
        label.FontWeight = weight;
        label.ToolTip = value;
        label.SizeChanged += (_, e) =>
        {
            if (!e.WidthChanged || e.NewSize.Width < 1) return;
            var font = new Typeface(label.FontFamily, label.FontStyle, label.FontWeight, label.FontStretch);
            bool Fits(string s) => new FormattedText(s, System.Globalization.CultureInfo.CurrentUICulture,
                FlowDirection.LeftToRight, font, size, color, VisualTreeHelper.GetDpi(label).PixelsPerDip).Width
                <= e.NewSize.Width + .5;
            if (Fits(value)) { label.Text = value; return; }
            var starts = System.Globalization.StringInfo.ParseCombiningCharacters(value);
            int lo = 0, hi = starts.Length;
            string Elide(int n)
            {
                if (n == 0) return "…";
                int right = n / 2;
                return value[..starts[n - right]] + "…" + (right == 0 ? "" : value[starts[starts.Length - right]..]);
            }
            while (lo + 1 < hi)
            {
                int mid = (lo + hi) / 2;
                if (Fits(Elide(mid))) lo = mid;
                else hi = mid;
            }
            label.Text = Elide(lo);
        };
        return label;
    }

    private sealed partial class Board
    {
        private readonly List<Button> categories = [];
        private readonly TextBlock searchHint = Line("搜索资料", 13, Ui.Tone("#929194", "#A4A3A8"));
        private readonly Button clearSearch, clearGroup;
        private readonly StackPanel initial, chosen;
        private readonly Button clearFilter, showAll;
        private readonly TextBlock hint = Line("·  拖动空白处框选，空格预览", 12, Secondary);
        private readonly TextBlock emptyTitle, emptyHint;
        private readonly FrameworkElement logo, noMatches;
        private readonly Border dropTarget;
        private readonly System.Windows.Shapes.Rectangle rim = new() { IsHitTestVisible = false };

        private bool Filtering => filter != 0 || search.Text.Length != 0 || groupName.Length > 0;

        private void ResetFilter()
        {
            filter = 0;
            groupName = "";
            if (search.Text.Length == 0) Refresh();
            else search.Clear();
        }

        private Button ActionButton(string title, string icon, Action click, bool strong = false)
        {
            var ink = strong ? Brushes.White : Rose;
            var button = Flat(title, click, Caption(icon, title, small ? 12 : 13, ink, 14, true), strong ? PrimaryFill : ActionFill);
            button.Height = small ? 28 : 31;
            double pad = small ? strong ? 9.5 : 10 : 12;
            button.Padding = new Thickness(pad, 0, pad, 0);
            return button;
        }

        private static void OpenMenu(Button button, ContextMenu menu)
        {
            menu.PlacementTarget = button;
            menu.Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom;
            menu.IsOpen = true;
        }

        private Button AddItems()
        {
            Button add = null!;
            add = ActionButton("添加", "plus", () =>
            {
                var menu = new ContextMenu();
                Add(menu, "添加文件…", ChooseFiles, "Ctrl + O");
                Add(menu, "添加文件夹…", ChooseFolders);
                OpenMenu(add, menu);
            }, !small);
            return add;
        }

        private Button More()
        {
            Button menu = null!;
            menu = IconButton("ellipsis", "更多操作", () => OpenMenu(menu, Options()), 28,
                small ? Rose : Secondary, small ? Brushes.Transparent : IconFill, 16);
            if (small) menu.Width = 20;
            return menu;
        }

        private Border SearchField()
        {
            search.Margin = new Thickness(0);
            search.Padding = new Thickness(0);
            search.Background = Brushes.Transparent;
            search.BorderThickness = new Thickness(0);
            search.FontSize = 13;
            search.VerticalContentAlignment = VerticalAlignment.Center;
            search.ToolTip = "搜索文件名、资料组或文字内容 · Ctrl + F";
            searchHint.IsHitTestVisible = false;
            var icon = Glyph("magnifyingglass", 14, Secondary);
            icon.Margin = new Thickness(0, 0, 7, 0);
            var content = new DockPanel();
            DockPanel.SetDock(clearSearch, Dock.Right);
            content.Children.Add(clearSearch);
            content.Children.Add(icon);
            var field = new Grid();
            field.Children.Add(search);
            field.Children.Add(searchHint);
            content.Children.Add(field);
            var border = new Border
            {
                Child = content,
                Background = Ui.Tone("#0D000000", "#0DFFFFFF"),
                CornerRadius = new CornerRadius(9),
                Width = 166,
                Height = 31,
                Padding = new Thickness(10, 0, 10, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            search.TextChanged += (_, _) => Refresh();
            search.PreviewKeyDown += (_, e) =>
            {
                if (e.Key != Key.Escape) return;
                search.Clear();
                Focus();
                e.Handled = true;
            };
            return border;
        }

        private static StackPanel Spaced(double gap, params FrameworkElement[] items)
        {
            var row = Ui.Row();
            foreach (var item in items)
            {
                if (row.Children.Count > 0) item.Margin = new Thickness(gap, 0, 0, 0);
                row.Children.Add(item);
            }
            return row;
        }

        private DockPanel Header()
        {
            var title = Line("暂存舱", small ? 16 : 23, Label, true);
            title.FontWeight = FontWeights.Bold;
            title.Height = small ? 21 : 30;
            var sub = Ui.Row();
            sub.Margin = new Thickness(0, small ? 0 : 2, 0, 0);
            sub.RenderTransform = new TranslateTransform(0, small ? -1.5 : -1);
            sub.Height = small ? 10 : 12;
            foreach (var c in "DROP SPACE  ·  002")
            {
                var letter = Ui.Text(c.ToString(), small ? 8 : 10, Rose, true);
                letter.FontFamily = new FontFamily("Consolas");
                letter.TextWrapping = TextWrapping.NoWrap;
                letter.FontWeight = FontWeights.Bold;
                letter.Width = small ? 5.6 : 7.2;
                letter.UseLayoutRounding = false;
                sub.Children.Add(letter);
            }
            sub.UseLayoutRounding = false;
            var brand = Spaced(small ? 8 : 12, Wings(small), Ui.Col(title, sub));
            brand.Background = Brushes.Transparent;
            brand.VerticalAlignment = VerticalAlignment.Center;
            var header = new DockPanel { Margin = new Thickness(0, 0, 0, small ? 10 : 16) };
            StackPanel actions;
            if (small)
            {
                brand.Cursor = Cursors.SizeAll;
                brand.MouseLeftButtonDown += (_, e) =>
                {
                    if (e.LeftButton == MouseButtonState.Pressed) Popup?.DragMove();
                    e.Handled = true;
                };
                Button keep = null!;
                void UpdatePin()
                {
                    keep.ToolTip = pinned ? "取消置顶" : "置顶暂存舱";
                    keep.Background = pinned ? ActionFill : IconFill;
                    keep.Content = Glyph(pinned ? "pin.fill" : "pin", 14, pinned ? Rose : Secondary);
                }
                keep = IconButton("pin", "置顶暂存舱", () =>
                {
                    pinned = !pinned;
                    if (Popup != null) Popup.Topmost = pinned;
                    UpdatePin();
                });
                UpdatePin();
                actions = Spaced(8, keep, IconButton("expand", "前往工作台", () => Reveal(Ids)),
                    IconButton("xmark", "关闭暂存舱 · Esc", Hide));
            }
            else actions = Spaced(12, SearchField(), IconButton("window", "打开迷你暂存舱 · Ctrl + J", Show), AddItems(), More());
            DockPanel.SetDock(actions, Dock.Right);
            header.Children.Add(actions);
            header.Children.Add(brand);
            return header;
        }

        private DockPanel Toolbar()
        {
            var bar = new DockPanel { Margin = new Thickness(0, 0, 0, 16) };
            var actions = Spaced(5, group, clearGroup, list);
            DockPanel.SetDock(actions, Dock.Right);
            bar.Children.Add(actions);
            foreach (var name in new[] { "全部", "图片", "文档", "链接", "文字", "文件夹", "已固定" })
            {
                int index = categories.Count;
                var chip = Flat(name, () => { filter = index; Refresh(); }, Line(name, 13, Secondary));
                chip.Padding = new Thickness(9, 0, 9, 0);
                chip.Height = 27;
                categories.Add(chip);
            }
            bar.Children.Add(Spaced(4, [.. categories]));
            return bar;
        }

        private void LayoutControls()
        {
            var blank = search.Text.Length == 0;
            searchHint.Visibility = blank ? Visibility.Visible : Visibility.Collapsed;
            clearSearch.Visibility = blank ? Visibility.Collapsed : Visibility.Visible;
            clearGroup.Visibility = groupName.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
            var color = groupName.Length == 0 ? Secondary : Rose;
            var name = Middle(groupName.Length == 0 ? "资料组" : groupName, 12, color, FontWeights.Medium);
            name.Width = groupName.Length == 0 ? 38 : 62;
            group.Content = Spaced(5, Glyph("stack", 14, color), name, Glyph("chevron.down", 10, color));
            group.ToolTip = groupName.Length == 0 ? "资料组" : groupName;
            list.Content = Glyph(listMode ? "grid" : "list", 14, Secondary);
            list.ToolTip = listMode ? "网格显示" : "列表显示";
            for (int n = 0; n < categories.Count; n++)
            {
                bool active = n == filter;
                var button = categories[n];
                var label = (TextBlock)button.Content;
                button.Background = active ? Ui.Tone("#1CC63349", "#1CFF7A8A") : Brushes.Transparent;
                label.Foreground = active ? Rose : Secondary;
                label.FontWeight = active ? FontWeights.SemiBold : FontWeights.Normal;
            }
        }
    }
}
