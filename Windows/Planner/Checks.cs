namespace Darling;

internal static partial class Planner
{
    public static void Test()
    {
        if (!Hub.Testing || File.Exists(Path.Combine(Hub.Root, FileName)))
            throw new InvalidOperationException("Planner tests require an unused test directory.");
        static void Check(bool ok, string message)
        {
            if (!ok) throw new InvalidOperationException("Planner: " + message);
        }
        static void Layout(FrameworkElement page)
        {
            var size = new Size(680, 510);
            page.Measure(size);
            page.Arrange(new Rect(size));
            page.UpdateLayout();
            Check(page.DesiredSize.Width <= size.Width + 1 && page.DesiredSize.Height <= size.Height + 1, "compact layout");
        }

        static IEnumerable<T> Elements<T>(DependencyObject root) where T : DependencyObject
        {
            if (root is T match) yield return match;
            foreach (var child in LogicalTreeHelper.GetChildren(root).OfType<DependencyObject>())
                foreach (var found in Elements<T>(child)) yield return found;
        }
        static void Click(DependencyObject root, string title)
        {
            var button = Elements<Button>(root).Single(b => b.Content as string == title || b.Tag as string == title);
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        }

        static double Contrast(Color first, Color second)
        {
            // ScRGB channels are already linear.
            static double Luminance(Color color) => .2126 * color.ScR + .7152 * color.ScG + .0722 * color.ScB;
            double a = Luminance(first), b = Luminance(second);
            return (Math.Max(a, b) + .05) / (Math.Min(a, b) + .05);
        }

        // Exercise the real WPF controls with no mouse, clipboard, or notifications.
        string[] expectedPapers = Ui.Dark
            ? ["#35232A", "#1D2A38", "#1B302D", "#35291F"]
            : ["#FFF2ED", "#EDF7FF", "#EBFAF3", "#FFF3D9"];
        for (int style = 0; style < expectedPapers.Length; style++)
        {
            var page = Paper(new Note { Paper = style }, null, false);
            var expected = Ui.Brush(expectedPapers[style]).Color;
            Check(page.Background is SolidColorBrush sheet && sheet.Color == expected,
                $"paper {style} palette");
            Check(Elements<TextBox>(page).Single().Foreground is SolidColorBrush ink
                && Contrast(expected, ink.Color) >= 4.5 && Contrast(expected, Ui.Brush(InkColors[style]).Color) >= 4.5, $"paper {style} text contrast");
        }
        hidden = true;
        Sticky();
        Sticky();
        var pin = pins.Single().Value;
        pin.Opacity = 0;
        pin.ShowActivated = false;
        pin.Show();
        var box = Elements<TextBox>(pin).Single();
        Check(book.Notes.Count == 0, "empty sticky draft");
        box.Text = "实验\n测试格式";
        Check(book.Notes.Single().Text == box.Text && book.Notes[0].Pinned, "sticky capture");
        pin.Close();
        hidden = false;
        Check(!book.Notes.Single().Pinned && pins.Count == 0, "sticky close");
        var board = Todos();
        Elements<TextBox>(board).Single(x => x.AcceptsReturn).Text = "任务 A\n任务 B";
        Click(board, "＋ 添加");
        Check(book.Tasks.Count == 2, "multi-line tasks");
        var notes = Notes();
        Elements<TextBox>(notes).Single(x => x.AcceptsReturn).Text = "修订";
        Check(book.Notes.Single().Text == "修订", "edit note");
        Click(notes, "＋ 新建备忘");
        var fresh = Elements<TextBox>(notes).Single(x => x.AcceptsReturn);
        fresh.Text = "  ";
        Check(book.Notes.Count == 1, "whitespace draft");
        fresh.Text = "第二页";
        Check(book.Notes.Count == 2, "new note");
        selectedNote = null;
        activeTask = null;
        refreshNotes = refreshTasks = null;
        Remember("", null);
        book = new Book();

        var day = new DateTime(2027, 1, 1, 12, 0, 0);
        Check(Clock(day, "９：０７") == day.Date.AddHours(9).AddMinutes(7) && Clock(day, "907") == Clock(day, "09:07")
            && Clock(day, "24:00") == null && Clock(day, "9:1") == null, "clock parse");
        Check(DefaultTime(day, day.Date.AddHours(23).AddMinutes(53)).Day == day.Day, "late draft");
        Check(Lead("０３", 60) == 180 && Lead("365", 1440) == MaxOffset && Lead("366", 1440) == null
            && Lead("0", 1) == null && Lead("999999999999999", 1) == null && Lead("1.5", 60) == null, "custom lead");
        Check(Link("https://example.org/forum") != null && Link("javascript:alert(0)") == null
            && Link("mailto:someone@example.org") == null && IsJob("codex://threads/sample"), "link validation");
        var pacific = TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time");
        foreach (var (local, hours) in new[] { (new DateTime(2026, 3, 8, 12, 0, 0), 23), (new DateTime(2026, 11, 1, 12, 0, 0), 25) })
        {
            Check(Trigger(local, 0, pacific) - Trigger(local, 1440, pacific) == TimeSpan.FromHours(hours), "whole-day DST");
            Check(Trigger(local, 0, pacific) - Trigger(local, 37, pacific) == TimeSpan.FromMinutes(37), "elapsed minutes");
        }
        ChooseDay(new DateTime(2024, 1, 31));
        ChangePage(1);
        Check(activeDate.Day == 29, "short month");
        ChangePage(1);
        Check(activeDate.Day == 31, "preferred day");
        var selected = new DateTime(2024, 1, 31);
        var dates = DateChooser(selected, when => selected = when);
        Click(dates, "下一页");
        Click(dates, "下一页");
        Check(selected == new DateTime(2024, 3, 31), "calendar chooser restores preferred date");
        Click(dates, "  一周后  ");
        Check(selected == new DateTime(2024, 4, 7), "calendar shortcut uses selection");
        DateTime? instant = new DateTime(2026, 12, 31, 23, 50, 0);
        var clock = TimeChooser(instant.Value, when => instant = when);
        Click(clock, "+15 分");
        Check(instant == new DateTime(2027, 1, 1, 0, 5, 0), "time chooser crosses midnight");
        Click(clock, "−15 分");
        Check(instant == new DateTime(2026, 12, 31, 23, 50, 0), "time chooser rewinds date");
        HashSet<int> leads = [37, 0];
        var choices = ReminderChoices(leads, updated => leads = updated, m => m >= 60);
        Click(choices, "5 分");
        Click(choices, "37 分 ×");
        Check(leads.SetEquals([0, 5]) && !Elements<Button>(choices).Single(b => b.Tag as string == "1 小时").IsEnabled,
            "multi-select reminders, custom removal and elapsed presets");
        var future = DateTime.Now.AddHours(2);
        Check(!AddReminder("", "", future, [0]) && !AddReminder("无效链接", "javascript:void(0)", future, [0]) &&
            !AddReminder("过期", null, future, [1440]), "reject invalid quick reminders");
        Check(AddReminder("项目提醒", "codex://threads/sample", future, [0, 5, 1440]) &&
            book.Events.Single().Offsets.SetEquals([0, 5]), "quick reminder retains future offsets");
        var sample = book.Events.Single();
        var alert = new Notice(sample.Start, DateTime.UtcNow, 5, false);
        sample.Pending.Add(alert);
        var card = ReminderCard([(sample, alert)]);
        Layout(card);
        Click(card, "5 分钟后");
        Check(sample.Pending.Single().SnoozeUtc.HasValue && !sample.IsDone(sample.Start), "reminder snooze keeps calendar item open");
        Click(ReminderCard([(sample, sample.Pending.Single())]), "知道了");
        Check(sample.Pending.Count == 0 && !sample.IsDone(sample.Start), "acknowledgement only clears notice");
        book.Events.Clear();
        foreach (int motif in Enumerable.Range(0, 4)) Layout(PaperStyles(motif, _ => { }));
        var monthly = new Entry { Start = activeDate, Cycle = 4 };
        Check(monthly.Next(activeDate.AddDays(1)) == new DateTime(2024, 5, 31), "31st skips April");
        var weekly = new Entry();
        weekly.Prepare(new DateTime(2026, 3, 7), 2, true, [0], day.AddYears(-2).ToUniversalTime());
        Check(weekly.Start.Day == 9 && weekly.Next(weekly.Start).Hour == 9, "weekend start, all day");

        var utc = day.ToUniversalTime();
        // Build 42, M04. A deadline may have passed since the most recent poll.
        // Test both the running session and a fresh copy read from the on-disk store.
        foreach (int delta in new[] { -1, 0, 60 })
        {
            var eventItem = new Entry { Title = "提前完成", Start = day, SinceUtc = utc.AddMinutes(-10) };
            book = new Book { Events = [eventItem] };
            eventItem.Toggle(day, utc.AddMinutes(-5));
            var poll = utc.AddSeconds(delta);
            bool changed = eventItem.Collect(poll, null, false);
            Check(changed == (delta >= 0) && eventItem.Pending.Count == 0, $"completed poll at {delta}s");
            if (delta >= 0)
            {
                Check(Save(), "save completed deadline");
                var saved = Read().Events.Single();
                Check(saved.Delivered.SetEquals([Token(day, 0)]) && saved.SinceUtc == poll, "persist completed receipt");
            }
            eventItem.Toggle(day, utc.AddSeconds(61));
            Check(Save(), "save reopened deadline");
            var reboot = Read().Events.Single();
            eventItem.Collect(utc.AddMinutes(2), poll, false);
            reboot.Collect(utc.AddMinutes(2), null, true);
            Check(!reboot.IsDone(day) && eventItem.Pending.Count == 0 && reboot.Pending.Count == 0,
                $"reopen between polls at {delta}s must not replay");
        }
        var daily = new Entry
        {
            Title = "每日练习",
            Start = day,
            SinceUtc = utc.AddHours(-1),
            Cycle = 1,
            Offsets = [0, 37]
        };
        var tomorrow = day.AddDays(1);
        var nextUtc = tomorrow.ToUniversalTime();
        daily.Toggle(tomorrow, utc.AddMinutes(-40));
        daily.Toggle(tomorrow, nextUtc.AddMinutes(-36));
        Check(daily.Delivered.SetEquals([Token(tomorrow, 37)]) && daily.SinceUtc == utc.AddHours(-1),
            "reopen consumes only the elapsed lead of its own occurrence");
        book = new Book { Events = [daily] };
        Check(Save(), "save partially elapsed series");
        daily = Read().Events.Single();
        daily.Collect(nextUtc.AddMinutes(-35), null, true);
        Check(daily.Pending.Count == 1 && daily.Pending[0].When == day && daily.Pending[0].Missed,
            "recover genuinely missed earlier day");
        daily.Pending.Clear();
        daily.Collect(nextUtc, nextUtc.AddMinutes(-35), false);
        Check(daily.Pending.Single().When == tomorrow && daily.Pending.Single().Lead == 0,
            "reopened recurrence keeps on-time reminder");
        daily.Pending.Clear();
        daily.Collect(day.AddDays(2).ToUniversalTime().AddMinutes(-37), nextUtc, false);
        Check(daily.Pending.Single().When == day.AddDays(2) && daily.Pending.Single().Lead == 37,
            "next recurrence keeps advance reminder");
        var boundary = new Entry { Title = "边界", Start = day, SinceUtc = utc.AddHours(-1), Offsets = [0, 5] };
        boundary.Toggle(day, utc.AddMinutes(-10));
        boundary.Toggle(day, utc.AddMinutes(-5));
        Check(boundary.Delivered.SetEquals([Token(day, 5)]) && boundary.Collect(utc, null, false) &&
            boundary.Pending.Single().Lead == 0, "exact reopening deadline consumes only elapsed offsets");

        var series = new Entry { Start = day, Cycle = 1, SinceUtc = utc.AddHours(-25), Offsets = [0, 15, 1440], Title = "多日提醒" };
        var wake = utc.AddDays(2).AddMinutes(90);
        Check(series.Collect(wake, null, true) && series.Pending.Count == 4 && series.Delivered.Count == 10
            && series.Pending.All(c => c.Missed), "shutdown recovery and coalescing");
        Check(!series.Collect(wake, null, true), "no duplicates");
        series.Toggle(day);
        series.Prepare(day.AddHours(1), 1, false, [37, 2880], wake);
        Check(series.IsDone(day) && !series.IsDone(day.AddDays(1)) && series.Pending.Count == 0, "per-day completion and reschedule");

        var postponed = new Entry { Title = "稍后", Start = day, SinceUtc = utc.AddHours(-1), Offsets = [0, 5] };
        postponed.Collect(utc.AddMinutes(-5), null, false);
        postponed.Pending[0] = postponed.Pending[0] with { SnoozeUtc = utc.AddMinutes(5) };
        postponed.Collect(utc, null, true);
        Check(postponed.Pending.Single().SnoozeUtc == utc.AddMinutes(5), "snooze wins");
        var past = new Entry { Title = "已完成", Start = day, SinceUtc = utc.AddMinutes(-5) };
        past.Toggle(day);
        past.Collect(utc.AddMinutes(1), null, false);
        past.Toggle(day);
        var expired = new Entry { Title = "迟建", Start = day, SinceUtc = utc.AddSeconds(37) };
        Check(!expired.Collect(utc.AddMinutes(1), null, false), "past creation should not notify");
        var staleDraft = new Entry { Start = day, SinceUtc = utc.AddMinutes(-1) };
        staleDraft.Prepare(day, 0, false, [0], utc.AddSeconds(1), creating: true);
        Check(staleDraft.Offsets.Count == 0 && !staleDraft.Collect(utc.AddMinutes(1), null, true),
            "a new draft that expired before saving must be record-only");
        book = new Book { Events = [postponed, past] };
        Check(Save(), "save");
        book = Read();
        var resumed = book.Events[0];
        resumed.Collect(utc.AddMinutes(5), null, true);
        Check(resumed.Pending.Single().SnoozeUtc == null && resumed.Pending.Single().FireUtc == utc.AddMinutes(5), "snooze across restart");
        Check(!book.Events[1].Collect(utc.AddMinutes(10), null, true) && book.Events[1].Pending.Count == 0,
            "reopening a completed event after trigger must not replay on restart");

        // Build 42, M03. Retain the original task ID across detached/reloaded objects.
        // A task with a newer schedule must not be stolen by a same-title restoration.
        var originalBook = book;
        book = new Book();
        var undoSource = new Note { Text = "复核材料" };
        var scheduled = new Entry { Title = undoSource.Title, Start = day, Task = true, NoteId = undoSource.Id, Offsets = [] };
        book.Notes.Add(undoSource);
        Attach(scheduled);
        var checkList = book.Tasks.Single();
        var taskId = checkList.Id;
        var attachmentId = Guid.NewGuid();
        var child = new Row { Title = "核对附件" };
        checkList.Cargo.Add(attachmentId);
        checkList.Steps.Add(child);
        RemoveNote(undoSource);
        book = Read();
        Check(book.Tasks.Single().EventId == null && ProtectedIds().Contains(attachmentId), "detached checklist is protected");
        UndoNote();
        book = Read();
        Check(book.Tasks.Count == 1 && book.Tasks[0].Id == taskId && book.Tasks[0].EventId == scheduled.Id &&
            book.Tasks[0].Steps.Single().Id == child.Id && book.Tasks[0].Cargo.SequenceEqual([attachmentId]),
            "undo after deferred sync reuses checklist, child and cargo");
        var originalTask = book.Tasks.Single();
        var originalEvent = book.Events.Single();
        originalEvent.Toggle(day, utc.AddMinutes(-20));
        Check(originalTask.Checked, "restored event updates task");
        ToggleItem(originalTask);
        Check(!originalEvent.IsDone(day) && !Read().Events.Single().IsDone(day), "restored task reopens event");
        Remember("", null);
        RemoveNote(book.Notes.Single());
        var replacement = new Entry { Title = scheduled.Title, Start = day, Task = true, Offsets = [] };
        Attach(replacement, originalTask);
        UndoNote();
        book = Read();
        Check(book.Tasks.Count == 2 && book.Tasks.Count(t => t.EventId == scheduled.Id) == 1 &&
            book.Tasks.Single(t => t.Id == taskId) is { } kept && kept.EventId == replacement.Id &&
            kept.Cargo.SequenceEqual([attachmentId]) && kept.Steps.Single().Id == child.Id,
            "undo must not replace newer link or merge equal titles");
        var restored = book.Tasks.Single(t => t.EventId == scheduled.Id);
        RemoveNote(book.Notes.Single());
        var changedMind = new Entry { Title = scheduled.Title, Start = day, Task = true, Offsets = [] };
        Attach(changedMind, restored);
        Detach(changedMind);
        UndoNote();
        var afterChange = Read();
        Check(afterChange.Tasks.Single(t => t.Id == restored.Id).EventId == null &&
            afterChange.Tasks.Count(t => t.EventId == scheduled.Id) == 1,
            "undo does not reclaim a task after explicit scheduling changes");
        book = originalBook;
        var note = new Note { Text = " \n  阅读笔记  \n补上笔记", Link = "https://example.org" };
        var linked = new Entry { Title = note.Title, NoteId = note.Id, Task = true, Start = day };
        book.Notes.Add(note);
        Attach(linked);
        var task = book.Tasks.Single();
        var cargo = Guid.NewGuid();
        task.Cargo.Add(cargo);
        task.Steps.Add(new Row { Title = "查阅资料" });
        note.Text = "新标题";
        UpdateNote(note);
        Check(task.Title == "新标题" && linked.Link == note.Link && ProtectedIds().Contains(cargo), "linked title and cargo");
        RemoveNote(note);
        Check(task.EventId == null && !book.Events.Contains(linked), "note delete detaches checklist");
        UndoNote();
        Check(book.Tasks.Single() == task && task.Event == linked && task.Steps.Count == 1 && task.Cargo.Contains(cargo),
            "note undo reattaches original checklist");
        linked.Toggle(day);
        Check(task.Checked, "calendar to task completion");
        linked.Toggle(day);
        Check(!task.Checked, "undo completion");
        task.Star = true;
        var middle = new Item { Title = "中间" };
        var last = new Item { Title = "重要", Star = true };
        book.Tasks.AddRange([middle, last]);
        filter = 2;
        MoveTask(last, task);
        Check(book.Tasks.SequenceEqual([last, middle, task]), "preserve filtered slots");
        UndoTask();
        filter = 0;
        Indent(middle);
        Check(task.Steps.Last().Id == middle.Id && book.Tasks.Count == 2, "indent");
        UndoTask();
        Check(book.Tasks.SequenceEqual([task, middle, last]), "undo indent");
        for (int i = 0; i < 11; i++)
        {
            var extra = new Note { Text = "备忘 " + i };
            book.Notes.Add(extra);
            RemoveNote(extra);
        }
        Check(removed.Count == 10 && removed[0].Note.Text == "备忘 1", "restore queue limit");
        book.Wishes.Add(new Wish { Title = "去散步", Memo = "待晴天", Done = true });
        Save();
        book = Read();
        Check(book.Wishes.Single().Done && book.Tasks.Count == 3 && book.Events.Count == 3, "wish isolation and reload");
        foreach (var page in new[] { 0, 1, 2 })
        {
            mode = section = page;
            Layout(Calendar());
            Layout(Todos());
        }
        Layout(Notes());
        Layout(Settings());
        mode = section = filter = 0;
        ChooseDay(DateTime.Today);
        refreshCalendar = refreshTasks = refreshNotes = null;
        selectedNote = null;
        activeTask = null;
        removed.Clear();
        book = new();
        var broken = new Book { Tasks = [task, task] };
        Hub.Save(FileName, broken);
        var path = Path.Combine(Hub.Root, FileName);
        var bytes = File.ReadAllBytes(path);
        try { Read(); throw new InvalidOperationException("Planner: invalid file accepted"); }
        catch (InvalidDataException) { }
        Check(bytes.SequenceEqual(File.ReadAllBytes(path)), "corrupt file preservation");
        File.Delete(path);
        // An existing directory at the file path simulates a failed rename without
        // changing permissions. After retry both edits must be present on disk.
        Directory.CreateDirectory(path);
        book.Notes.Add(new Note { Text = "写入受阻" });
        Check(!Save() && dirty && !blocked && error != null, "save failure is retryable");
        book.Notes.Add(new Note { Text = "保留新输入" });
        Directory.Delete(path);
        Check(Save() && !dirty && error == null && Read().Notes.Count == 2, "save retry");
        File.Delete(path);
        book = new();
    }
}
