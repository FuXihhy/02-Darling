using System.Windows.Input;

namespace Darling;

internal static partial class Planner
{
    private static Action? refreshTasks;
    private static Item? activeTask;
    private static int section, filter;
    private static readonly string[] searches = ["", "", ""];
    private static string draft = "", wishDraft = "", wishMemo = "";
    private static bool showPast, showFinished = true, showFulfilled;
    private static Action? undoTask;
    private static string undoLabel = "";
    private static int undoVersion;

    public static void AddTask(IEnumerable<Guid> cargoIds)
    {
        if (blocked) { Ui.Info(error!); return; }
        foreach (Guid id in cargoIds) if (!draftCargo.Contains(id)) draftCargo.Add(id);
        section = filter = 0;
        searches[0] = "";
        Hub.Go("待办清单");
    }
    public static void AddTasks(IEnumerable<string> titles, IEnumerable<Guid> sourceIds)
    {
        if (blocked) { Ui.Info(error!); return; }
        var items = titles.Where(s => !string.IsNullOrWhiteSpace(s))
            .Select(s => new Item { Title = s.Trim(), Cargo = sourceIds.Distinct().ToList() }).ToList();
        if (items.Count == 0) return;
        Insert(items);
        Hub.Go("待办清单");
    }
    private static void Insert(List<Item> items)
    {
        book.Tasks.AddRange(items);
        activeTask = items[^1];
        section = 0;
        filter = filter == 2 && items.All(t => t.Star) ? 2 : 0;
        searches[0] = "";
        var snapshot = items.ToDictionary(t => t.Id, t => System.Text.Json.JsonSerializer.Serialize(t));
        Remember($"已添加 {items.Count} 项待办", () =>
            book.Tasks.RemoveAll(t => snapshot.TryGetValue(t.Id, out var old) &&
                old == System.Text.Json.JsonSerializer.Serialize(t)));
        CommitTasks();
    }
    private static void Remember(string text, Action? action, List<Guid>? cargo = null)
    {
        undoLabel = text;
        undoTask = action;
        undoCargo.Clear();
        if (cargo != null) undoCargo.UnionWith(cargo);
        int version = ++undoVersion;
        if (action != null && !Hub.Testing)
            Ui.Later(8000, () => { if (version == undoVersion) { Remember("", null); refreshTasks?.Invoke(); } });
    }
    private static void UndoTask()
    {
        undoTask?.Invoke();
        Remember("", null);
        CommitTasks();
    }
    private static void CommitTasks()
    {
        Save();
        refreshTasks?.Invoke();
        refreshCalendar?.Invoke();
        DrawReminders();
    }
    private static bool Visible(Item t)
    {
        string q = searches[0];
        return (filter switch
        {
            1 => t.Event?.Next(DateTime.Today).Date == DateTime.Today,
            2 => t.Star,
            3 => t.Event != null,
            4 => t.Checked,
            _ => true
        }) && (Matches(t.Title, q) || Matches(t.Detail, q) || t.Steps.Any(s => Matches(s.Title, q)));
    }
    private static bool Reorder<T>(List<T> list, T item, T other, Func<T, bool> include) where T : Row
    {
        var slots = Enumerable.Range(0, list.Count).Where(i => include(list[i])).ToList();
        var rows = slots.Select(i => list[i]).ToList();
        int dest = rows.IndexOf(other);
        if (item == other || dest == -1 || !rows.Remove(item)) return false;
        rows.Insert(dest, item);
        for (int i = 0; i < rows.Count; i++) list[slots[i]] = rows[i];
        return true;
    }
    private static void MoveTask(Item item, Item other)
    {
        var previous = book.Tasks.ToList();
        if (!Reorder(book.Tasks, item, other, t => Visible(t) && t.Checked == item.Checked)) return;
        var next = book.Tasks.ToList();
        activeTask = item;
        Remember("已调整顺序", () => { if (next.SequenceEqual(book.Tasks)) book.Tasks = previous; });
        CommitTasks();
    }
    private static void Nudge(Item t, int delta)
    {
        var rows = book.Tasks.Where(i => Visible(i) && t.Checked == i.Checked).ToList();
        int index = rows.IndexOf(t);
        if (index >= 0 && index + delta >= 0 && index + delta < rows.Count) MoveTask(t, rows[index + delta]);
    }
    private static void Indent(Item t)
    {
        int pos = book.Tasks.IndexOf(t);
        var parent = book.Tasks.Take(pos).LastOrDefault(x => Visible(x) && !x.Checked);
        if (parent == null || t.Cargo.Count > 0 || t.Steps.Count > 0 || t.EventId != null ||
            t.NoteId != null || t.Job != null || t.Detail.Length > 0 || t.Star || t.Checked)
        {
            Hub.Say("只有普通、未完成且无关联的待办可以缩进到上一项。");
            return;
        }
        var step = new Row { Id = t.Id, Title = t.Title };
        parent.Steps.Add(step);
        book.Tasks.Remove(t);
        activeTask = parent;
        Remember("已缩进为子任务", () =>
        {
            if (!book.Tasks.Contains(parent) || step.Done || step.Title != t.Title || !parent.Steps.Remove(step)) return;
            book.Tasks.Insert(Math.Min(pos, book.Tasks.Count), t);
            activeTask = t;
        });
        CommitTasks();
    }
    private static void ToggleItem(Item t)
    {
        bool done = !t.Checked;
        if (t.Event is Entry e)
        {
            var when = e.Next(DateTime.Today);
            Remember(done ? "已完成" : "已恢复", () =>
            {
                if (t.Event == e && e.At(when) == when && e.IsDone(when) == done) Toggle(e, when);
            });
            Toggle(e, when);
        }
        else
        {
            t.Done = done;
            Remember(done ? "已完成" : "已恢复", () => { if (t.EventId == null && t.Done == done) t.Done = !done; });
            CommitTasks();
            if (done) Hub.Complete(t.Title);
        }
    }
    private static void RemoveTask(Item t, bool onlyEvent)
    {
        if (!Ui.Confirm(onlyEvent ? "移除整组日程和提醒？待办及其资料将保留。" :
            "删除待办、子任务及其关联日程？暂存资料与备忘将保留。")) return;
        int index = book.Tasks.IndexOf(t);
        var e = t.Event;
        if (e != null) Detach(e);
        if (!onlyEvent) book.Tasks.Remove(t);
        if (activeTask == t && !onlyEvent) activeTask = null;
        Remember(onlyEvent ? "已取消日程和提醒" : "已删除待办", () =>
        {
            if (!onlyEvent) book.Tasks.Insert(Math.Min(index, book.Tasks.Count), t);
            if (e == null || t.EventId != null || !book.Tasks.Contains(t)) return;
            if (e.NoteId.HasValue && !book.Notes.Any(n => n.Id == e.NoteId && n.Event == null)) return;
            e.Title = t.Title;
            Attach(e, t);
        }, t.Cargo);
        CommitTasks();
    }
    private static void ScheduleTask(Item t)
    {
        var when = DefaultTime(DateTime.Today, DateTime.Now);
        if (when <= DateTime.Now) when = DateTime.Today.AddDays(1).AddHours(9);
        Edit(t.Event ?? new Entry { Title = t.Title, Task = true, Start = when }, t);
    }
    private static void DropCargo(FrameworkElement target, List<Guid> ids, Action redraw)
    {
        target.AllowDrop = true;
        target.AddHandler(DragDrop.PreviewDragOverEvent, new DragEventHandler((_, args) =>
        {
            if (!args.Data.GetDataPresent("Darling.Cargo")) return;
            args.Effects = DragDropEffects.Copy;
            args.Handled = true;
        }), true);
        target.AddHandler(DragDrop.PreviewDropEvent, new DragEventHandler((_, args) =>
        {
            if (args.Data.GetData("Darling.Cargo") is not string text) return;
            var available = Cargo.Items().Select(c => c.Id).ToHashSet();
            foreach (string piece in text.Split(','))
                if (Guid.TryParse(piece, out var id) && available.Contains(id) && !ids.Contains(id)) ids.Add(id);
            args.Handled = true;
            redraw();
        }), true);
    }
    private static void Detail(Item t)
    {
        var dialog = Dialog("待办详情", 530, 640);
        var title = Ui.Input(t.Title);
        title.IsReadOnly = t.Event?.NoteId != null;
        var detail = Ui.Input(t.Detail);
        detail.AcceptsReturn = true;
        detail.Height = 82;
        detail.TextWrapping = TextWrapping.Wrap;
        detail.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        detail.VerticalContentAlignment = VerticalAlignment.Top;
        detail.ToolTip = "备注";
        var stepInput = Ui.Input();
        var steps = Ui.Col();
        var available = Cargo.Items();
        var attached = Ui.Col();
        var note = Choice(new[] { "无关联" }.Concat(book.Notes.Select(n => Shorten(n.Title, 28))),
            book.Notes.FindIndex(n => n.Id == t.NoteId) + 1);
        note.SelectionChanged += (_, _) => { t.NoteId = note.SelectedIndex > 0 ? book.Notes[note.SelectedIndex - 1].Id : null; Changed(); };
        void Navigate(Action action) { dialog.Close(); action(); }
        void RenderSteps()
        {
            steps.Children.Clear();
            foreach (var s in t.Steps)
            {
                var text = Ui.Input(s.Title);
                text.LostKeyboardFocus += (_, _) => { if (!string.IsNullOrWhiteSpace(text.Text)) { s.Title = text.Text.Trim(); Changed(); } };
                steps.Children.Add(Dock(text, left: Ui.Check("", s.Done, value => { s.Done = value; Changed(); }),
                    right: Ui.Row(Small("提升", () =>
                    {
                        t.Steps.Remove(s);
                        book.Tasks.Insert(book.Tasks.IndexOf(t) + 1, new Item { Id = s.Id, Title = s.Title, Done = s.Done });
                        Remember("", null);
                        RenderSteps();
                        Changed();
                    }, "提升为独立待办"), Small("×", () => { t.Steps.Remove(s); RenderSteps(); Changed(); }, "移除子任务"))));
            }
        }
        void AddStep()
        {
            if (string.IsNullOrWhiteSpace(stepInput.Text)) return;
            t.Steps.Add(new Row { Title = stepInput.Text.Trim() });
            stepInput.Clear();
            RenderSteps();
            stepInput.Focus();
            Changed();
        }
        stepInput.PreviewKeyDown += (_, e) => { if (e.Key == Key.Enter) { e.Handled = true; AddStep(); } };
        void RenderCargo()
        {
            attached.Children.Clear();
            foreach (Guid id in t.Cargo)
            {
                string? name = available.FirstOrDefault(c => c.Id == id).Name;
                var open = Small(Shorten(name ?? "资料已移除", 36), () => Cargo.Open(id));
                open.IsEnabled = name != null;
                attached.Children.Add(Dock(open, right: Small("×", () => { t.Cargo.Remove(id); RenderCargo(); Changed(); }, "解除关联")));
            }
        }
        void Pick()
        {
            var picker = Dialog("选择暂存资料", 390, 460);
            var list = Ui.Col();
            var q = Ui.Input();
            void Fill()
            {
                list.Children.Clear();
                foreach (var c in available.Where(c => Matches(c.Name, q.Text)))
                    list.Children.Add(Ui.Check(Shorten(c.Name, 30), t.Cargo.Contains(c.Id), value =>
                    {
                        if (value && !t.Cargo.Contains(c.Id)) t.Cargo.Add(c.Id);
                        if (!value) t.Cargo.Remove(c.Id);
                        Changed();
                    }));
                if (list.Children.Count == 0) list.Children.Add(Label("没有匹配的暂存资料"));
            }
            q.TextChanged += (_, _) => Fill();
            Fill();
            var panel = Dock(Ui.Scroll(list), top: Dock(q, left: Label("搜索")), bottom: Ui.Btn("完成", picker.Close, true));
            panel.Margin = new Thickness(15);
            picker.Content = panel;
            picker.ShowDialog();
            RenderCargo();
        }
        RenderSteps();
        RenderCargo();
        var body = Ui.Col(title, Label("备注"), detail,
            Ui.Card(Ui.Col(Ui.Heading("子任务"), steps, Dock(stepInput, right: Small("＋ 添加", AddStep))), 10),
            Ui.Card(Ui.Col(Dock(Line("暂存资料", true), right: Ui.Row(Small("选择资料", Pick),
                Small("舱内查看", () => Navigate(() => Cargo.Reveal(t.Cargo))))), attached), 10),
            Dock(note, left: Label("关联备忘"), right: Small("打开", () =>
            {
                if (t.NoteId is Guid id) Navigate(() => GoNote(id));
            })),
            Ui.Wrap(Small(t.EventId == null ? "安排到日历" : "时间与提醒", () => Navigate(() => ScheduleTask(t))),
                Small("交给 Codex", () => Navigate(() => Cargo.Handoff(t.Cargo.ToList(), t.Title, t.Id)))));
        if (t.Job != null) body.Children.Add(Small(Connect.JobName(t.Job) ?? Cargo.Status(t.Job) ?? "查看 Codex 会话", () => Connect.OpenJob(t.Job)));
        DropCargo(body, t.Cargo, () => { RenderCargo(); Changed(); });
        var root = Dock(Ui.Scroll(body), top: Ui.Heading("待办详情"), bottom: Ui.Btn("完成编辑", dialog.Close, true));
        root.Margin = new Thickness(17);
        dialog.Content = root;
        dialog.PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) dialog.Close(); };
        dialog.Closing += (_, _) =>
        {
            if (!title.IsReadOnly && !string.IsNullOrWhiteSpace(title.Text))
            {
                t.Title = title.Text.Trim();
                if (t.Event != null) t.Event.Title = t.Title;
            }
            t.Detail = detail.Text;
            CommitTasks();
        };
        dialog.ShowDialog();
    }

    private static FrameworkElement TaskRow(Item t)
    {
        var grab = Label("⠿");
        grab.Cursor = Cursors.SizeNS;
        grab.FontSize = 19;
        grab.ToolTip = "拖动排序";
        Drag(grab, "Darling.Task", t.Id);
        var check = Small(t.Checked ? "✓" : "○", () => ToggleItem(t), "切换完成");
        check.Background = Brushes.Transparent;
        check.FontSize = 17;
        check.Foreground = t.Checked ? Ui.Brush("#228153") : Ui.Red;
        var title = Line(t.Title, true, t.Checked ? Ui.Muted : Ui.Ink);
        if (t.Checked) title.TextDecorations = TextDecorations.Strikethrough;
        var details = new List<string>();
        if (t.Event is Entry e)
        {
            var when = e.Next(DateTime.Today);
            details.Add($"{LabelDay(when)} " + (e.AllDay ? "全天" : when.ToString("HH:mm")) + (e.Cycle > 0 ? " " + Cycles[e.Cycle] : ""));
        }
        if (t.Steps.Count > 0) details.Add($"子任务 {t.Steps.Count(s => s.Done)}/{t.Steps.Count}");
        if (t.Cargo.Count > 0) details.Add($"资料 {t.Cargo.Count} 项");
        if (t.NoteId != null && book.Notes.Any(n => n.Id == t.NoteId)) details.Add("备忘");
        if (t.Job != null) details.Add(Connect.JobName(t.Job) ?? Cargo.Status(t.Job) ?? "Codex");
        if (t.Detail.Length > 0) details.Add(t.Detail.ReplaceLineEndings(" "));
        var body = Ui.Col(title);
        if (details.Count > 0) body.Children.Add(Line(string.Join("   ·   ", details), color: Ui.Muted, size: 12));
        body.Cursor = Cursors.Hand;
        body.Background = Brushes.Transparent;
        body.MouseLeftButtonUp += (_, _) => { activeTask = t; Detail(t); };
        var actions = Ui.Row(Small(t.Star ? "★" : "☆", () => { t.Star = !t.Star; CommitTasks(); }, "重要"),
            Small("日历", () => ScheduleTask(t)), Small("详情", () => Detail(t)), Small("×", () => RemoveTask(t, false), "删除"));
        var row = Ui.Card(Dock(body, left: Ui.Row(grab, check), right: actions), 6);
        if (activeTask == t) row.BorderBrush = Ui.Red;
        row.PreviewMouseDown += (_, _) => activeTask = t;
        var options = new List<MenuItem> { Option("编辑", () => Detail(t)), Option("时间与提醒", () => ScheduleTask(t)),
            Option("上移", () => Nudge(t, -1)), Option("下移", () => Nudge(t, 1)), Option("缩进为子任务", () => Indent(t)),
            Option("交给 Codex", () => Cargo.Handoff(t.Cargo.ToList(), t.Title, t.Id)) };
        if (t.Event is Entry assigned)
        {
            options.Add(Option("在日历中查看", () => GoDay(assigned.Next(DateTime.Today))));
            options.Add(Option("取消日历安排", () => RemoveTask(t, true)));
        }
        options.Add(Option("删除", () => RemoveTask(t, false)));
        Menu(row, options.ToArray());
        DropCargo(row, t.Cargo, CommitTasks);
        row.Drop += (_, args) =>
        {
            if (args.Data.GetData("Darling.Task") is Guid id && book.Tasks.FirstOrDefault(k => k.Id == id) is Item moved)
                MoveTask(moved, t);
        };
        return row;
    }
}
