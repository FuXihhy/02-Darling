using System.Windows.Input;

namespace Darling;

internal static partial class Planner
{
    private static DateTime? EditedStart(DateTime day, TimeSpan? time, bool allDay, Entry? original)
    {
        // The picker displays minutes. Reopening an unchanged reminder must
        // not erase sub-minute precision, receipts or a pending snooze.
        if (original != null && original.Start.Date == day.Date && original.AllDay == allDay &&
            (allDay || time is TimeSpan t && t.Hours == original.Start.Hour && t.Minutes == original.Start.Minute))
            return original.Start;
        return allDay ? day.Date.AddHours(9) : time.HasValue ? Clock(day, time.Value.ToString(@"hh\:mm")) : null;
    }

    private static DateTime SuggestedDate(DateTime now, bool allDay)
    {
        var next = DefaultTime(now.Date, now);
        return !allDay && next >= now.AddMinutes(1) ? next : now.Date.AddDays(1).AddHours(9);
    }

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

    private static void Edit(Entry entry, Item? owner = null, bool requireReminder = false, bool compact = false)
    {
        if (blocked) { Ui.Info(error!); return; }
        DateEditor(entry, owner, requireReminder, compact).ShowDialog();
    }

    private static Window DateEditor(Entry entry, Item? owner = null, bool requireReminder = false, bool compact = false)
    {
        bool existing = book.Events.Contains(entry);
        string heading = owner != null ? "安排待办" : existing ? "编辑日程" : "添加日程";
        var dialog = Dialog(heading, compact ? 316 : 672, compact ? 580 : 561);
        bool task = entry.Task || owner != null, allDay = entry.AllDay;
        var title = Ui.Input(entry.Title);
        title.IsReadOnly = entry.NoteId.HasValue;
        title.FontSize = 14;
        var date = entry.Start.Date;
        TimeSpan? time = entry.Start.TimeOfDay;
        var cycles = Choice(Cycles, entry.Cycle, 86);
        var categories = Choice(Categories, entry.Category, 78);
        var link = Ui.Input(entry.Link ?? "");
        var hint = Caption("", 11, Secondary);
        var warning = Caption("", 10.5, Secondary);
        warning.TextWrapping = TextWrapping.Wrap;
        var selected = new HashSet<int>(entry.Offsets);
        FrameworkElement leads = null!;
        Button correct = null!;
        HashSet<int> offeredOffsets = [];
        var clock = new Border();
        TextBlock timing = null!, anytime = null!;
        var save = Ui.Btn("保存", () => { }, true);
        save.Click += (_, _) => Submit();
        save.IsDefault = true;
        var cancel = Ui.Btn("取消", dialog.Close);
        cancel.IsCancel = true;
        DateTime? Start() => EditedStart(date, time, allDay, existing ? entry : null);
        var chooser = new Border();
        void ShowDate() => chooser.Child = DateChooser(date, d => { date = d; Refresh(); });
        ShowDate();
        void ShowClock(DateTime stamp) => clock.Child = TimeChooser(stamp, t =>
        {
            time = t?.TimeOfDay;
            if (t is DateTime changed && changed.Date != date) { date = changed.Date; ShowDate(); }
            Refresh();
        }, () => date);
        ShowClock(entry.Start);
        DateTime Occurrence(DateTime start) => allDay ? start.Date.AddHours(9) : start;
        bool Expired(int m) => cycles.SelectedIndex == 0 && Start() is DateTime dt && Trigger(Occurrence(dt), m) <= DateTime.UtcNow;
        var leadHost = new Border();
        void ShowChoices() => leadHost.Child = leads = ReminderChoices(selected, set => { selected = set; Refresh(); }, Expired);
        ShowChoices();
        timing = Caption("", 13, BodyInk, true);
        anytime = Caption("全天日程在当地时间 09:00 提醒。", 12, Secondary);
        anytime.Height = 46;
        correct = ActionText("改为准时", () =>
        {
            if (Expired(0))
            {
                var next = SuggestedDate(DateTime.Now, allDay);
                date = next.Date;
                time = next.TimeOfDay;
                ShowDate();
                ShowClock(next);
            }
            else { selected = [0]; ShowChoices(); }
            Refresh();
        });
        void Refresh()
        {
            (leads.Tag as Action)?.Invoke();
            correct.Visibility = Visibility.Collapsed;
            warning.Text = "";
            timing.Text = task ? "截止时间" : "时间";
            clock.Visibility = allDay ? Visibility.Collapsed : Visibility.Visible;
            anytime.Visibility = allDay ? Visibility.Visible : Visibility.Collapsed;
            bool past = false;
            var start = Start();
            hint.Foreground = Secondary;
            if (start == null) { hint.Text = "输入 00:00 到 23:59 之间的有效时间。"; hint.Foreground = Accent; }
            else
            {
                var dateTime = start.Value;
                if (cycles.SelectedIndex == 2)
                    while (dateTime.DayOfWeek is DayOfWeek.Saturday or DayOfWeek.Sunday) dateTime = dateTime.AddDays(1);
                int expired = selected.Count(m => Trigger(Occurrence(dateTime), m) <= DateTime.UtcNow);
                bool unchanged = existing && entry.Start == dateTime && entry.Cycle == cycles.SelectedIndex &&
                    allDay == entry.AllDay && selected.SetEquals(entry.Offsets);
                past = expired > 0 && expired == selected.Count && cycles.SelectedIndex == 0 && !unchanged;
                offeredOffsets = cycles.SelectedIndex != 0 || unchanged ? new(selected) : selected.Where(m => !Expired(m)).ToHashSet();
                if (!compact && (past || Expired(0)))
                {
                    var next = SuggestedDate(DateTime.Now, allDay);
                    var label = Expired(0) ? $"移到{(next.Date == DateTime.Today ? "今天" : "明天")} {next:HH:mm}" : "改为准时";
                    ((TextBlock)correct.Content).Text = label;
                    correct.ToolTip = label;
                    System.Windows.Automation.AutomationProperties.SetName(correct, label);
                    correct.Visibility = Visibility.Visible;
                }
                warning.Text = (dateTime != start ? "自动跳过周末。" : cycles.SelectedIndex > 0 ? "编辑或删除将应用于整个系列。" : "") +
                    (unchanged ? "原有提醒状态将保留。" : past ? compact ? "提醒时间已过，请改选时间或关闭提醒。" : "提醒时间已过，仅作记录。" :
                    expired > 0 ? "过期的提醒不会补发。" : "可多选。错过的提醒会在打开或唤醒时汇总。");
                warning.Foreground = past ? Accent : Secondary;
                hint.Text = LabelDay(dateTime) + (allDay ? "  全天（09:00）" : $"  {dateTime:HH:mm}") +
                    "  ·  " + (selected.Count > 0 ? $"{selected.Count} 项提醒" : "不提醒");
                if (!string.IsNullOrWhiteSpace(link.Text) && Link(link.Text) == null)
                {
                    hint.Text = "请填写含域名的完整网址，或选择本地文件。"; hint.Foreground = Accent;
                }
            }
            save.Content = past && !compact ? "仅作记录" : "保存";
            save.IsEnabled = start != null && !(compact && past) && !string.IsNullOrWhiteSpace(title.Text) &&
                (entry.NoteId.HasValue || string.IsNullOrWhiteSpace(link.Text) || Link(link.Text) != null) &&
                (!requireReminder || title.Text.Trim().Length <= 160 && selected.Any(m => Trigger(start.Value, m) > DateTime.UtcNow));
        }
        void Submit()
        {
            var offered = save.Content;
            var previous = offeredOffsets;
            Refresh();
            if (!Equals(offered, save.Content) || !offeredOffsets.SetEquals(previous) || !save.IsEnabled) return;
            if (Start() is not DateTime start) return;
            if (string.IsNullOrWhiteSpace(title.Text)) { title.Focus(); Ui.Info("请先填写标题。"); return; }
            if (requireReminder && (title.Text.Trim().Length > 160 || selected.Count == 0 ||
                !selected.Any(m => Trigger(start, m) > DateTime.UtcNow)))
            {
                Ui.Info("标题不能超过 160 字，请至少选择一项尚未过期的提醒。");
                return;
            }
            if (requireReminder) selected.RemoveWhere(m => Trigger(start, m) <= DateTime.UtcNow);
            if (!entry.NoteId.HasValue && !string.IsNullOrWhiteSpace(link.Text) && Link(link.Text) == null)
            {
                Ui.Info("请填写含域名的完整网址，或选择本地文件。");
                link.Focus();
                return;
            }
            if (existing && !book.Events.Contains(entry)) { Ui.Info("原日程已移除。"); dialog.Close(); return; }
            bool keepDate = existing && start.Date == entry.Start.Date && entry.Cycle == cycles.SelectedIndex;
            entry.Title = title.Text.Trim();
            entry.Task = task;
            if (!entry.NoteId.HasValue) entry.Link = Link(link.Text);
            entry.Category = categories.SelectedIndex;
            entry.Prepare(start, cycles.SelectedIndex, allDay,
                new(selected), DateTime.UtcNow, creating: !existing);
            Attach(entry, owner);
            if (!keepDate || entry.At(activeDate) == null) ChooseDay(entry.Start);
            if (!Save()) { Ui.Info(error!); return; }
            refreshCalendar?.Invoke();
            refreshTasks?.Invoke();
            RefreshLinkedNote(entry);
            DrawReminders();
            dialog.Close();
        }
        title.TextChanged += (_, _) => Refresh();
        link.TextChanged += (_, _) => Refresh();
        cycles.SelectionChanged += (_, _) => Refresh();
        Refresh();
        UIElement remove = existing ? Small("移除…", () => { if (DeleteEvent(entry)) dialog.Close(); }) : new Border();
        var actions = Ui.Row(cancel, save);
        if (compact)
        {
            dialog.WindowStyle = WindowStyle.None;
            dialog.ResizeMode = ResizeMode.NoResize;
            var head = Dock(Ui.Row(Icon("calendar", 14, BodyInk), Space(Caption(heading, 13, BodyInk, true), 9)), right:
                existing ? ActionText("在日历中查看", () => { dialog.Close(); GoDay(entry.At(activeDate) ?? entry.Next(entry.Start)); }) : null);
            head.MouseLeftButtonDown += (_, args) => { if (args.ButtonState == MouseButtonState.Pressed && !args.Handled) dialog.DragMove(); };
            var body = Ui.Col(chooser, Space(Rule(), 0, 7, 0, 12));
            if (entry.AllDay) body.Children.Add(Ui.Switch("全天", allDay, on => { allDay = on; Refresh(); }));
            body.Children.Add(Ui.Col(clock, anytime, Space(leadHost, 0, 10), warning));
            dialog.Content = Space(Dock(Ui.Scroll(body), top: Space(head, 0, 0, 0, 10),
                bottom: Dock(new Border(), left: remove, right: actions)), 14, 10, 14, 12);
        }
        else
        {
            var type = Ui.Segments(["日程", "待办"], task ? 1 : 0, i => { task = i == 1; Refresh(); });
            type.Width = 126;
            var head = Dock(Caption(heading, 18, BodyInk, true), right: owner == null ? type : Ui.Row(Icon("calendar"), Space(Caption("同步到日历", 12, Secondary), 5)));
            var day = Ui.Switch("全天", allDay, on => { allDay = on; Refresh(); });
            var right = Ui.Col(Dock(timing, right: day), Space(clock, 0, 7, 0, 6), anytime,
                Ui.Row(Caption("重复", 12), cycles, Space(Caption("分类", 12), 13), categories),
                Space(Rule(), 0, 8, 0, 8), leadHost, Space(warning, 0, 6), correct);
            right.Width = 282;
            var calendar = Tile(chooser, Ui.Tone("#F8F8F7", "#29262E"), 14, new Thickness(12));
            calendar.VerticalAlignment = VerticalAlignment.Top;
            var pair = Ui.Row(calendar, Space(right, 18));
            var file = Ui.Btn("选取文件…", () => { if (ChooseFile() is string path) link.Text = path; });
            var folder = Symbol("down", () => { if (ChooseFolder() is string path) link.Text = path; }, "选取文件夹", Secondary, 13, 21);
            var address = Tile(Field(link, "关联网址或文件（可选）", 12, Secondary), Soft, 7, new Thickness(8, 0, 8, 0));
            address.Height = 30;
            address.VerticalAlignment = VerticalAlignment.Center;
            var body = Ui.Col(head, Space(title, 0, 12, 0, 13), pair, entry.NoteId.HasValue ?
                Space(Caption("标题与资料跟随原备忘更新。", 11, Secondary), 0, 12) : Space(Dock(address, right: Ui.Row(file, folder)), 0, 12));
            var footer = Dock(hint, left: Space(Icon("calendar", 14), 0, 0, 6), right: Ui.Row(remove, actions));
            dialog.Content = Space(Dock(Ui.Scroll(body), bottom: Ui.Col(Space(Rule(), 0, 10, 0, 9), footer)), 20, 18, 20, 16);
            dialog.Loaded += (_, _) => { title.Focus(); title.SelectAll(); };
        }
        return dialog;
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
        RefreshLinkedNote(e);
        return true;
    }
}
