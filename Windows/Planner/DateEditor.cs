using System.Windows.Input;

namespace Darling;

internal static partial class Planner
{
    public static void Schedule(string title, string? link = null, DateTime? date = null, IEnumerable<int>? offsets = null,
        bool allDay = false, int cycle = 0, bool requireReminder = false)
    {
        var start = date ?? DefaultTime(DateTime.Today, DateTime.Now);
        Edit(new Entry
        {
            Title = title,
            Link = link,
            Start = start,
            AllDay = allDay,
            Cycle = Math.Clamp(cycle, 0, 4),
            Offsets = (offsets ?? [0]).Where(m => m is >= 0 and <= MaxOffset).ToHashSet()
        }, requireReminder: requireReminder);
    }

    private static void Edit(Entry entry, Item? owner = null, bool requireReminder = false)
    {
        if (blocked) { Ui.Info(error!); return; }
        bool existing = book.Events.Contains(entry);
        string heading = owner != null ? "安排待办" : existing ? "编辑日程" : "添加日程";
        var dialog = Dialog(heading, 595, 650);
        var title = Ui.Input(entry.Title);
        title.IsReadOnly = entry.NoteId.HasValue;
        var task = Ui.Check("待办", entry.Task || owner != null, _ => { });
        task.IsEnabled = owner == null;
        var date = new DatePicker
        {
            SelectedDate = entry.Start.Date,
            Margin = new Thickness(3),
            DisplayDateStart = new DateTime(2, 1, 1),
            DisplayDateEnd = new DateTime(9998, 12, 31),
            FirstDayOfWeek = DayOfWeek.Monday,
            FontSize = 15,
            VerticalAlignment = VerticalAlignment.Center
        };
        var time = Ui.Input(entry.Start.ToString("HH:mm"), 82);
        time.ToolTip = "输入 0907 或 9:07，滚轮调分钟，Shift + 滚轮调小时";
        var day = Ui.Check("全天", entry.AllDay, _ => { });
        var cycles = Choice(Cycles, entry.Cycle, 120);
        var categories = Choice(Categories, entry.Category, 110);
        var link = Ui.Input(entry.Link ?? "");
        var hint = Ui.Text("", 13, Ui.Red);
        hint.Margin = new Thickness(5, 8, 5, 0);
        var selected = new HashSet<int>(entry.Offsets);
        var choices = Ui.Wrap();
        var custom = Ui.Input("", 94);
        custom.MaxLength = 8;
        var units = Choice(["分钟", "小时", "天"], 0, 85);
        var invalid = Ui.Text("", 12, Ui.Red);
        var allow = Ui.Check("启用提醒", selected.Count > 0, _ => { });
        var save = Ui.Btn("保存", () => { }, true);
        save.Click += (_, _) => Submit();
        save.IsDefault = true;
        var cancel = Ui.Btn("取消", dialog.Close);
        cancel.IsCancel = true;
        if (selected.Count == 0) selected.Add(0);
        DateTime? Start()
        {
            if (date.SelectedDate is not DateTime d) return null;
            return day.IsChecked == true ? d.Date.AddHours(9) : Clock(d, time.Text);
        }
        void Refresh()
        {
            var start = Start();
            bool past = false;
            time.IsEnabled = day.IsChecked != true;
            choices.IsEnabled = allow.IsChecked == true;
            if (start == null) hint.Text = "请选择日期，并输入 00:00 到 23:59 之间的有效时间。";
            else
            {
                var dateTime = start.Value;
                if (cycles.SelectedIndex == 2)
                    while (dateTime.DayOfWeek is DayOfWeek.Saturday or DayOfWeek.Sunday) dateTime = dateTime.AddDays(1);
                int expired = allow.IsChecked == true ? selected.Count(m => Trigger(dateTime, m) <= DateTime.UtcNow) : 0;
                bool unchanged = existing && entry.Start == dateTime && entry.Cycle == cycles.SelectedIndex &&
                    day.IsChecked == entry.AllDay && selected.SetEquals(entry.Offsets);
                past = expired > 0 && expired == selected.Count && cycles.SelectedIndex == 0 && !unchanged;
                string warning = unchanged ? "原有提醒状态将保留。" : past ? "提醒时间已过，仅作记录。" :
                    expired > 0 ? "过期的提醒不会补发。" : "错过的提醒会在打开或唤醒后汇总。";
                hint.Text = LabelDay(dateTime) + (day.IsChecked == true ? "  全天（09:00）" : $"  {dateTime:HH:mm}") +
                    "  ·  " + (allow.IsChecked == true ? warning : "不提醒") +
                    (existing && entry.Cycle > 0 ? "\n编辑将应用到整个系列。" : "");
            }
            save.Content = past ? "仅作记录" : "保存";
        }
        void RenderChoices()
        {
            choices.Children.Clear();
            foreach (var m in new[] { 0, 5, 10, 15, 30, 60, 120, 1440 }.Union(selected).Order())
            {
                choices.Children.Add(Ui.Check(LeadName(m), selected.Contains(m), value =>
                {
                    if (value) selected.Add(m); else selected.Remove(m);
                    if (selected.Count == 0) allow.IsChecked = false;
                    Refresh();
                }));
            }
            Refresh();
        }
        void AddLead()
        {
            int factor = new[] { 1, 60, 1440 }[units.SelectedIndex];
            if (Lead(custom.Text, factor) is not int m) invalid.Text = "输入正整数，最长 365 天。";
            else if (selected.Contains(m)) invalid.Text = "已选此项。";
            else if (cycles.SelectedIndex == 0 && Start() is DateTime dt && Trigger(dt, m) <= DateTime.UtcNow)
                invalid.Text = "该提醒时间已过。";
            else
            {
                invalid.Text = "";
                custom.Clear();
                selected.Add(m);
                allow.IsChecked = true;
                RenderChoices();
            }
            custom.Focus();
        }
        void Submit()
        {
            var offered = save.Content;
            Refresh();
            if (!Equals(offered, save.Content)) return;
            if (Start() is not DateTime start) return;
            if (string.IsNullOrWhiteSpace(title.Text)) { title.Focus(); Ui.Info("请先填写标题。"); return; }
            if (requireReminder && (title.Text.Trim().Length > 160 || allow.IsChecked != true ||
                !selected.Any(m => Trigger(start, m) > DateTime.UtcNow)))
            {
                Ui.Info("标题不能超过 160 字，请至少选择一项尚未过期的提醒。");
                return;
            }
            if (requireReminder) selected.RemoveWhere(m => Trigger(start, m) <= DateTime.UtcNow);
            if (!string.IsNullOrWhiteSpace(link.Text) && Link(link.Text) == null)
            {
                Ui.Info("请填写含域名的完整网址，或选择本地文件。");
                link.Focus();
                return;
            }
            if (existing && !book.Events.Contains(entry)) { Ui.Info("原日程已移除。"); dialog.Close(); return; }
            bool keepDate = existing && start.Date == entry.Start.Date && entry.Cycle == cycles.SelectedIndex;
            entry.Title = title.Text.Trim();
            entry.Task = task.IsChecked == true;
            entry.Link = Link(link.Text);
            entry.Category = categories.SelectedIndex;
            entry.Prepare(start, cycles.SelectedIndex, day.IsChecked == true,
                allow.IsChecked == true ? new(selected) : [], DateTime.UtcNow, creating: !existing);
            Attach(entry, owner);
            if (!keepDate || entry.At(activeDate) == null) ChooseDay(entry.Start);
            if (!Save()) { Ui.Info(error!); return; }
            refreshCalendar?.Invoke();
            refreshTasks?.Invoke();
            refreshNotes?.Invoke();
            DrawReminders();
            dialog.Close();
        }
        void Adjust(int delta, bool hours = false, bool wrap = false)
        {
            var d = Start() ?? date.SelectedDate ?? entry.Start;
            if (wrap)
            {
                int h = hours ? (d.Hour + delta + 24) % 24 : d.Hour;
                int m = hours ? d.Minute : (d.Minute + delta + 60) % 60;
                d = d.Date.AddHours(h).AddMinutes(m);
            }
            else d = d.AddMinutes(delta);
            time.Text = d.ToString("HH:mm");
        }
        time.PreviewMouseWheel += (_, e) => { Adjust(Math.Sign(e.Delta), Keyboard.Modifiers.HasFlag(ModifierKeys.Shift), true); e.Handled = true; };
        time.PreviewKeyDown += (_, e) =>
        {
            if (e.Key is Key.Up or Key.Down) { Adjust(e.Key == Key.Up ? 1 : -1, Keyboard.Modifiers.HasFlag(ModifierKeys.Shift), true); e.Handled = true; }
        };
        custom.PreviewKeyDown += (_, e) => { if (e.Key == Key.Enter) { AddLead(); e.Handled = true; } };
        date.SelectedDateChanged += (_, _) => Refresh();
        time.TextChanged += (_, _) => Refresh();
        day.Click += (_, _) => Refresh();
        cycles.SelectionChanged += (_, _) => Refresh();
        allow.Click += (_, _) => { if (selected.Count == 0) selected.Add(0); RenderChoices(); };
        RenderChoices();
        var dates = Ui.Card(Ui.Col(
            Dock(date, left: Label("日期"), right: Ui.Row(Small("今天", () => date.SelectedDate = DateTime.Today),
                Small("明天", () => date.SelectedDate = DateTime.Today.AddDays(1)),
                Small("一周后", () => date.SelectedDate = (date.SelectedDate ?? DateTime.Today).AddDays(7)))),
            Ui.Wrap(Label("时间"), time, Small("−15 分", () => Adjust(-15)), Small("+15 分", () => Adjust(15)), day),
            Ui.Wrap(Label("重复"), cycles, Label("分类"), categories)), 12);
        var reminders = Ui.Card(Ui.Col(Dock(Line("提前提醒  ·  可多选", true), right: allow), choices,
            Ui.Wrap(Label("自定义"), custom, units, Small("＋ 添加", AddLead), invalid)), 12);
        var body = Ui.Col(Dock(title, right: task), dates, reminders);
        if (!entry.NoteId.HasValue)
            body.Children.Add(Dock(link, left: Label("资料链接"), right: Ui.Row(
                Small("文件", () => { if (ChooseFile() is string f) link.Text = f; }),
                Small("文件夹", () => { if (ChooseFolder() is string f) link.Text = f; }))));
        else body.Children.Add(Label("标题与关联资料跟随原备忘更新。"));
        body.Children.Add(hint);
        var actions = Ui.Row(cancel, save);
        var panel = Dock(Ui.Scroll(body), top: Ui.Heading(heading), bottom: Dock(
            existing ? Small("删除日程", () => { if (DeleteEvent(entry)) dialog.Close(); }) : Label(""),
            right: actions));
        panel.Margin = new Thickness(18);
        dialog.Content = panel;
        dialog.Loaded += (_, _) => { if (title.IsReadOnly) time.Focus(); else { title.Focus(); title.SelectAll(); } };
        dialog.ShowDialog();
    }
    private static bool DeleteEvent(Entry e)
    {
        if (!Ui.Confirm((e.Cycle == 0 ? "删除这项日程及其提醒？" : "删除整个重复系列及其提醒？") +
            (e.Task ? "待办和关联资料将保留。" : ""))) return false;
        Detach(e);
        Save();
        DrawReminders();
        refreshCalendar?.Invoke();
        refreshTasks?.Invoke();
        refreshNotes?.Invoke();
        return true;
    }
}
