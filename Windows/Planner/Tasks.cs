using System.Windows.Input;

namespace Darling;

internal static partial class Planner
{
    private static Action? refreshTasks;
    private static Item? activeTask;
    private static int section, filter;
    private static readonly string[] searches = ["", "", ""];
    private static string draft = "", wishDraft = "", wishMemo = "";
    private static bool showPast, showFinished, showFulfilled;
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
    private static void Detail(Item t) => TaskEditor(t).ShowDialog();
    private static Window TaskEditor(Item t)
    {
        var dialog = Dialog("待办详情", 497, 541);
        var title = Ui.Input(t.Title);
        title.IsReadOnly = t.Event?.NoteId != null;
        var detail = Ui.Input(t.Detail);
        detail.AcceptsReturn = true;
        detail.MinHeight = 38;
        detail.MaxHeight = 91;
        detail.TextWrapping = TextWrapping.Wrap;
        detail.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        detail.VerticalContentAlignment = VerticalAlignment.Top;
        detail.ToolTip = "备注";
        var stepInput = Ui.Input();
        var steps = Ui.Col();
        var available = Cargo.Items();
        var attached = Ui.Col();
        var note = Choice(new[] { "无关联" }.Concat(book.Notes.Select(n => Shorten(n.Title, 28))),
            book.Notes.FindIndex(n => n.Id == t.NoteId) + 1, 178);
        note.SelectionChanged += (_, _) => { t.NoteId = note.SelectedIndex > 0 ? book.Notes[note.SelectedIndex - 1].Id : null; Changed(); };
        void Navigate(Action action) { dialog.Close(); action(); }
        void RenderSteps()
        {
            steps.Children.Clear();
            foreach (var s in t.Steps)
            {
                var text = Ui.Input(s.Title);
                text.LostKeyboardFocus += (_, _) => { if (!string.IsNullOrWhiteSpace(text.Text)) { s.Title = text.Text.Trim(); Changed(); } };
                void Promote()
                {
                    if (!string.IsNullOrWhiteSpace(text.Text)) s.Title = text.Text.Trim();
                    t.Steps.Remove(s);
                    book.Tasks.Insert(book.Tasks.IndexOf(t) + 1, new Item { Id = s.Id, Title = s.Title, Done = s.Done });
                    Remember("", null);
                    RenderSteps();
                    Changed();
                }
                text.PreviewKeyDown += (_, args) =>
                {
                    if (args.Key == Key.Tab && Keyboard.Modifiers == ModifierKeys.Shift) { args.Handled = true; Promote(); }
                };
                var marker = Symbol(s.Done ? "done" : "circle", () => { s.Done = !s.Done; RenderSteps(); Changed(); },
                    s.Done ? "恢复子任务" : "完成子任务", s.Done ? Ui.Tone("#30B75E", "#30D158") : Accent, 15);
                steps.Children.Add(Dock(Field(text, "子任务"), left: marker,
                    right: Ui.Row(Symbol("up", Promote, "提升为独立待办", Secondary, 13),
                        Symbol("remove", () => { t.Steps.Remove(s); RenderSteps(); Changed(); }, "移除子任务", MidGrey, 13))));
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
                var open = ActionText(Shorten(name ?? "资料已移除", 36), () => Cargo.Open(id));
                open.HorizontalAlignment = HorizontalAlignment.Left;
                open.IsEnabled = name != null;
                attached.Children.Add(Dock(open, left: Space(Icon("paperclip", 13), 4, 0, 6), right: Symbol("remove", () => { t.Cargo.Remove(id); RenderCargo(); Changed(); }, "解除关联", MidGrey, 13)));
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
            var panel = Dock(Ui.Scroll(list), top: Space(Dock(Search(q, "搜索资料", 148), left: Caption("暂存资料", 16, BodyInk, true)), 0, 0, 0, 14), bottom: Dock(new Border(), right: Ui.Btn("完成", picker.Close, true)));
            panel.Margin = new Thickness(15);
            picker.Content = panel;
            picker.ShowDialog();
            RenderCargo();
        }
        RenderSteps();
        RenderCargo();
        static StackPanel Named(string icon, string name) => Ui.Row(Icon(icon, 14, Secondary), Space(Caption(name, 13, BodyInk, true), 7));
        var heading = Dock(Ui.Row(Wings(34), Space(Caption("待办详情", 13, BodyInk, true), 8)),
            right: Ui.Btn("完成编辑", () => { AddStep(); dialog.Close(); }));
        var headingField = Field(title, "待办标题", 18, Secondary);
        title.FontWeight = FontWeights.Bold;
        var header = Ui.Col(heading, Space((FrameworkElement)headingField, 0, 9, 0, 13), Rule());
        var detailField = Tile(Field(detail, "写下备注…", 13, Secondary), Soft, 9, new Thickness(10));
        detail.VerticalContentAlignment = VerticalAlignment.Top;
        var timeActions = Ui.Row();
        if (t.Event is Entry entry)
        {
            var when = entry.Next(DateTime.Today);
            timeActions.Children.Add(ActionText(ShortDate(when, entry), () => Navigate(() => GoDay(when)), Secondary));
        }
        timeActions.Children.Add(ActionText(t.EventId == null ? "安排到日历" : "编辑…", () => Navigate(() => ScheduleTask(t))));
        var timeRow = Dock(Named("calendar", "时间与提醒"), right: timeActions);
        var noteRow = Dock(Named("note", "关联备忘"), right: Ui.Row(note, ActionText("打开", () =>
        {
            if (t.NoteId is Guid id) Navigate(() => GoNote(id));
        })));
        var newStep = Dock(Field(stepInput, "添加子任务，按回车继续", 12, Secondary), left: Symbol("plus", AddStep, "添加子任务", Accent, 14),
            right: Symbol("return", AddStep, "确认", Secondary, 13));
        var cargoRow = Dock(Named("paperclip", "暂存资料"), right: Ui.Row(ActionText("选择资料…", Pick),
            Space(ActionText("舱内查看", () => Navigate(() => Cargo.Reveal(t.Cargo))), 8)));
        var body = Space(Ui.Col(detailField, Space(timeRow, 0, 13, 0, 4), noteRow, Space(Rule(), 0, 13, 0, 13),
            Named("list", "子任务"), Space(steps, 0, 5), newStep, Space(Rule(), 0, 13, 0, 13), cargoRow, attached), 0, 13, 6, 6);
        var job = t.Job == null ? null : ActionText(Connect.JobName(t.Job) ?? Cargo.Status(t.Job) ?? "查看 Codex 对话", () => Navigate(() => Connect.OpenJob(t.Job)), Secondary);
        var handoff = Ui.Btn("交给 Codex  ↗", () => Navigate(() => Cargo.Handoff(t.Cargo.ToList(),
            string.Join("\n", new[] { t.Title, t.Detail }.Where(x => x.Length > 0)), t.Id)), true);
        DropCargo(body, t.Cargo, () => { RenderCargo(); Changed(); });
        var root = Dock(Ui.Scroll(body), top: header, bottom: Ui.Col(Space(Rule(), 0, 3, 0, 11), Dock(new Border(), left: job, right: handoff)));
        root.Margin = new Thickness(22, 18, 22, 16);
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
        return dialog;
    }

    private static string ShortDate(DateTime date, Entry e)
    {
        var name = (date.Date - DateTime.Today).Days switch
        {
            0 => "今天",
            1 => "明天",
            -1 => "昨天",
            _ => date.ToString(date.Year == DateTime.Today.Year ? "M 月 d 日" : "yyyy 年 M 月 d 日")
        };
        return name + (e.AllDay ? "" : date.ToString(" HH:mm"));
    }
    private static FrameworkElement TaskRow(Item t)
    {
        bool done = t.Checked;
        var check = Symbol(done ? "done" : "circle", () => ToggleItem(t), done ? "恢复待办" : "标记完成",
            done ? Ui.Tone("#30B75E", "#30D158") : Accent, 18, 23);
        var title = Caption(t.Title, 14, done ? Secondary : BodyInk, true);
        if (done) title.TextDecorations = TextDecorations.Strikethrough;
        var edit = Tile(title);
        edit.Cursor = Cursors.IBeam;
        edit.ToolTip = t.Title;
        edit.MouseLeftButtonDown += (_, args) =>
        {
            if (edit.Child != title) return;
            args.Handled = true;
            if (t.Event?.NoteId is Guid id) { GoNote(id); return; }
            var input = Ui.Input(t.Title);
            edit.Child = Field(input, "待办标题", 14);
            input.FontWeight = FontWeights.SemiBold;
            void End(bool save)
            {
                if (edit.Child == title) return;
                if (save && input.Text.Trim().Length > 0 && input.Text.Trim() != t.Title)
                {
                    t.Title = title.Text = input.Text.Trim();
                    if (t.Event is Entry entry) entry.Title = t.Title;
                    Changed();
                    refreshCalendar?.Invoke();
                }
                edit.Child = title;
            }
            input.LostKeyboardFocus += (_, _) => End(true);
            input.PreviewKeyDown += (_, e) =>
            {
                if (e.Key is Key.Enter or Key.Escape) { e.Handled = true; End(e.Key == Key.Enter); }
            };
            input.Focus(); input.SelectAll();
        };
        var details = Ui.Row();
        details.ClipToBounds = true;
        void Meta(string? icon, string text, Action click, string help, Brush? brush = null)
        {
            var group = Ui.Row();
            if (icon != null) group.Children.Add(Space(Icon(icon, 11, brush), 0, 0, text.Length > 0 ? 7 : 0));
            if (text.Length > 0) group.Children.Add(Caption(text, 10.5, brush ?? Secondary));
            details.Children.Add(Space(Plain(group, click, help), 0, 0, 13));
        }
        if (t.Event is Entry current)
        {
            var when = current.Next(DateTime.Today);
            bool late = !done && (current.AllDay ? when.Date < DateTime.Today : when < DateTime.Now);
            Meta(current.Cycle > 0 ? "repeat" : "calendar", ShortDate(when, current), () => GoDay(when), "在日历中查看", late ? Accent : Secondary);
        }
        if (t.Steps.Count > 0) Meta("list", $"{t.Steps.Count(s => s.Done)}/{t.Steps.Count}", () => Detail(t), "查看子任务");
        if (t.Cargo.Count > 0) Meta("paperclip", $"{t.Cargo.Count} 项", () => Cargo.Reveal(t.Cargo), "在暂存舱中查看");
        if (t.NoteId is Guid note && book.Notes.Any(n => n.Id == note)) Meta("note", "", () => GoNote(note), "打开关联备忘");
        if (t.Job is string job) Meta("pulse", Connect.JobName(job) ?? Cargo.Status(job) ?? "Codex", () => Connect.OpenJob(job), "查看关联工作");
        if (t.Detail.Length > 0) Meta(null, Shorten(t.Detail.ReplaceLineEndings(" "), 48), () => Detail(t), "备注");
        var body = Ui.Col(edit);
        body.VerticalAlignment = VerticalAlignment.Center;
        if (details.Children.Count > 0) body.Children.Add(Space(details, 0, 3));
        var schedule = Symbol("calendar", () => ScheduleTask(t), "设置时间与提醒", Secondary, 14, 28);
        schedule.Visibility = t.Event != null || activeTask == t ? Visibility.Visible : Visibility.Hidden;
        var star = Symbol(t.Star ? "star.fill" : "star", () => { t.Star = !t.Star; CommitTasks(); },
            t.Star ? "取消重要" : "标为重要", t.Star ? Ui.Tone("#FF8F1B", "#FF9F0A") : MidGrey, 15, 28);
        var more = Symbol("more", () => { }, "更多操作", Accent, 15, 28);
        var actions = Ui.Row(schedule, Space(star, 4), Space(Symbol("info", () => Detail(t), "待办详情", Secondary, 13, 28), 4), Space(more, 4));
        var left = Ui.Row(Space(Handle("Darling.Task", t.Id), 7, 0, 10), Space(check, 0, 0, 9));
        var divider = Rule(68);
        divider.Background = Ui.Tone("#EFEFEF", "#363439");
        var row = Tile(Dock(body, left: left, right: Space(actions, 8, 0, 14), bottom: divider));
        row.Height = details.Children.Count > 0 ? 57 : 51;
        row.MouseEnter += (_, _) => { schedule.Visibility = Visibility.Visible; row.Background = Ui.Tone("#F9F8F7", "#2B292F"); };
        row.MouseLeave += (_, _) => { if (t.Event == null && activeTask != t) schedule.Visibility = Visibility.Hidden; row.Background = Brushes.Transparent; };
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
        more.Click += (_, _) => { row.ContextMenu.PlacementTarget = more; row.ContextMenu.Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom; row.ContextMenu.IsOpen = true; };
        DropCargo(row, t.Cargo, CommitTasks);
        row.Drop += (_, args) =>
        {
            if (args.Data.GetData("Darling.Task") is Guid id && book.Tasks.FirstOrDefault(k => k.Id == id) is Item moved)
                MoveTask(moved, t);
        };
        return row;
    }
}
