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
                list.Children.Add(Line(LabelDay(bucket.Key), true, bucket.Key == DateTime.Today ? Ui.Red : Ui.Muted));
                foreach (var (entry, when) in bucket) list.Children.Add(EventRow(entry, when, true));
            }
        }
        Group(rows.Where(x => x.When.Date >= DateTime.Today));
        var past = rows.Where(x => x.When.Date < DateTime.Today).OrderByDescending(x => x.When.Date).ToList();
        if (past.Count > 0)
        {
            list.Children.Add(Small($"过去的日程  {past.Count}", () => { showPast = !showPast; refreshTasks?.Invoke(); }));
            if (showPast || searches[1].Length > 0) Group(past);
        }
        if (rows.Count == 0) list.Children.Add(Label("暂无匹配日程"));
        list.Children.Add(Small("打开今日日历", () => GoDay(DateTime.Today)));
    }
    private static void EditWish(Wish w)
    {
        var dialog = Dialog("编辑想做的事", 435, 315);
        var title = Ui.Input(w.Title);
        var detail = Ui.Input(w.Memo);
        detail.VerticalContentAlignment = VerticalAlignment.Top;
        detail.TextWrapping = TextWrapping.Wrap;
        detail.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        detail.AcceptsReturn = true;
        var done = Ui.Btn("保存", () =>
        {
            if (!string.IsNullOrWhiteSpace(title.Text)) w.Title = title.Text.Trim();
            w.Memo = detail.Text.Trim();
            CommitTasks();
            dialog.Close();
        }, true);
        var panel = Dock(detail, top: Ui.Col(title, Label("备注")), bottom: done);
        panel.Margin = new Thickness(16);
        dialog.Content = panel;
        dialog.ShowDialog();
    }
    private static bool Matching(Wish w) => Matches(w.Title, searches[2]) || Matches(w.Memo, searches[2]);
    private static FrameworkElement WishRow(Wish w)
    {
        var grab = Label("⠿");
        grab.Cursor = Cursors.SizeNS;
        Drag(grab, "Darling.Wish", w.Id);
        var heart = Small(w.Done ? "♥" : "♡", () => { w.Done = !w.Done; CommitTasks(); },
            w.Done ? "恢复" : "如愿了", w.Done);
        heart.FontSize = 18;
        var body = Ui.Col(Line(w.Title, true));
        if (w.Memo.Length > 0) body.Children.Add(Line(w.Memo.ReplaceLineEndings(" "), false, Ui.Muted, 12));
        var row = Ui.Card(Dock(body, left: Ui.Row(grab, heart), right: Ui.Row(
            Small("编辑", () => EditWish(w)), Small("×", () =>
            {
                int index = book.Wishes.IndexOf(w);
                book.Wishes.Remove(w);
                Remember("已删除想做的事", () =>
                {
                    book.Wishes.Insert(Math.Min(index, book.Wishes.Count), w);
                    if (w.Done) showFulfilled = true;
                });
                CommitTasks();
            }, "删除"))), 6);
        row.AllowDrop = true;
        row.Drop += (_, args) =>
        {
            if (args.Data.GetData("Darling.Wish") is Guid id && book.Wishes.FirstOrDefault(s => s.Id == id) is Wish moved &&
                Reorder(book.Wishes, moved, w, s => Matching(s) && s.Done == w.Done)) CommitTasks();
        };
        return row;
    }
    private static void DrawItems<T>(StackPanel list, List<T> rows, Func<T, bool> done, Func<T, FrameworkElement> render,
        string completed, bool show, Action toggle) where T : Row
    {
        foreach (var item in rows.Where(t => !done(t))) list.Children.Add(render(item));
        var finished = rows.Where(done).ToList();
        if (finished.Count > 0)
        {
            list.Children.Add(Small((show ? "▾  " : "▸  ") + completed + $"    {finished.Count}",
                () => { toggle(); refreshTasks?.Invoke(); }));
            if (show) foreach (var item in finished) list.Children.Add(render(item));
        }
        if (rows.Count == 0) list.Children.Add(Label("暂无匹配内容"));
    }
    public static FrameworkElement Todos()
    {
        var nav = Ui.Row();
        var list = Ui.Col();
        var filters = Choice(["全部", "今天", "重要", "已安排", "已完成"], filter, 98);
        var search = Ui.Input(searches[section], 178);
        var add = Ui.Input(section == 0 ? draft : wishDraft);
        var memo = Ui.Input(wishMemo);
        var progress = Line("", false, Ui.Muted, 13);
        var undo = Small("撤销", UndoTask);
        var footer = Line("", false, Ui.Muted, 12);
        var attached = Small("", () => { draftCargo.Clear(); refreshTasks?.Invoke(); }, "移除草稿中的资料");
        void Refresh()
        {
            list.Children.Clear();
            attached.Content = $"资料 {draftCargo.Count} 项  ×";
            attached.Visibility = draftCargo.Count > 0 && section == 0 ? Visibility.Visible : Visibility.Collapsed;
            if (section == 0)
            {
                progress.Text = $"已完成  {book.Tasks.Count(t => t.Checked)} / {book.Tasks.Count}";
                DrawItems(list, book.Tasks.Where(Visible).ToList(), t => t.Checked, TaskRow, "已完成",
                    showFinished || filter == 4, () => showFinished = !showFinished);
            }
            else if (section == 1)
            {
                progress.Text = "按日期分组";
                RenderAgenda(list);
            }
            else
            {
                progress.Text = $"如愿了  {book.Wishes.Count(w => w.Done)} / {book.Wishes.Count}";
                DrawItems(list, book.Wishes.Where(Matching).ToList(), w => w.Done, WishRow, "如愿了",
                    showFulfilled || searches[2].Length > 0, () => showFulfilled = !showFulfilled);
            }
            undo.Visibility = undoTask != null ? Visibility.Visible : Visibility.Collapsed;
            footer.Text = undoTask != null ? undoLabel : section switch
            {
                0 => "拖动手柄排序    ·    Ctrl + N  新建    ·    Ctrl + Enter  完成    ·    Ctrl + ↑ ↓  排序",
                1 => "与日历双向同步，重复日程仅显示今天或下一次。",
                _ => "点爱心收进「如愿了」。想法不计入待办，也不会触发提醒。"
            };
        }
        void Submit()
        {
            if (string.IsNullOrWhiteSpace(add.Text)) return;
            if (section == 2)
            {
                book.Wishes.Insert(0, new Wish { Title = add.Text.Trim(), Memo = memo.Text.Trim() });
                memo.Clear();
                CommitTasks();
            }
            else
            {
                var items = add.Text.Split(['\r', '\n'], StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)
                    .Select(s => new Item { Title = s, Star = filter == 2, Cargo = new(draftCargo) }).ToList();
                draftCargo.Clear();
                Insert(items);
                filters.SelectedIndex = filter;
            }
            add.Clear();
            search.Clear();
            add.Focus();
        }
        foreach (string label in new[] { "待办", "日历日程", "想做的事" })
        {
            int index = nav.Children.Count;
            nav.Children.Add(Small(label, () => { section = index; Hub.Go("待办清单"); }, primary: section == index));
        }
        filters.SelectionChanged += (_, _) => { filter = filters.SelectedIndex; Refresh(); };
        search.TextChanged += (_, _) => { searches[section] = search.Text; Refresh(); };
        add.TextChanged += (_, _) => { if (section == 0) draft = add.Text; else if (section == 2) wishDraft = add.Text; };
        memo.TextChanged += (_, _) => wishMemo = memo.Text;
        add.MaxLines = 3;
        add.TextWrapping = TextWrapping.Wrap;
        add.AcceptsReturn = section == 0;
        add.PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Enter && Keyboard.Modifiers == ModifierKeys.None) { e.Handled = true; Submit(); }
        };
        if (section == 0) DropCargo(add, draftCargo, Refresh);
        filters.Visibility = section == 0 ? Visibility.Visible : Visibility.Collapsed;
        var controls = Ui.Col(Dock(progress, left: filters, right: Ui.Row(Label("搜索"), search)));
        if (section != 1)
        {
            controls.Children.Add(Dock(add, left: Label(section == 0 ? "新待办" : "小心愿"),
                right: Ui.Row(attached, Ui.Btn("＋ 添加", Submit, true))));
            if (section == 2) controls.Children.Add(Dock(memo, left: Label("备注    ")));
        }
        var scroll = Ui.Scroll(list);
        var page = Page("待办清单", nav, Dock(scroll, top: controls), Dock(footer, right: undo));
        page.PreviewKeyDown += (_, e) =>
        {
            if (Keyboard.Modifiers != ModifierKeys.Control) return;
            if (e.Key == Key.F) { search.Focus(); search.SelectAll(); }
            else if (e.Key == Key.N && section != 1) add.Focus();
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
