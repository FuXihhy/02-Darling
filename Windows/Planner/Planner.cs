using System.Globalization;
using System.Text;
using System.Text.Json.Serialization;
using System.Windows.Threading;

namespace Darling;

internal static partial class Planner
{
    // A single atomic file keeps links and their owners in the same transaction.
    private const string FileName = "planner-v1.json";
    private sealed class Book
    {
        [JsonRequired] public int Version { get; set; } = 1;
        [JsonRequired] public List<Note> Notes { get; set; } = [];
        [JsonRequired] public List<Entry> Events { get; set; } = [];
        [JsonRequired] public List<Item> Tasks { get; set; } = [];
        [JsonRequired] public List<Wish> Wishes { get; set; } = [];
        public bool Spell { get; set; }
        public bool ConfirmDeletion { get; set; } = true;

        public void Validate()
        {
            static bool Unique(IEnumerable<Guid> ids)
            {
                var set = new HashSet<Guid>();
                return ids.All(id => id != Guid.Empty && set.Add(id));
            }
            var noteIds = Notes.Select(n => n.Id).ToHashSet();
            var linked = Tasks.Where(t => t.EventId != null).Select(t => t.EventId!.Value).ToList();
            if (Version != 1 || !Unique(Notes.Select(n => n.Id)) || !Unique(Events.Select(e => e.Id))
                || !Unique(Tasks.Select(t => t.Id).Concat(Tasks.SelectMany(t => t.Steps.Select(s => s.Id))))
                || !Unique(linked) || !Unique(Events.Where(e => e.NoteId.HasValue).Select(e => e.NoteId!.Value))
                || !Unique(Wishes.Select(w => w.Id)) || Wishes.Any(w => string.IsNullOrWhiteSpace(w.Title) || w.Memo == null)
                || Tasks.Any(t => string.IsNullOrWhiteSpace(t.Title) || t.Detail == null || t.Cargo == null
                    || t.Steps.Any(s => string.IsNullOrWhiteSpace(s.Title)))
                || !linked.ToHashSet().SetEquals(Events.Where(e => e.Task).Select(e => e.Id))
                || Notes.Any(n => n.Text == null || !n.HasContent || n.Paper is < 0 or > 3 || n.Width <= 0 || n.Height <= 0)
                || Events.Any(e => e.Start.Year is < 2 or > 9998 || e.Cycle is < 0 or > 4 || e.Category is < 0 or > 3
                    || e.Offsets.Any(m => m is < 0 or > MaxOffset) || e.Completed == null || e.Delivered == null
                    || e.Pending == null || e.Pending.Any(p => p == null) || string.IsNullOrWhiteSpace(e.Title)
                    || e.NoteId is Guid id && !noteIds.Contains(id)))
                throw new InvalidDataException("不是可读取的日历与备忘录文件。");
        }
    }
    private class Row
    {
        [JsonRequired] public Guid Id { get; set; } = Guid.NewGuid();
        public string Title { get; set; } = "";
        public bool Done { get; set; }
    }
    private sealed class Item : Row
    {
        public string Detail { get; set; } = "";
        public bool Star { get; set; }
        public List<Row> Steps { get; set; } = [];
        public List<Guid> Cargo { get; set; } = [];
        public Guid? NoteId { get; set; }
        public Guid? EventId { get; set; }
        public string? Job { get; set; }
        [JsonIgnore] public Entry? Event => book.Events.FirstOrDefault(e => e.Id == EventId);
        [JsonIgnore] public bool Checked => Event is Entry e ? e.IsDone(e.Next(DateTime.Today)) : Done;
    }
    private sealed class Wish : Row
    {
        public string Memo { get; set; } = "";
    }
    private sealed class Note
    {
        [JsonRequired] public Guid Id { get; set; } = Guid.NewGuid();
        public string Text { get; set; } = "";
        public DateTime Edited { get; set; } = DateTime.Now;
        public string? Link { get; set; }
        public bool Star { get; set; }
        public int Paper { get; set; }
        public bool Pinned { get; set; }
        public double? Left { get; set; }
        public double? Top { get; set; }
        public double Width { get; set; } = 316;
        public double Height { get; set; } = 236;
        [JsonIgnore] public bool HasContent => Link != null || !string.IsNullOrWhiteSpace(Text);
        [JsonIgnore]
        public string Title => Shorten(Text.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries |
            StringSplitOptions.TrimEntries).FirstOrDefault() ?? "新备忘", 90);
        [JsonIgnore] public Entry? Event => book.Events.FirstOrDefault(e => e.NoteId == Id);
    }

    private static Book book = new();
    private static bool blocked, dirty, quitting;
    private static string? error;
    private static DateTime? lastPoll;
    private static readonly DispatcherTimer delay = new() { Interval = TimeSpan.FromMilliseconds(350) };
    private static readonly List<Guid> draftCargo = [];
    private static readonly HashSet<Guid> undoCargo = [];
    private static Book Read()
    {
        var data = Hub.Load(FileName, new Book());
        data.Validate();
        return data;
    }
    public static void Restore()
    {
        delay.Tick += (_, _) => Save();
        try { book = Read(); }
        catch (Exception ex)
        {
            blocked = true;
            error = $"无法读取日历、备忘录与待办。原文件已保留，请检查 {Path.Combine(Hub.Root, FileName)}\n{ex.Message}";
            Hub.Say("无法读取本地记录，已保留原文件。");
            return;
        }
        restoredNotices.UnionWith(book.Events.SelectMany(e => e.Pending).Where(n => n.SnoozeUtc == null));
        selectedNote = book.Notes.OrderByDescending(n => n.Edited).FirstOrDefault();
        foreach (var n in book.Notes.Where(n => n.Pinned)) Pin(n, false);
        Tick();
    }
    private static void Changed()
    {
        dirty = true;
        delay.Stop();
        delay.Start();
    }
    private static bool Save()
    {
        delay.Stop();
        if (blocked) return false;
        try
        {
            Hub.Save(FileName, book);
            dirty = false;
            error = null;
            return true;
        }
        catch (Exception ex)
        {
            if (error == null) Hub.Say("日历与备忘录保存失败，正在等待重试。");
            error = $"保存失败，请检查磁盘空间和写入权限。{ex.Message}";
            dirty = true;
            return false;
        }
    }
    public static void Shutdown()
    {
        delay.Stop();
        if (dirty && !Save()) throw new IOException(error);
        quitting = true;
        reminder?.Close();
        foreach (var pin in pins.Values.ToList()) pin.Close();
    }
    public static List<(DateTime When, string Title, bool Done)> Agenda(DateTime day) =>
        On(day).Select(e => (e.At(day)!.Value, e.Title, e.IsDone(day))).ToList();
    public static List<(DateTime When, string? Title, bool AllDay)> ShareAgenda(DateTime day) =>
        On(day).Where(e => !e.IsDone(day) && e.Offsets.Count != 0 && (e.AllDay || e.At(day) >= DateTime.Now)
            && !e.Pending.Any(p => p.When.Date == day.Date)).OrderBy(e => e.At(day))
        .Select(e => (e.At(day)!.Value, e.NoteId != null || IsJob(e.Link) ? null : e.Title, e.AllDay)).ToList();
    private static IEnumerable<Entry> On(DateTime day) => book.Events.Where(e => e.At(day) != null)
        .OrderByDescending(e => e.AllDay).ThenBy(e => e.At(day));
    public static HashSet<Guid> ProtectedIds() =>
        blocked || (dirty && error != null) ? Cargo.Items().Select(c => c.Id).ToHashSet() :
        book.Tasks.SelectMany(t => t.Cargo).Concat(draftCargo).Concat(undoCargo).ToHashSet();
    public static void LinkJob(Guid taskId, string jobId)
    {
        var task = book.Tasks.FirstOrDefault(t => t.Id == taskId);
        if (blocked || task == null) return;
        task.Job = jobId;
        Save();
        refreshTasks?.Invoke();
    }
    private static bool Matches(string? text, string query) =>
        text?.Contains(query.Trim(), StringComparison.CurrentCultureIgnoreCase) == true;
    private static string Shorten(string value, int max)
    {
        if (value.Length <= max) return value;
        int stop = char.IsHighSurrogate(value[max - 1]) ? max - 1 : max;
        return value[..stop] + "…";
    }

    private const int MaxOffset = 365 * 1440;
    private static readonly string[] Categories = ["日常", "计划", "工作", "纪念"];
    private static readonly string[] Cycles = ["不重复", "每天", "工作日", "每周", "每月"];
    private static string Token(DateTime when, int lead) => $"{when.Date.Ticks}/{lead}";
    private sealed record Notice(DateTime When, DateTime FireUtc, int? Lead, bool Missed, DateTime? SnoozeUtc = null);
    private sealed class Entry
    {
        [JsonRequired] public Guid Id { get; set; } = Guid.NewGuid();
        public string Title { get; set; } = "";
        public DateTime Start { get; set; }
        public bool AllDay { get; set; }
        public int Cycle { get; set; }
        public int Category { get; set; }
        public string? Link { get; set; }
        public Guid? NoteId { get; set; }
        public bool Task { get; set; }
        public HashSet<int> Offsets { get; set; } = [0];
        public HashSet<DateTime> Completed { get; set; } = [];
        public HashSet<string> Delivered { get; set; } = [];
        public List<Notice> Pending { get; set; } = [];
        public DateTime SinceUtc { get; set; } = DateTime.UtcNow;

        public DateTime? At(DateTime day)
        {
            if (day.Date < Start.Date) return null;
            bool exists = Cycle switch
            {
                0 => day.Date == Start.Date,
                1 => true,
                2 => day.DayOfWeek is not (DayOfWeek.Sunday or DayOfWeek.Saturday),
                3 => day.DayOfWeek == Start.DayOfWeek,
                4 => day.Day == Start.Day,
                _ => false
            };
            return exists ? DateTime.SpecifyKind(day.Date + (AllDay ? TimeSpan.FromHours(9) : Start.TimeOfDay), DateTimeKind.Unspecified) : null;
        }
        public DateTime Next(DateTime from)
        {
            DateTime start = Cycle == 0 || Start.Date >= from.Date ? Start.Date : from.Date;
            for (int i = 0; i <= 62; i++) if (At(start.AddDays(i)) is DateTime found) return found;
            return Start;
        }
        public bool IsDone(DateTime when) => Completed.Contains(when.Date);

        public void Prepare(DateTime start, int cycle, bool all, HashSet<int> offsets, DateTime utc, bool creating = false)
        {
            start = DateTime.SpecifyKind(start, DateTimeKind.Unspecified);
            if (cycle == 2) while (start.DayOfWeek is DayOfWeek.Saturday or DayOfWeek.Sunday) start = start.AddDays(1);
            if (!creating && Start == start && cycle == Cycle && all == AllDay && Offsets.SetEquals(offsets)) return;
            if (Start != start || cycle != Cycle || all != AllDay)
            {
                if (cycle != Cycle || start.Date != Start.Date) Completed.Clear();
                Pending.Clear();
                Delivered.Clear();
                Start = start;
                Cycle = cycle;
                AllDay = all;
            }
            if (cycle == 0)
            {
                var when = At(start)!.Value;
                offsets.RemoveWhere(m => Trigger(when, m) <= utc);
            }
            Offsets = offsets;
            Pending.RemoveAll(n => offsets.Count == 0 || n.Lead.HasValue && !offsets.Contains(n.Lead.Value));
            SinceUtc = utc;
        }

        private DateTime? Consume(DateTime when, int lead, DateTime fromUtc, DateTime nowUtc)
        {
            DateTime fire = Trigger(when, lead);
            if (fire < fromUtc || fire > nowUtc || !Delivered.Add(Token(when, lead))) return null;
            return fire;
        }

        // Iterate the trigger interval shifted by each lead, not all 365 future days per poll.
        public bool Collect(DateTime utc, DateTime? last, bool resuming)
        {
            if (Offsets.Count == 0) return false;
            bool changed = false;
            bool Missed(DateTime fire) => resuming && fire < utc || utc - fire >= TimeSpan.FromMinutes(1);
            for (int i = 0; i < Pending.Count; i++)
                if (Pending[i].SnoozeUtc is DateTime due && due <= utc)
                {
                    Pending[i] = new(Pending[i].When, due, null, Missed(due));
                    changed = true;
                }
            var from = last > SinceUtc && last <= utc ? last.Value : SinceUtc;
            foreach (int lead in Offsets.OrderDescending())
            {
                DateTime Day(DateTime time) => lead % 1440 == 0
                    ? time.ToLocalTime().Date.AddDays(lead / 1440) : time.AddMinutes(lead).ToLocalTime().Date;
                DateTime day = Cycle == 0 || Start.Date > Day(from) ? Start.Date : Day(from);
                DateTime end = Day(utc);
                for (; day <= end; day = day.AddDays(1))
                {
                    if (Cycle == 0 && day > Start.Date) break;
                    if (At(day) is not DateTime when) continue;
                    if (Consume(when, lead, from, utc) is not DateTime fire) continue;
                    // A completed occurrence still consumes the trigger. Reopening it after
                    // its deadline must not resurrect a stale notification on restart.
                    changed = true;
                    if (IsDone(day)) continue;
                    int i = Pending.FindIndex(n => n.When == when);
                    if (i >= 0 && (Pending[i].SnoozeUtc.HasValue || Pending[i].FireUtc > fire)) continue;
                    var card = new Notice(when, fire, lead, Missed(fire));
                    if (i == -1) Pending.Add(card); else Pending[i] = card;
                }
            }
            if (changed) SinceUtc = utc;
            return changed;
        }
        public void Toggle(DateTime day, DateTime? nowUtc = null)
        {
            if (At(day) is not DateTime when) return;
            if (IsDone(day))
            {
                // A completion can be undone between polls. Mark only elapsed offsets
                // for this occurrence and keep the poll cursor for missed earlier days.
                DateTime utc = nowUtc ?? DateTime.UtcNow;
                foreach (int lead in Offsets) Consume(when, lead, SinceUtc, utc);
                Completed.Remove(day.Date);
                return;
            }
            Completed.Add(day.Date);
            Pending.RemoveAll(p => p.When.Date == day.Date);
        }
    }

    // Store clock times as local calendar fields, and receipts as UTC instants.
    // A whole-day lead keeps the wall clock across DST. Minutes measure elapsed time.
    internal static DateTime Trigger(DateTime when, int lead, TimeZoneInfo? zone = null)
    {
        zone ??= TimeZoneInfo.Local;
        DateTime local = DateTime.SpecifyKind(when, DateTimeKind.Unspecified);
        if (lead % 1440 == 0) local = local.AddDays(-lead / 1440);
        while (zone.IsInvalidTime(local)) local = local.AddMinutes(1);
        var utc = TimeZoneInfo.ConvertTimeToUtc(local, zone);
        return lead % 1440 == 0 ? utc : utc.AddMinutes(-lead);
    }
    private static int? Lead(string value, int multiplier)
    {
        if (multiplier is not (1 or 60 or 1440)) return null;
        return int.TryParse(value.Trim().Normalize(NormalizationForm.FormKC), NumberStyles.None,
            CultureInfo.InvariantCulture, out int n) && n > 0 && n <= MaxOffset / multiplier ? n * multiplier : null;
    }
    private static DateTime? Clock(DateTime day, string value)
    {
        string input = value.Trim().Normalize(NormalizationForm.FormKC);
        if (!input.Contains(':') && input.Length is 3 or 4) input = input.Insert(input.Length - 2, ":");
        if (!TimeOnly.TryParseExact(input, ["H:mm", "HH:mm"], CultureInfo.InvariantCulture,
            DateTimeStyles.None, out var time)) return null;
        var d = DateTime.SpecifyKind(day.Date + time.ToTimeSpan(), DateTimeKind.Unspecified);
        return TimeZoneInfo.Local.IsInvalidTime(d) ? null : d;
    }
    private static DateTime DefaultTime(DateTime day, DateTime now)
    {
        if (day.Date != now.Date) return day.Date.AddHours(9);
        return day.Date.AddMinutes(Math.Min(1439, ((now.Hour * 60 + now.Minute + 44) / 15) * 15));
    }

    private static Item? Linked(Entry e) => book.Tasks.FirstOrDefault(t => t.EventId == e.Id);
    private static void Attach(Entry e, Item? target = null)
    {
        if (!book.Events.Contains(e)) book.Events.Add(e);
        var row = Linked(e);
        if (!e.Task)
        {
            if (row != null)
            {
                row.Done = row.Checked;
                row.EventId = null;
            }
            return;
        }
        if (row == null)
        {
            row = target ?? new Item { NoteId = e.NoteId };
            if (!book.Tasks.Contains(row)) book.Tasks.Add(row);
            if (row.Done) e.Completed.Add(e.Next(DateTime.Today).Date);
            // Rescheduling the detached task supersedes its old association even
            // if the user cancels the newer schedule before restoring the note.
            for (int i = 0; i < removed.Count; i++)
            {
                var old = removed[i];
                if (old.TaskId == row.Id && old.Event?.Id != e.Id)
                    removed[i] = (old.Note, old.Index, old.Event, null);
            }
            row.EventId = e.Id;
        }
        row.Title = e.Title;
    }
    private static void Detach(Entry e)
    {
        if (Linked(e) is Item row) { row.Done = row.Checked; row.EventId = null; }
        book.Events.Remove(e);
    }
    private static void Toggle(Entry e, DateTime day)
    {
        e.Toggle(day);
        Save();
        DrawReminders();
        RefreshLinkedNote(e);
        refreshTasks?.Invoke();
        refreshCalendar?.Invoke();
        if (e.Offsets.Count > 0) Hub.MarkEvent(e.Id, e.Cycle == 0 ? null : day.Date, e.IsDone(day));
        if (e.IsDone(day)) Hub.Complete(e.Title);
    }
}
