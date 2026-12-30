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
            var button = Elements<Button>(root).Single(b => b.Content as string == title);
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        }

        // Exercise the real WPF controls with no mouse, clipboard, or notifications.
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
        var monthly = new Entry { Start = activeDate, Cycle = 4 };
        Check(monthly.Next(activeDate.AddDays(1)) == new DateTime(2024, 5, 31), "31st skips April");
        var weekly = new Entry();
        weekly.Prepare(new DateTime(2026, 3, 7), 2, true, [0], day.AddYears(-2).ToUniversalTime());
        Check(weekly.Start.Day == 9 && weekly.Next(weekly.Start).Hour == 9, "weekend start, all day");

        var utc = day.ToUniversalTime();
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
