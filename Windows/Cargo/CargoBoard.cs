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
        private readonly TextBox search = Ui.Input();
        private readonly Button group, list, organize;
        private readonly TextBlock count;
        private readonly Image spinner = Spinner();
        private readonly Border surface = new();
        private readonly WrapPanel tiles = new() { Background = Brushes.Transparent };
        private readonly List<Border> cards = [];
        private readonly List<Border> badges = [];
        private readonly ScrollViewer scroll;
        private readonly StackPanel empty;
        private readonly Canvas overlay = new() { IsHitTestVisible = false, ClipToBounds = true };
        private readonly Rectangle marker = new()
        {
            Stroke = Accent,
            Fill = Ui.Tone("#21C7354C", "#21FF7A8A"),
            RadiusX = 3,
            RadiusY = 3,
            Visibility = Visibility.Hidden
        };
        private readonly Border toast = new()
        {
            Background = Ui.Tone("#F5F2F2F2", "#F53B3A3B"),
            BorderBrush = Ui.Tone("#2EC63349", "#2EFF7A8A"),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(10),
            Padding = new Thickness(11, 6, 11, 6),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Bottom,
            Margin = new Thickness(10),
            Visibility = Visibility.Collapsed,
            IsHitTestVisible = false
        };
        private int notification;
        private bool highlight;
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

        public Board(bool compact, IEnumerable<Guid> focus)
        {
            small = compact;
            selected = focus.ToHashSet();
            Focusable = true;
            Background = Brushes.Transparent;
            Margin = new Thickness(small ? 12 : 23); // The mini window contributes its own 1 pt border.
            var layout = new DockPanel();
            Children.Add(layout);
            clearSearch = IconButton("xmark", "清除搜索", () => { search.Clear(); search.Focus(); },
                16, Secondary, Brushes.Transparent, 10);
            clearGroup = IconButton("xmark", "退出当前资料组", () => { groupName = ""; Refresh(); },
                16, Secondary, Brushes.Transparent, 10);
            group = Flat("资料组", () => OpenMenu(group!, Groups()));
            list = IconButton("list", "列表显示", () => { listMode = !listMode; Refresh(); });
            var header = Header();
            DockPanel.SetDock(header, Dock.Top);
            layout.Children.Add(header);
            if (!small)
            {
                var toolbar = Toolbar();
                DockPanel.SetDock(toolbar, Dock.Top);
                layout.Children.Add(toolbar);
            }

            var footer = new DockPanel { Margin = new Thickness(0, small ? 10 : 16, 0, 0) };
            int gap = small ? 7 : 9;
            clearFilter = Ui.Link("清除筛选", ResetFilter);
            var paste = ActionButton("粘贴", "clipboard", Paste);
            paste.ToolTip = "从剪贴板添加资料 · Ctrl + V";
            initial = small ? Spaced(gap, AddItems(), paste) : Spaced(gap, clearFilter, paste);
            var todo = ActionButton(small ? "待办" : "创建待办", "checklist", MakeTodo);
            var codex = ActionButton(small ? "Codex" : "交给 Codex", "arrow.up.right", () => Handoff(Ids, ""), true);
            organize = Flat("整理", () => OpenMenu(organize!, Organize()),
                Spaced(4, Glyph("chevron.down", 10, Rose), Line("整理", small ? 12 : 13, Rose, true)));
            organize.Height = small ? 28 : 31;
            organize.Padding = new Thickness(small ? 7 : 9, 0, small ? 7 : 9, 0);
            chosen = small ? Spaced(gap, todo, organize, codex) : Spaced(gap,
                IconButton("trash", "移出暂存舱", Remove), IconButton("stack", "存为资料组", Group), todo, organize, codex);
            var commands = Ui.Row(initial, chosen);
            if (small)
            {
                var more = More();
                more.Margin = new Thickness(gap, 0, 0, 0);
                commands.Children.Add(more);
            }
            DockPanel.SetDock(commands, Dock.Right);
            footer.Children.Add(commands);
            count = Line("", small ? 12 : 13, Secondary);
            count.FontWeight = FontWeights.Medium;
            hint.Margin = new Thickness(9, 0, 0, 0);
            var information = new DockPanel();
            information.Children.Add(spinner);
            information.Children.Add(count);
            information.Children.Add(hint);
            footer.Children.Add(information);
            DockPanel.SetDock(footer, Dock.Bottom);
            layout.Children.Add(footer);

            logo = Wings(small, true);
            noMatches = Glyph("magnifyingglass", 26, Ui.Tone("#AAC63349", "#A6FF7A8A"));
            emptyTitle = Line("把资料拖到这里", small ? 14 : 17, Label, true);
            emptyHint = Line("图片、文档、链接或文字，也可按 Ctrl + V 粘贴", small ? 11 : 13, Secondary);
            emptyTitle.Margin = emptyHint.Margin = new Thickness(0, small ? 6 : 10, 0, 0);
            emptyTitle.TextAlignment = emptyHint.TextAlignment = TextAlignment.Center;
            empty = Ui.Col(logo, noMatches, emptyTitle, emptyHint);
            empty.HorizontalAlignment = HorizontalAlignment.Center;
            empty.VerticalAlignment = VerticalAlignment.Center;
            empty.IsHitTestVisible = false;
            showAll = Ui.Link("查看全部资料", ResetFilter);
            showAll.VerticalAlignment = VerticalAlignment.Bottom;
            showAll.HorizontalAlignment = HorizontalAlignment.Center;
            showAll.Margin = new Thickness(0, 0, 0, 21);

            var region = new Grid();
            var target = new Grid { Background = Brushes.Transparent };
            target.Children.Add(tiles);
            scroll = Ui.Scroll(target);
            scroll.Focusable = false;
            region.Children.Add(Hatch(small));
            region.Children.Add(empty);
            region.Children.Add(scroll);
            overlay.Children.Add(marker);
            region.Children.Add(overlay);
            region.Children.Add(showAll);
            region.Children.Add(toast);
            dropTarget = new Border
            {
                Background = Ui.Tone("#FAFAF8F9", "#FA333233"),
                CornerRadius = new CornerRadius(22),
                BorderThickness = new Thickness(1),
                BorderBrush = Ui.Tone("#30C63349", "#30FF7A8A"),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Padding = new Thickness(14, 10, 14, 10),
                IsHitTestVisible = false,
                Child = Caption("clipboard", "松开加入暂存舱", 13, Rose, 16, true)
            };
            region.Children.Add(dropTarget);
            rim.RadiusX = rim.RadiusY = small ? 13 : 17;
            region.Children.Add(rim);
            surface.CornerRadius = new CornerRadius(rim.RadiusX);
            surface.Child = region;
            layout.Children.Add(surface);
            if (small) Children.Add(ResizeHandle());
            AllowDrop = true;
            PreviewDragOver += DragOverBoard;
            PreviewDrop += Deposit;
            PreviewDragLeave += (_, _) => ClearDrag();
            target.MouseLeftButtonDown += Press;
            tiles.MouseMove += MovePointer;
            tiles.MouseLeftButtonUp += Release;
            tiles.LostMouseCapture += (_, _) => EndPress();
            target.MouseRightButtonUp += (_, e) =>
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
            var title = Ui.Text(text, 12, Ui.Tone("#4C4B4B", "#E5E4E4"));
            title.FontWeight = FontWeights.Medium;
            title.TextAlignment = TextAlignment.Center;
            title.TextTrimming = TextTrimming.CharacterEllipsis;
            title.MaxHeight = 52;
            toast.Child = title;
            toast.Visibility = highlight ? Visibility.Collapsed : Visibility.Visible;
            Ui.Later(4000, () => { if (epoch == notification) toast.Visibility = Visibility.Collapsed; });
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
            if (origin != null) EndPress();
            marker.Visibility = Visibility.Hidden;
            if (groupName.Length > 0 && Data.Entries.All(i => i.Group != groupName)) groupName = "";
            LayoutControls();
            rows = Data.Entries.Where(Match).ToList();
            selected.IntersectWith(rows.Select(i => i.Id));
            tiles.Children.Clear();
            cards.Clear();
            badges.Clear();
            foreach (var i in rows) AddCard(i);
            ShowDropState(false);
            Fit();
            MarkSelection();
            ShowProgress();
        }

        public void ShowProgress()
        {
            spinner.Visibility = Busy ? Visibility.Visible : Visibility.Collapsed;
            organize.IsEnabled = !Busy;
        }

        private void ShowDropState(bool active)
        {
            highlight = active;
            var none = rows.Count == 0;
            var filtered = Filtering;
            empty.Visibility = none ? Visibility.Visible : Visibility.Collapsed;
            logo.Visibility = filtered ? Visibility.Collapsed : Visibility.Visible;
            noMatches.Visibility = filtered ? Visibility.Visible : Visibility.Collapsed;
            showAll.Visibility = none && filtered && !active ? Visibility.Visible : Visibility.Collapsed;
            emptyTitle.Text = active ? "松开即可收好" : filtered ? "没有符合条件的资料" : "把资料拖到这里";
            emptyHint.Text = filtered ? "试试其他关键词或分类" : "图片、文档、链接或文字，也可按 Ctrl + V 粘贴";
            dropTarget.Visibility = active && !none ? Visibility.Visible : Visibility.Collapsed;
            if (active) toast.Visibility = Visibility.Collapsed;
            rim.Stroke = active ? Ui.Tone("#D9C63349", "#D9FF7A8A") : Ui.Tone("#38C63349", "#4FFF7A8A");
            rim.StrokeThickness = active ? 2 : 1;
            rim.StrokeDashArray = none ? new DoubleCollection { 5, 4 } : null;
            surface.Background = active ? Ui.Tone("#15C63349", "#15FF7A8A") : Ui.Tone("#05C63349", "#07FF7A8A");
        }

        private double Gap => listMode ? 6 : small ? 9 : 13;

        private void AddCard(Item item)
        {
            string title = item.Kind is Kind.Link or Kind.Text ? Path.GetFileNameWithoutExtension(item.Name) : item.Name;
            var name = Middle(title, listMode ? 13 : small ? 11 : 12, Label, FontWeights.Medium);
            var picture = TileImage(item, listMode, small);
            var body = new DockPanel();
            if (listMode)
            {
                picture.Width = picture.Height = 35;
                picture.Margin = new Thickness(7, 0, 12, 0);
                body.Children.Add(picture);
                var detail = Middle(item.Group.Length == 0 ? item.Label : item.Group, 11, Secondary, FontWeights.Normal);
                detail.TextAlignment = TextAlignment.Right;
                detail.Width = 90;
                detail.Margin = new Thickness(12, 0, 54, 0);
                DockPanel.SetDock(detail, Dock.Right);
                body.Children.Add(detail);
                body.Children.Add(name);
            }
            else
            {
                body.Margin = new Thickness(6);
                name.Height = small ? 17 : 20;
                name.TextAlignment = TextAlignment.Center;
                name.Margin = new Thickness(-1.5, small ? 3 : 6, -1.5, 0);
                name.RenderTransform = new TranslateTransform(0, small ? 1.8 : 1);
                DockPanel.SetDock(name, Dock.Bottom);
                body.Children.Add(name);
                body.Children.Add(picture);
            }
            var contents = new Grid();
            contents.Children.Add(body);
            var badge = new Border
            {
                Child = Glyph("checkmark", 10, Brushes.White),
                Background = DiskFill,
                CornerRadius = new CornerRadius(10),
                BorderBrush = Brushes.White,
                BorderThickness = new Thickness(1),
                HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = listMode ? VerticalAlignment.Center : VerticalAlignment.Top,
                Width = 18,
                Height = 18,
                Margin = new Thickness(0, listMode ? 0 : 4, 4, 0)
            };
            contents.Children.Add(badge);
            badges.Add(badge);
            var tile = new Border
            {
                Background = CardFill,
                Child = contents,
                Margin = new Thickness(Gap / 2),
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(listMode ? 9 : 12),
                ToolTip = item.Name + (item.Group.Length == 0 ? "" : "\n资料组 · " + item.Group) +
                    (item.Pinned ? "\n已固定" : "") + "\n双击打开 · 空格预览"
            };
            cards.Add(tile);
            tiles.Children.Add(tile);
        }

        private void Fit()
        {
            var width = scroll.ViewportWidth;
            if (width <= 0 || !double.IsFinite(width)) return;
            var gap = Gap;
            var pad = small ? 11 : 15;
            var unit = small ? 76 : 114;
            columns = listMode ? 1 : Math.Max(1, (int)((width - 2 * pad + gap) / (unit + gap)));
            var step = Math.Max(1, Math.Floor((width - 2 * pad + gap) / columns));
            var marginX = Math.Max(0, (width - step * columns) / 2 - .25);
            var marginY = pad - gap / 2;
            tiles.Margin = new Thickness(marginX, marginY, marginX, marginY);
            tiles.ItemWidth = step;
            tiles.ItemHeight = (listMode ? 47 : small ? 90 : 120) + gap;
            tiles.MinHeight = Math.Max(0, scroll.ViewportHeight - 2 * marginY - 1);
        }

        private void MarkSelection()
        {
            for (var n = 0; n < rows.Count; n++)
            {
                var active = selected.Contains(rows[n].Id);
                var card = cards[n];
                card.BorderBrush = active ? Accent : Ui.Tone("#E7E6E6", "#444444");
                card.Background = active ? Ui.Tone("#FAECEE", "#443739") : CardFill;
                card.BorderThickness = new Thickness(active ? 1.55 : .85);
                ((Grid)card.Child).Margin = new Thickness(active ? -.55 : .15);
                var badge = badges[n];
                badge.Visibility = active || rows[n].Pinned ? Visibility.Visible : Visibility.Hidden;
                if (rows[n].Pinned)
                {
                    badge.Background = active ? DiskFill : Ui.Tone("#FFFFFF", "#EDFFFFFF");
                    badge.Child = Glyph(active ? "checkmark" : "pin.fill", 10, active ? Brushes.White : PrimaryFill);
                }
            }
            bool any = selected.Count > 0;
            initial.Visibility = any ? Visibility.Collapsed : Visibility.Visible;
            chosen.Visibility = any ? Visibility.Visible : Visibility.Collapsed;
            clearFilter.Visibility = Filtering ? Visibility.Visible : Visibility.Collapsed;
            count.Text = any ? $"已选 {selected.Count} 件" : $"{rows.Count} 件";
            hint.Visibility = small || any || rows.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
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
            {
                var range = rows.Skip(Math.Min(n, start)).Take(Math.Abs(n - start) + 1).Select(i => i.Id);
                if (flags.HasFlag(ModifierKeys.Control)) selected.UnionWith(range);
                else selected = range.ToHashSet();
            }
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
                    Pick(press, ModifierKeys.None);
                    Open(rows[press].Id);
                    e.Handled = true;
                    return;
                }
                singleOnRelease = Keyboard.Modifiers == ModifierKeys.None && selected.Contains(rows[press].Id);
                if (!singleOnRelease) Pick(press, Keyboard.Modifiers);
            }
            else
            {
                StartMarquee(Keyboard.Modifiers);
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
                if (press >= rows.Count || !selected.Contains(rows[press].Id)) return;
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
            Sweep(new Rect(start, p));
            e.Handled = true;
        }

        private void StartMarquee(ModifierKeys flags)
        {
            existing = (flags & (ModifierKeys.Control | ModifierKeys.Shift)) != 0 ? [.. selected] : [];
            selected = [.. existing];
            anchor = lead = null;
            MarkSelection();
        }

        private void Sweep(Rect rect)
        {
            selected = [.. existing];
            for (int n = 0; n < cards.Count; n++) if (rect.IntersectsWith(Box(n))) selected.Add(rows[n].Id);
            MarkSelection();
            ShowMarker(rect);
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
            if (dragging == null) { if (!highlight) ShowDropState(true); return; }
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
            else { if (Filtering) ResetFilter(); Cargo.Drop(e.Data); }
            ClearDrag();
        }

        private void ClearDrag()
        {
            insertion = -1;
            marker.Visibility = Visibility.Hidden;
            if (highlight) ShowDropState(false);
        }
    }
}
