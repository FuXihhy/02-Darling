using System.Windows.Input;
using System.Windows.Controls.Primitives;
using System.Windows.Threading;
using Rectangle = System.Windows.Shapes.Rectangle;

namespace Darling;

internal static partial class Cargo
{
    // The pop-up and workbench intentionally share storage, never each other's selection or filters.
    private sealed partial class Board : Grid
    {
        private readonly bool small;
        private readonly TextBox search = Ui.Input("", 178);
        private readonly Button group, list, codex, todo, organize;
        private readonly TextBlock count = Ui.Text("", 12, Ui.Muted, true);
        private readonly Border surface = new()
        {
            CornerRadius = new CornerRadius(14),
            BorderThickness = new Thickness(1),
            Background = Ui.Brush("#FFF7F7"),
            BorderBrush = Ui.Brush("#F2D4D7"),
            Padding = new Thickness(5)
        };
        private readonly WrapPanel tiles = new() { Background = Brushes.Transparent };
        private readonly List<Border> cards = [];
        private readonly List<Border> badges = [];
        private readonly ScrollViewer scroll;
        private readonly StackPanel empty;
        private readonly Canvas overlay = new() { IsHitTestVisible = false, ClipToBounds = true };
        private readonly Rectangle marker = new()
        {
            Stroke = Ui.Red,
            Fill = Ui.Brush("#2CC93349"),
            RadiusX = 3,
            RadiusY = 3,
            Visibility = Visibility.Hidden
        };
        private readonly Border toast = new()
        {
            Background = Ui.Brush("#F4352930"),
            CornerRadius = new CornerRadius(11),
            Padding = new Thickness(12, 7, 12, 7),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Bottom,
            Margin = new Thickness(8),
            Visibility = Visibility.Collapsed,
            IsHitTestVisible = false
        };
        private int notification;
        private List<Item> rows = [];
        private HashSet<Guid> selected;
        private List<Item> Picked => rows.Where(i => selected.Contains(i.Id)).ToList();
        private Guid[] Ids => Picked.Select(i => i.Id).ToArray();
        private Guid? anchor, lead;
        private string groupName = "";
        private int filter;
        private bool listMode;
        private int columns = 1;
        private Point? origin;
        private int press;
        private bool singleOnRelease;
        private HashSet<Guid> existing = [];
        private static Guid[]? dragging;
        private int insertion = -1;

        private Button Tool(string caption, Action action, string? help = null, bool primary = false)
        {
            var button = Ui.Btn(caption, action, primary);
            button.Padding = small ? new Thickness(8, 5, 8, 5) : new Thickness(11, 7, 11, 7);
            button.FontSize = small ? 12 : 13;
            button.FontWeight = FontWeights.SemiBold;
            button.ToolTip = help;
            return button;
        }

        private Button MenuButton(string text, Func<ContextMenu> get, string? help = null)
        {
            Button button = null!;
            button = Tool(text, () =>
            {
                var menu = get();
                menu.PlacementTarget = button;
                menu.Placement = PlacementMode.Bottom;
                menu.IsOpen = true;
            }, help);
            return button;
        }

        public Board(bool compact, IEnumerable<Guid> focus)
        {
            small = compact;
            selected = focus.ToHashSet();
            Focusable = true;
            Margin = new Thickness(small ? 12 : 22);
            var layout = new DockPanel();
            Children.Add(layout);
            var title = Ui.Text("暂存舱", small ? 17 : 24, Ui.Ink, true);
            var subtitle = Ui.Text("D R O P   S P A C E     ·     0 0 2", small ? 9 : 10, Ui.Red, true);
            var wing = new System.Windows.Shapes.Path
            {
                Data = Geometry.Parse("M 1,3 L 20,10 24,6 28,10 47,3 42,9 31,13 37,13 28,17 24,22 20,17 11,13 17,13 6,9 Z M 20,10 L 18,13 20,17 M 28,10 L 30,13 28,17 M 24,10 L 22,13 24,16 26,13 Z"),
                Stretch = Stretch.Uniform,
                Stroke = Ui.Red,
                StrokeThickness = 1.2,
                Width = small ? 35 : 45,
                Height = 35,
                Margin = new Thickness(2, 0, 9, 0)
            };
            var brand = Ui.Row(wing, Ui.Col(title, subtitle));
            brand.VerticalAlignment = VerticalAlignment.Center;
            var header = new DockPanel { Margin = new Thickness(0, 0, 0, small ? 10 : 12), Background = Brushes.Transparent };
            var actions = Ui.Row();
            DockPanel.SetDock(actions, Dock.Right);
            header.Children.Add(actions);
            header.Children.Add(brand);
            DockPanel.SetDock(header, Dock.Top);
            layout.Children.Add(header);
            if (small)
            {
                brand.Cursor = Cursors.SizeAll;
                brand.MouseLeftButtonDown += (_, e) =>
                {
                    if (e.LeftButton == MouseButtonState.Pressed) Popup?.DragMove();
                    e.Handled = true;
                };
                Button keep = null!;
                keep = Tool(pinned ? "已置顶" : "置顶", () =>
                {
                    pinned = !pinned;
                    if (Popup != null) Popup.Topmost = pinned;
                    keep.Content = pinned ? "已置顶" : "置顶";
                    keep.Foreground = pinned ? Ui.Red : Ui.Ink;
                }, "让暂存舱保持在最上层");
                actions.Children.Add(keep);
                actions.Children.Add(Tool("⤢", () => Reveal(Ids), "在工作台展开"));
                actions.Children.Add(Tool("✕", Hide, "收起暂存舱 · Esc"));
            }
            else
            {
                actions.Children.Add(Tool("打开小舱", Show, "Ctrl + J"));
                actions.Children.Add(Tool("粘贴", Paste, "Ctrl + V"));
                actions.Children.Add(Tool("＋ 文件", ChooseFiles, "Ctrl + O", true));
                actions.Children.Add(Tool("＋ 文件夹", ChooseFolders));
            }
            group = MenuButton("所有资料组 ▾", Groups);
            group.MaxWidth = 130;
            list = Tool("列表", () => { listMode = !listMode; Refresh(); });
            if (!small)
            {
                var kind = Ui.Choice(["全部类型", "图片", "文档", "网页", "文字", "文件夹", "已固定"], 0, n =>
                {
                    filter = n;
                    Refresh();
                });
                search.ToolTip = "搜索文件名、资料组或文字内容";
                search.TextChanged += (_, _) => Refresh();
                var toolbar = Ui.Wrap(Ui.Text("搜索", 13, Ui.Muted), search, kind, group, list,
                    Tool("重置", () => { groupName = ""; kind.SelectedIndex = 0; search.Clear(); Refresh(); }));
                toolbar.Margin = new Thickness(2, 0, 0, 9);
                DockPanel.SetDock(toolbar, Dock.Top);
                layout.Children.Add(toolbar);
            }

            todo = Tool(small ? "＋ 待办" : "创建待办", MakeTodo);
            todo.Background = Ui.Pale;
            todo.Foreground = Ui.Red;
            codex = Tool(small ? "↗ Codex" : "交给 Codex", () => Handoff(Ids, ""), "先在本机预览，确认后发送", true);
            organize = MenuButton("整理 ▾", Organize);
            var commands = Ui.Row(todo, organize, codex, MenuButton("•••", () => Options(), "更多操作"));
            var footer = new DockPanel { Margin = new Thickness(2, 8, 0, 0) };
            DockPanel.SetDock(commands, Dock.Right);
            footer.Children.Add(commands);
            count.TextWrapping = TextWrapping.NoWrap;
            count.TextTrimming = TextTrimming.CharacterEllipsis;
            footer.Children.Add(count);
            DockPanel.SetDock(footer, Dock.Bottom);
            layout.Children.Add(footer);

            empty = Ui.Col(Ui.Text("将资料拖到这里", small ? 15 : 19, Ui.Red, true),
                Ui.Text("文件、文件夹、图片、网页或文字", 13, Ui.Muted),
                Ui.Text("按 Ctrl + V 粘贴，原件保留在原处", 12, Ui.Muted));
            foreach (TextBlock label in empty.Children)
            {
                label.TextAlignment = TextAlignment.Center;
                label.Margin = new Thickness(0, 3, 0, 3);
            }
            empty.HorizontalAlignment = HorizontalAlignment.Center;
            empty.VerticalAlignment = VerticalAlignment.Center;
            empty.IsHitTestVisible = false;

            var region = new Grid();
            scroll = Ui.Scroll(tiles);
            scroll.Focusable = false;
            region.Children.Add(scroll);
            region.Children.Add(empty);
            overlay.Children.Add(marker);
            region.Children.Add(overlay);
            region.Children.Add(toast);
            surface.Child = region;
            layout.Children.Add(surface);
            AllowDrop = true;
            PreviewDragOver += DragOverBoard;
            PreviewDrop += Deposit;
            PreviewDragLeave += (_, _) => ClearDrag();
            tiles.MouseLeftButtonDown += Press;
            tiles.MouseMove += MovePointer;
            tiles.MouseLeftButtonUp += Release;
            tiles.LostMouseCapture += (_, _) => EndPress();
            tiles.MouseRightButtonUp += (_, e) =>
            {
                Focus();
                var index = Hit(e.GetPosition(tiles));
                if (index >= 0 && !selected.Contains(rows[index].Id)) Pick(index, ModifierKeys.None);
                var menu = Options(index < 0);
                menu.PlacementTarget = tiles;
                menu.Placement = PlacementMode.MousePoint;
                menu.IsOpen = true;
                e.Handled = true;
            };
            PreviewKeyDown += KeyAction;
            scroll.ScrollChanged += (_, e) => { if (e.ViewportWidthChange != 0 || e.ViewportHeightChange != 0) Fit(); };
            Loaded += (_, _) =>
            {
                Boards.Add(this);
                Refresh();
                if (Data.Locked) Notify("暂存舱无法打开，已保留原有资料。请检查数据目录。");
                if (selected.Count > 0)
                    Dispatcher.BeginInvoke(() => RevealSelection(), DispatcherPriority.Loaded);
            };
            Unloaded += (_, _) => Boards.Remove(this);
            IsVisibleChanged += (_, _) => { if (IsVisible) Refresh(); };
        }

        public void Notify(string text)
        {
            var epoch = ++notification;
            toast.Child = Ui.Text(text, 12, Brushes.White);
            toast.Visibility = Visibility.Visible;
            Ui.Later(4400, () => { if (epoch == notification) toast.Visibility = Visibility.Collapsed; });
        }

        private bool Match(Item i)
        {
            if (groupName.Length > 0 && i.Group != groupName) return false;
            var needle = search.Text.Trim();
            bool Contains(string? value) => value?.Contains(needle, StringComparison.CurrentCultureIgnoreCase) == true;
            if (!Contains(i.Name) && !Contains(i.Text) && !Contains(i.Group)) return false;
            return filter switch
            {
                1 => i.Kind == Kind.Image,
                2 => i.Kind is Kind.File or Kind.Pdf,
                3 => i.Kind == Kind.Link,
                4 => i.Kind == Kind.Text,
                5 => i.Kind == Kind.Folder,
                6 => i.Pinned,
                _ => true
            };
        }

        public void Refresh()
        {
            if (groupName.Length > 0 && Data.Entries.All(i => i.Group != groupName)) groupName = "";
            group.Content = Short(groupName.Length == 0 ? "所有资料组" : groupName, 7) + " ▾";
            list.Content = listMode ? "网格" : "列表";
            rows = Data.Entries.Where(Match).ToList();
            selected.IntersectWith(rows.Select(i => i.Id));
            tiles.Children.Clear();
            cards.Clear();
            badges.Clear();
            foreach (var i in rows) AddCard(i);
            empty.Visibility = rows.Count == 0 ? Visibility.Visible : Visibility.Hidden;
            ((TextBlock)empty.Children[0]).Text = Data.Entries.Count == 0 ? "将资料拖到这里" : "没有符合筛选的资料";
            Fit();
            MarkSelection();
        }

        private static string Short(string text, int length)
        {
            if (text.Length <= length) return text;
            return text[..(char.IsHighSurrogate(text[length - 1]) ? length - 1 : length)] + "…";
        }

        private void AddCard(Item item)
        {
            var picture = TileImage(item, listMode);
            var name = Ui.Text(item.Kind == Kind.Link ? Path.GetFileNameWithoutExtension(item.Name) : item.Name,
                listMode ? 14 : small ? 11.5 : 12, Ui.Ink, true);
            name.TextWrapping = TextWrapping.NoWrap;
            name.TextTrimming = TextTrimming.CharacterEllipsis;
            var body = new DockPanel();
            if (listMode)
            {
                picture.Width = 52;
                picture.Margin = new Thickness(0, 0, 12, 0);
                body.Children.Add(picture);
                var detail = Ui.Text($"{item.Label}   ·   {item.Created.ToLocalTime():MM/dd HH:mm}" +
                    (item.Group.Length == 0 ? "" : "   ·   " + item.Group), 11, Ui.Muted);
                detail.TextTrimming = TextTrimming.CharacterEllipsis;
                detail.TextWrapping = TextWrapping.NoWrap;
                body.Children.Add(Ui.Col(name, detail));
            }
            else
            {
                name.TextAlignment = TextAlignment.Center;
                name.Margin = new Thickness(0, 5, 0, 0);
                DockPanel.SetDock(name, Dock.Bottom);
                body.Children.Add(name);
                body.Children.Add(picture);
            }
            var contents = new Grid();
            contents.Children.Add(body);
            var tick = Ui.Text("✓", 11, Brushes.White, true);
            tick.HorizontalAlignment = HorizontalAlignment.Center;
            var badge = new Border
            {
                Child = tick,
                Background = Ui.Red,
                CornerRadius = new CornerRadius(10),
                BorderBrush = Brushes.White,
                BorderThickness = new Thickness(1),
                HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Top,
                Width = 19,
                Height = 19,
                Margin = new Thickness(0, -3, -3, 0)
            };
            contents.Children.Add(badge);
            badges.Add(badge);
            if (item.Pinned)
            {
                var pin = Ui.Text("★", 13, Ui.Red);
                pin.HorizontalAlignment = HorizontalAlignment.Left;
                pin.VerticalAlignment = VerticalAlignment.Top;
                contents.Children.Add(pin);
            }
            var tile = new Border
            {
                Background = Brushes.White,
                Child = contents,
                Padding = new Thickness(small ? 5 : 7),
                Margin = new Thickness(4),
                BorderThickness = new Thickness(1.5),
                CornerRadius = new CornerRadius(12),
                ToolTip = item.Name + (item.Group.Length == 0 ? "" : "\n资料组 · " + item.Group) +
                    (item.Pinned ? "\n已固定" : "") + "\n双击打开 · 空格预览"
            };
            cards.Add(tile);
            tiles.Children.Add(tile);
        }

        private void Fit()
        {
            var width = scroll.ViewportWidth;
            if (width <= 0 || double.IsNaN(width)) return;
            columns = listMode ? 1 : Math.Max(1, (int)(width / (small ? 88 : 119)));
            tiles.ItemWidth = Math.Max(1, Math.Floor(width / columns * 10) / 10 - .1);
            tiles.ItemHeight = listMode ? 69 : small ? 98 : 130;
            tiles.MinHeight = Math.Max(0, scroll.ViewportHeight - 1);
        }

        private void MarkSelection()
        {
            for (var n = 0; n < rows.Count; n++)
            {
                var chosen = selected.Contains(rows[n].Id);
                cards[n].BorderBrush = chosen ? Ui.Red : Ui.Brush("#EBE2E3");
                cards[n].Background = chosen ? Ui.Pale : Brushes.White;
                badges[n].Visibility = chosen ? Visibility.Visible : Visibility.Hidden;
            }
            todo.IsEnabled = codex.IsEnabled = organize.IsEnabled = selected.Count > 0;
            count.Text = (selected.Count > 0 ? $"已选 {selected.Count} 件" : $"共 {rows.Count} 件")
                + (small ? "" : "    ·    拖动空白处框选，空格预览");
        }

        private void RevealSelection()
        {
            var n = rows.FindIndex(i => i.Id == lead);
            if (n < 0) n = rows.FindIndex(i => selected.Contains(i.Id));
            if (n >= 0) cards[n].BringIntoView();
        }

        private Rect Box(int n) => new(cards[n].TranslatePoint(new Point(0, 0), tiles), cards[n].RenderSize);
        private int Hit(Point p)
        {
            for (int n = 0; n < rows.Count; n++) if (Box(n).Contains(p)) return n;
            return -1;
        }

        private void Pick(int n, ModifierKeys flags)
        {
            var id = rows[n].Id;
            var start = rows.FindIndex(i => i.Id == anchor);
            if (flags.HasFlag(ModifierKeys.Shift) && start >= 0)
                selected = rows.Skip(Math.Min(n, start)).Take(Math.Abs(n - start) + 1).Select(i => i.Id).ToHashSet();
            else
            {
                anchor = id;
                if (flags.HasFlag(ModifierKeys.Control))
                {
                    if (!selected.Add(id)) selected.Remove(id);
                }
                else selected = [id];
            }
            lead = id;
            MarkSelection();
        }

        private void Press(object sender, MouseButtonEventArgs e)
        {
            Focus();
            var p = e.GetPosition(tiles);
            press = Hit(p);
            singleOnRelease = false;
            if (press >= 0)
            {
                if (e.ClickCount == 2)
                {
                    Open(rows[press].Id);
                    e.Handled = true;
                    return;
                }
                singleOnRelease = Keyboard.Modifiers == ModifierKeys.None && selected.Contains(rows[press].Id);
                if (!singleOnRelease) Pick(press, Keyboard.Modifiers);
            }
            else
            {
                existing = Keyboard.Modifiers.HasFlag(ModifierKeys.Control) ? [.. selected] : [];
                selected = [.. existing];
                MarkSelection();
            }
            origin = p;
            tiles.CaptureMouse();
            e.Handled = true;
        }

        private void MovePointer(object sender, MouseEventArgs e)
        {
            if (origin is not Point start || e.LeftButton != MouseButtonState.Pressed) return;
            var p = e.GetPosition(tiles);
            if (press >= 0)
            {
                if (Math.Abs(p.X - start.X) < SystemParameters.MinimumHorizontalDragDistance &&
                    Math.Abs(p.Y - start.Y) < SystemParameters.MinimumVerticalDragDistance) return;
                EndPress();
                if (selected.Count == 0) return;
                Guard(() =>
                {
                    var data = Outgoing(Data, Picked);
                    dragging = Ids;
                    try { DragDrop.DoDragDrop(tiles, data, DragDropEffects.Copy); }
                    finally { dragging = null; ClearDrag(); }
                });
                return;
            }
            AutoScroll(e.GetPosition(scroll));
            var rect = new Rect(start, p);
            selected = [.. existing];
            for (int n = 0; n < cards.Count; n++) if (rect.IntersectsWith(Box(n))) selected.Add(rows[n].Id);
            MarkSelection();
            ShowMarker(rect);
            e.Handled = true;
        }

        private void Release(object sender, MouseButtonEventArgs e)
        {
            if (origin != null && singleOnRelease && press >= 0 && press < rows.Count) Pick(press, ModifierKeys.None);
            EndPress();
        }

        private void EndPress()
        {
            origin = null;
            marker.Visibility = Visibility.Hidden;
            if (tiles.IsMouseCaptured) tiles.ReleaseMouseCapture();
        }

        private void ShowMarker(Rect rect)
        {
            var start = tiles.TranslatePoint(rect.TopLeft, overlay);
            Canvas.SetLeft(marker, start.X);
            Canvas.SetTop(marker, start.Y);
            marker.Width = rect.Width;
            marker.Height = rect.Height;
            marker.Visibility = Visibility.Visible;
        }

        private void AutoScroll(Point p)
        {
            if (p.Y < 12) scroll.ScrollToVerticalOffset(scroll.VerticalOffset - 12);
            else if (p.Y > scroll.ViewportHeight - 12) scroll.ScrollToVerticalOffset(scroll.VerticalOffset + 12);
        }

        private void DragOverBoard(object sender, DragEventArgs e)
        {
            e.Effects = e.AllowedEffects & DragDropEffects.Copy;
            e.Handled = true;
            if (dragging == null) { surface.BorderBrush = Ui.Red; return; }
            AutoScroll(e.GetPosition(scroll));
            var point = e.GetPosition(tiles);
            insertion = rows.Count;
            for (int i = 0; i < rows.Count; i++)
            {
                var b = Box(i);
                if (point.Y < b.Top || point.Y <= b.Bottom && (listMode ? point.Y < b.Top + b.Height / 2 : point.X < b.Left + b.Width / 2))
                { insertion = i; break; }
            }
            if (rows.Count == 0) return;
            var box = Box(Math.Min(insertion, rows.Count - 1));
            ShowMarker(listMode ? new Rect(box.Left, (insertion == rows.Count ? box.Bottom + 2 : box.Top - 4), box.Width, 2)
                : new Rect(insertion == rows.Count ? box.Right + 2 : box.Left - 4, box.Top, 2, box.Height));
        }

        private void Deposit(object sender, DragEventArgs e)
        {
            e.Effects = e.AllowedEffects & DragDropEffects.Copy;
            e.Handled = true;
            if (e.Effects == DragDropEffects.None) return;
            if (dragging != null)
            {
                var ids = dragging.ToHashSet();
                var next = rows.Skip(Math.Max(0, insertion)).FirstOrDefault(i => !ids.Contains(i.Id));
                selected = ids;
                Change(() => Data.Reorder(ids, next?.Id));
            }
            else Cargo.Drop(e.Data);
            ClearDrag();
        }

        private void ClearDrag()
        {
            insertion = -1;
            marker.Visibility = Visibility.Hidden;
            surface.BorderBrush = Ui.Brush("#F2D4D7");
        }
    }
}
