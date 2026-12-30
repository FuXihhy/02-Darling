using System.Windows.Input;

namespace Darling;

internal static partial class Planner
{
    private static void RenderAgenda(StackPanel list)
    {
        var rows = book.Events.Select(e => (Entry: e, When: e.Next(DateTime.Today)))
            .Where(x => Matches(x.Entry.Title, searches[1]) || Matches(LabelDay(x.When), searches[1]) ||
                Matches(x.When.ToString("yyyy-MM-dd"), searches[1]))
            .OrderBy(x => x.When.Date).ThenByDescending(x => x.Entry.AllDay).ThenBy(x => x.When).ToList();
        void Group(IEnumerable<(Entry Entry, DateTime When)> events)
        {
            foreach (var bucket in events.GroupBy(x => x.When.Date))
            {
                list.Children.Add(Space(Dock(Rule(), left: Space(Caption(LabelDay(bucket.Key), 12, bucket.Key == DateTime.Today ? Accent : Secondary, true), 0, 0, 10)), 0, 6, 5, 8));
                foreach (var (entry, when) in bucket) list.Children.Add(EventRow(entry, when, true));
            }
        }
        Group(rows.Where(x => x.When.Date >= DateTime.Today));
        var past = rows.Where(x => x.When.Date < DateTime.Today).OrderByDescending(x => x.When.Date).ToList();
        if (past.Count > 0)
        {
            if (searches[1].Length == 0) list.Children.Add(Disclosure($"过去的日程  {past.Count}", showPast, () => { showPast = !showPast; refreshTasks?.Invoke(); }));
            if (showPast || searches[1].Length > 0) Group(past);
        }
        if (rows.Count == 0)
        {
            if (searches[1].Length > 0) list.Children.Add(Empty(Icon("search", 28, Accent), "没有找到匹配的日程", "", 206));
            else
            {
                var blank = Ui.Col(Icon("calendar", 28, Accent), Space(Caption("日历里还没有安排", 13, BodyInk, true), 0, 10),
                    Space(ActionText("打开今日日历", () => GoDay(DateTime.Today)), 0, 8));
                blank.HorizontalAlignment = HorizontalAlignment.Center;
                list.Children.Add(Space(blank, 0, 60));
            }
        }
    }
    private static bool Matching(Wish w) => Matches(w.Title, searches[2]) || Matches(w.Memo, searches[2]);
    private static FrameworkElement Disclosure(string label, bool shown, Action toggle)
    {
        var caption = Ui.Row(Icon(shown ? "down" : "right", 11), Space(Caption(label, 12, Secondary, true), 7, 0, 9));
        var button = Plain(Dock(Rule(), left: caption), toggle, label, 9, 9);
        button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        return Space(button, 0, 8, 4);
    }
    private static FrameworkElement WishRow(Wish w)
    {
        var host = new Border { Background = Brushes.Transparent, Margin = new Thickness(6, 3, 4, 3) };
        void Remove()
        {
            int index = book.Wishes.IndexOf(w);
            book.Wishes.Remove(w);
            Remember("已移除", () =>
            {
                book.Wishes.Insert(Math.Min(index, book.Wishes.Count), w);
                if (w.Done) showFulfilled = true;
            });
            CommitTasks();
        }
        void Mark() { w.Done = !w.Done; CommitTasks(); }
        void EditWish()
        {
            var title = Ui.Input(w.Title);
            var memo = Ui.Input(w.Memo);
            void Finish()
            {
                if (!string.IsNullOrWhiteSpace(title.Text)) w.Title = title.Text.Trim();
                w.Memo = memo.Text.Trim();
                CommitTasks();
            }
            var text = Field(memo, "加备注", 12, Secondary);
            memo.AcceptsReturn = true;
            memo.TextWrapping = TextWrapping.Wrap;
            memo.MaxLines = 4;
            memo.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
            var editor = Ui.Col(Field(title, "想做的事", 15), Space(Rule(), 0, 7, 0, 7), text,
                Dock(new Border(), right: Ui.Row(ActionText("取消", () => refreshTasks?.Invoke(), Secondary),
                    Space(ActionText("完成", Finish, Accent), 9))));
            editor.PreviewKeyDown += (_, args) =>
            {
                if (args.Key == Key.Escape) { args.Handled = true; refreshTasks?.Invoke(); }
                if (args.Key == Key.Enter && (title.IsFocused || Keyboard.Modifiers == ModifierKeys.Control))
                { args.Handled = true; Finish(); }
            };
            host.Child = Tile(editor, Ui.Tone("#FCF4F3", "#302328"), 11, new Thickness(13, 9, 13, 7));
            title.Focus();
        }
        var body = Ui.Col(Caption(w.Title, 15, w.Done ? Secondary : BodyInk, true));
        if (w.Memo.Length > 0) body.Children.Add(Space(Caption(w.Memo.ReplaceLineEndings(" "), 12, Secondary), 0, 4));
        var open = Plain(body, EditWish, "编辑想法和备注", 8, 8);
        open.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        var heart = Symbol(w.Done ? "heart.fill" : "heart", Mark, w.Done ? "放回想做的事" : "已经如愿了", w.Done ? Accent : Secondary);
        var more = Symbol("more", () => { }, "更多", Accent);
        Menu(host, Option("编辑想法和备注", EditWish), Option(w.Done ? "放回想做的事" : "如愿了", Mark), Option("移除", Remove));
        more.Click += (_, _) =>
        {
            host.ContextMenu.PlacementTarget = more;
            host.ContextMenu.Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom;
            host.ContextMenu.IsOpen = true;
        };
        host.Child = Dock(open, left: Handle("Darling.Wish", w.Id), right: Ui.Row(heart, more), bottom: Rule(28));
        host.MinHeight = 48;
        host.AllowDrop = true;
        host.Drop += (_, args) =>
        {
            if (args.Data.GetData("Darling.Wish") is Guid id && book.Wishes.FirstOrDefault(s => s.Id == id) is Wish moved)
                MoveWish(moved, w);
        };
        return host;
    }
    private static void MoveWish(Wish moved, Wish target)
    {
        var before = book.Wishes.ToList();
        if (!Reorder(book.Wishes, moved, target, s => Matching(s) && s.Done == target.Done)) return;
        var after = book.Wishes.ToList();
        Remember("已调整顺序", () =>
        {
            if (after.SequenceEqual(book.Wishes))
            {
                book.Wishes.Clear();
                book.Wishes.AddRange(before);
            }
        });
        CommitTasks();
    }
    private static void DrawItems<T>(StackPanel list, List<T> rows, Func<T, bool> done, Func<T, FrameworkElement> render,
        string completed, bool show, Action toggle) where T : Row
    {
        foreach (var item in rows.Where(t => !done(t))) list.Children.Add(render(item));
        var finished = rows.Where(done).ToList();
        if (finished.Count > 0)
        {
            list.Children.Add(Disclosure(completed + $"  {finished.Count}", show, () => { toggle(); refreshTasks?.Invoke(); }));
            if (show) foreach (var item in finished) list.Children.Add(render(item));
        }
        if (rows.Count > 0) return;
        bool query = searches[section].Trim().Length > 0;
        list.Children.Add(section == 2 ?
            Empty(Icon(query ? "search" : "heart", 30, Accent), query ? "没找到这个想法" : "有点想做，就先记在这里",
                query ? "也可以搜备注里的字。" : "想吃的小面，想去的北海道，都不用先选日子。", 168) :
            query || filter != 0 ? Empty(Icon("search", 28, Accent), "暂无匹配待办", "换个关键词或筛选条件试试。", 170) :
            Empty(Wings(75), "先写下第一件事吧", "可以只写标题，时间和资料以后再加。", 170));
    }
    private static FrameworkElement Progress(int count, int total)
    {
        var circle = new Grid { Height = 16, Width = 16 };
        circle.Children.Add(new System.Windows.Shapes.Ellipse { Stroke = Ui.Tone("#F3D4D6", "#66323A"), StrokeThickness = 2.5 });
        if (total > 0 && count > 0)
        {
            var angle = Math.PI * 2 * Math.Min(.99999, (double)count / total);
            var path = new StreamGeometry();
            using (var ctx = path.Open())
            {
                ctx.BeginFigure(new Point(8, 1.25), false, false);
                ctx.ArcTo(new Point(8 + Math.Sin(angle) * 6.75, 8 - Math.Cos(angle) * 6.75), new Size(6.75, 6.75),
                    0, angle > Math.PI, SweepDirection.Clockwise, true, false);
            }
            circle.Children.Add(new System.Windows.Shapes.Path
            {
                Data = path,
                Stroke = Accent,
                StrokeThickness = 2.5,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round
            });
        }
        var badge = Tile(Ui.Row(circle, Space(Caption($"{count} / {total}", 12, Accent, true), 5)), Rose, 13, new Thickness(8, 0, 10, 0));
        badge.Height = 25;
        return badge;
    }
    private static bool showMemo;
    public static FrameworkElement Todos()
    {
        var nav = Ui.Row();
        foreach (var (label, image) in new[] { ("待办", "list"), ("日历日程", "calendar"), ("想做的事", "heart") })
        {
            int index = nav.Children.Count;
            var chosen = index == section;
            var color = chosen ? Accent : Secondary;
            var text = Ui.Row(Icon(image, 15, color), Space(Caption(label, 13.5, color, chosen), 7));
            var tab = Tile(new Border { Height = 2 }, chosen ? Accent : Brushes.Transparent, 1);
            nav.Children.Add(Space(Plain(Ui.Col(Space(text, 4, 0, 4, 8), tab),
                () => { section = index; Hub.Go("待办清单"); }, label), 0, 0, 23));
        }
        var list = Ui.Col();
        var filters = Ui.Row();
        var search = Ui.Input(searches[section]);
        var add = Ui.Input(section == 0 ? draft : wishDraft);
        var memo = Ui.Input(wishMemo);
        var progress = new Border { VerticalAlignment = VerticalAlignment.Center };
        var undo = ActionText("撤销", UndoTask, Accent, 10.5);
        var footer = Caption("", 10.5, Secondary);
        var attached = ActionText("", () => { draftCargo.Clear(); refreshTasks?.Invoke(); }, Accent);
        Button memoButton = null!;
        StackPanel memoRow = null!;
        var submit = Symbol("return", Submit, "＋ 添加", Accent, 15, 23);
        submit.Width = 27;
        memoButton = Plain(new Border(), () => { showMemo = !showMemo; SyncMemo(); if (showMemo) memo.Focus(); else add.Focus(); }, "添加备注");
        memoRow = Space(Ui.Col(Space(Rule(), 0, 6, 0, 7), Field(memo, "比如那家店在哪，或想和谁一起去", 12, Secondary)), 27, 0, 0, 3);
        memo.AcceptsReturn = true;
        memo.TextWrapping = TextWrapping.Wrap;
        memo.MaxLines = 4;
        memo.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        void SyncMemo()
        {
            memoRow.Visibility = showMemo ? Visibility.Visible : Visibility.Collapsed;
            var color = showMemo || memo.Text.Length > 0 ? Accent : Secondary;
            memoButton.Content = Ui.Row(Icon("text", 13, color), Space(Caption(showMemo ? "收起备注" : memo.Text.Length > 0 ? "有备注" : "加备注", 12, color), 4, 0, 10));
        }
        void Ready()
        {
            bool yes = !string.IsNullOrWhiteSpace(add.Text);
            submit.Content = Icon("return", 15, yes ? Brushes.White : Accent);
            submit.IsEnabled = yes;
            submit.Background = yes ? AccentFill : Ui.Tone("#F8E0E2", "#512D33");
        }
        void Refresh()
        {
            list.Children.Clear();
            attached.Content = Caption($"资料 {draftCargo.Count} 项  ×", 12, Accent);
            attached.Visibility = draftCargo.Count > 0 && section == 0 ? Visibility.Visible : Visibility.Collapsed;
            if (section == 0)
            {
                filters.Children.Clear();
                foreach (string name in new[] { "全部", "今天", "重要", "已安排", "已完成" })
                {
                    int i = filters.Children.Count;
                    bool on = i == filter;
                    var pill = Tile(Caption(name, 12.5, on ? Accent : Secondary, on), on ? Rose : Brushes.Transparent, 15, new Thickness(13, 0, 13, 0));
                    pill.Height = 29;
                    filters.Children.Add(Space(Plain(pill, () => { filter = i; Refresh(); }, name), 0, 0, 4));
                }
                progress.Child = Progress(book.Tasks.Count(t => t.Checked), book.Tasks.Count);
                DrawItems(list, book.Tasks.Where(Visible).ToList(), t => t.Checked, TaskRow, "已完成",
                    showFinished || filter == 4 || searches[0].Length > 0, () => showFinished = !showFinished);
            }
            else if (section == 1) RenderAgenda(list);
            else DrawItems(list, book.Wishes.Where(Matching).ToList(), w => w.Done, WishRow, "如愿了",
                showFulfilled || searches[2].Length > 0, () => showFulfilled = !showFulfilled);
            undo.Visibility = undoTask != null ? Visibility.Visible : Visibility.Collapsed;
            footer.Text = undoTask != null ? undoLabel : "C O D E  ·  0 0 2";
        }
        void Submit()
        {
            if (string.IsNullOrWhiteSpace(add.Text)) return;
            if (section == 2)
            {
                book.Wishes.Insert(0, new Wish { Title = add.Text.Trim(), Memo = memo.Text.Trim() });
                memo.Clear();
                showMemo = false; SyncMemo();
                CommitTasks();
            }
            else
            {
                var items = add.Text.Split(['\r', '\n'], StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)
                    .Select(s => new Item { Title = s, Star = filter == 2, Cargo = new(draftCargo) }).ToList();
                draftCargo.Clear();
                Insert(items);

            }
            add.Clear();
            search.Clear();
            add.Focus();
        }
        search.TextChanged += (_, _) => { searches[section] = search.Text; Refresh(); };
        add.TextChanged += (_, _) => { if (section == 0) draft = add.Text; else if (section == 2) wishDraft = add.Text; Ready(); };
        memo.TextChanged += (_, _) => wishMemo = memo.Text;
        add.MaxLines = 3;
        add.TextWrapping = TextWrapping.Wrap;
        add.AcceptsReturn = section == 0;
        add.PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Enter && Keyboard.Modifiers == ModifierKeys.None) { e.Handled = true; Submit(); }
        };
        var controls = Ui.Col(nav, Space(Rule(), 0, -1, 0, 14));
        if (section == 0)
        {
            var direction = Caption("拖动左侧手柄排序", 10, MidGrey);
            direction.HorizontalAlignment = HorizontalAlignment.Right;
            controls.Children.Add(Space(Dock(direction, left: filters), 0, 0, 0, 14));
        }
        if (section != 1)
        {
            var entry = Dock(Field(add, section == 0 ? "添加待办，按回车继续" : "有什么想做的？", 14),
                left: Space(Icon(section == 2 ? "heart" : "plus", 16, Accent), 0, 0, 10), right: Ui.Row(attached, memoButton, submit));
            entry.MinHeight = 25;
            memoButton.Visibility = section == 2 ? Visibility.Visible : Visibility.Collapsed;
            SyncMemo();
            Ready();
            var capture = Tile(section == 2 ? Ui.Col(entry, memoRow) : entry, Ui.Tone("#FCF4F3", "#302328"), 12, new Thickness(14, 10, 14, 10));
            capture.BorderThickness = new Thickness(1);
            capture.BorderBrush = Ui.Tone("#F7DEDF", "#552D34");
            capture.IsKeyboardFocusWithinChanged += (_, _) => capture.BorderBrush = capture.IsKeyboardFocusWithin ? Ui.Tone("#E9AFB5", "#8B404C") : Ui.Tone("#F7DEDF", "#552D34");
            if (section == 0) DropCargo(capture, draftCargo, Refresh);
            controls.Children.Add(Space(capture, 0, 0, 0, 11));
        }
        var scroll = Ui.Scroll(list);
        var hints = Caption(section switch
        {
            0 => "Ctrl N  新建      Ctrl ↵  完成      Ctrl ↑ ↓  排序",
            1 => "与日历同步，重复日程只显示今天或下一次。",
            _ => "点开写备注     Ctrl N  新想法"
        }, 10.5, Secondary);
        var status = Dock(hints, left: section == 1 ? null : Ui.Row(Wings(), Space(footer, 8, 0, 5), undo),
            right: section == 1 ? Space(Plain(Ui.Row(Icon("calendar", 13, Accent), Space(Caption("打开日历", 12, Accent), 5)), () => GoDay(DateTime.Today), "打开日历"), 8) : null);
        hints.HorizontalAlignment = section == 1 ? HorizontalAlignment.Left : HorizontalAlignment.Right;
        status.Height = 19;
        var find = Search(search, new[] { "搜索待办", "搜索日程", "搜索想法" }[section]);
        var page = Page("待办清单", find, Dock(scroll, top: controls), Space(status, 0, 9), progress);
        page.PreviewKeyDown += (_, e) =>
        {
            if (Keyboard.Modifiers != ModifierKeys.Control) return;
            if (e.Key == Key.F) { search.Focus(); search.SelectAll(); }
            else if (e.Key == Key.N && section != 1) add.Focus();
            else if (e.Key == Key.Enter && section == 2 && (add.IsFocused || memo.IsFocused)) Submit();
            else if (e.Key == Key.Z && Keyboard.FocusedElement is not TextBox && undoTask != null) UndoTask();
            else if (section == 0 && activeTask is Item selected && book.Tasks.Contains(selected) && Visible(selected))
            {
                if (e.Key == Key.Enter) ToggleItem(selected);
                else if (e.Key is Key.Up or Key.Down) Nudge(selected, e.Key == Key.Up ? -1 : 1);
                else if (e.Key == Key.Right) Indent(selected);
                else return;
            }
            else return;
            e.Handled = true;
        };
        page.Loaded += (_, _) => { if (section != 1) add.Focus(); };
        refreshTasks = Refresh;
        page.Unloaded += (_, _) => { if (refreshTasks == Refresh) refreshTasks = null; };
        Refresh();
        return page;
    }
}
