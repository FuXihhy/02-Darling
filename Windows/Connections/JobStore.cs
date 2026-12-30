using System.Diagnostics;
using System.Threading;

namespace Darling;

// Antigravity may publish "running" before updating its last input timestamp.
// Follow a run from first observation and freeze its end on the first terminal poll.
internal sealed class TurnClock
{
    sealed record Interval(string Key, DateTime Observed, DateTime? Input, DateTime? Start,
        DateTime? End, bool Estimated, DateTime LastSeen);
    readonly Dictionary<string, Interval> spans = new();

    public List<Job> Apply(List<Job> items, DateTime now)
    {
        foreach (var key in spans.Where(kv => (now - kv.Value.LastSeen).TotalSeconds > 90 && !items.Any(i => i.Id == kv.Key))
            .Select(kv => kv.Key).ToList()) spans.Remove(key);
        return items.Select(job => Resolve(job, now)).ToList();
    }
    Job Resolve(Job job, DateTime now)
    {
        if (!job.Agy || job.State == JobState.状态未知) return job;
        var old = spans.GetValueOrDefault(job.Id);
        DateTime? input = job.Start <= now ? job.Start : null;
        bool backfill = old?.Estimated == true && input != null && input != old.Input &&
            Math.Abs((input.Value - old.Observed).TotalSeconds) <= 6;
        Interval span;
        if (old != null && old.End == null && (backfill || input == old.Input || input == null || input <= old.Observed))
        {
            span = old;
            if (old.Estimated && input != null) span = span with { Input = input };
            if (backfill) span = span with { Start = input < old.Observed ? input : old.Observed, Estimated = false };
        }
        else if (old?.End != null && job.Finished && old.Input == input) span = old;
        else
        {
            bool fresh = input is DateTime start && (now - start).TotalSeconds <= 6 && input > (old?.End ?? DateTime.MinValue);
            bool estimate = !job.Finished && !fresh;
            span = new(estimate ? "observed-" + now.Ticks : job.Turn, now, input, estimate ? now : input, null, estimate, now);
        }
        if (job.Finished && span.End == null)
        {
            if (job.End >= (span.Start ?? DateTime.MinValue) && job.End <= now) span = span with { End = job.End };
            else if (old != null && old.End == null) span = span with { End = now };
            else return job;
        }
        spans[job.Id] = span with { LastSeen = now };
        return job with
        {
            Start = span.Start,
            End = span.End,
            Turn = span.Key,
            Estimated = span.Estimated,
            Updated = span.End ?? (span.Observed > job.Updated ? span.Observed : job.Updated),
            State = job.Updated == DateTime.MinValue && (now - span.Observed).TotalMinutes > 30 ? JobState.状态未知 : job.State
        };
    }
}

internal static partial class Connect
{
    sealed class Preferences
    {
        public bool Codex { get; set; }
        public bool Agy { get; set; }
        public bool Names { get; set; } = true;
        public bool Float { get; set; } = true;
        public bool Collapsed { get; set; }
        public int Retain { get; set; } = 5;
        public Provider Source { get; set; }
        public Dictionary<Provider, ModelProfile> Profiles { get; set; } = [];
        public bool Draft { get; set; }
        internal ModelProfile Profile(Provider kind) => Profiles.GetValueOrDefault(kind) ?? ModelProfile.Default(kind);
    }
    static Preferences prefs = new();
    const string FileName = "connections-v1.json";
    static bool stopped, hidden, blocked;
    internal static readonly int[] Minutes = [0, 1, 5, 15, 30];
    public static string? CodexPath => Hub.Testing ? null : ChatCLI.Executable("codex", prefs.Profile(Provider.Codex).Tool);
    public static bool DraftEnabled => prefs.Draft;

    static void Save()
    {
        if (blocked) { Hub.Say("连接设置文件损坏，当前调整仅本次有效。"); return; }
        try { Hub.Save(FileName, prefs); }
        catch { Hub.Say("无法写入连接设置，请检查本地数据文件夹。"); }
    }
    public static void Restore()
    {
        try
        {
            var saved = Hub.Load(FileName, new Preferences());
            if (!Enum.IsDefined(saved.Source) || saved.Profiles == null ||
                saved.Profiles.Any(kv => !Enum.IsDefined(kv.Key) || kv.Value?.Model == null || kv.Value.Tool == null || kv.Value.Endpoint == null))
                throw new InvalidDataException();
            if (!Minutes.Contains(saved.Retain)) saved.Retain = 5;
            prefs = saved;
        }
        catch { blocked = true; Hub.Say("连接设置无法读取，已保留原文件并关闭连接。"); }
        Tick();
    }
    public static void Shutdown()
    {
        stopped = true;
        FlushFoldPreference();
        foreach (var source in sources) source.Stop();
        EndFold();
        floatWindow?.Close();
        ResetChat();
        draftWindow?.Close();
        reminderWindow?.Close();
    }

    sealed class Source(bool agy)
    {
        public string Name => agy ? "Antigravity" : "Codex";
        public bool Enabled => agy ? prefs.Agy : prefs.Codex;
        public List<Job> Rows = [];
        public string? Error;
        public DateTime? Last;
        DateTime next;
        JobIndex index = new(agy ? JobIndex.AgyHome : JobIndex.CodexHome);
        TurnClock clock = new();
        CancellationTokenSource? pending;
        public void Stop()
        {
            pending?.Cancel();
            pending = null;
            Rows = [];
            Error = null;
            Last = null;
            next = DateTime.MinValue;
            index = new(agy ? JobIndex.AgyHome : JobIndex.CodexHome);
            clock = new();
        }
        public async void Poll(bool force)
        {
            if (stopped || Hub.Testing || !Enabled || pending != null || !force && DateTime.UtcNow < next) return;
            using var request = new CancellationTokenSource();
            pending = request;
            var db = index;
            List<Job> items;
            try
            {
                items = await Task.Run(() => agy ? db.Antigravity(DateTime.UtcNow, request.Token) : db.Codex(DateTime.UtcNow, request.Token));
            }
            catch (Exception ex)
            {
                if (request.IsCancellationRequested) return;
                Error = Name + (ex switch
                {
                    FileNotFoundException => " 未找到本机会话索引，请先运行一次对话。",
                    InvalidDataException => " 索引格式不兼容，已暂停判断状态。",
                    _ => " 索引暂不可读，将自动重试。"
                });
                pending = null;
                Rows = [];
                Last = null;
                next = DateTime.UtcNow.AddSeconds(15);
                Refresh();
                return;
            }
            if (request.IsCancellationRequested) return;
            DateTime now = DateTime.UtcNow;
            if (agy) items = clock.Apply(items, now);
            string? change = Changes(Rows, items, Last, now);
            pending = null;
            Last = now;
            Rows = items;
            Error = null;
            next = now.AddSeconds(3);
            Refresh();
            if (prefs.Names && Hub.ShareWork && !Hub.Presenting)
                foreach (var job in items.Where(j => !j.Estimated && !j.IncompleteName && j.State != JobState.状态未知 &&
                    j.Start != null && (j.Active || j.Waiting > 0)))
                    Hub.ObserveJob(Name, job.Project, job.Start!.Value.ToLocalTime());
            if (change != null) Hub.JobChanged(change);
        }
    }
    static readonly Source[] sources = [new(false), new(true)];
    static Job[] current = [];
    static Job[] cards = [];
    static string? Changes(List<Job> old, List<Job> fresh, DateTime? last, DateTime now)
    {
        if (last is not DateTime stamp || (now - stamp).TotalSeconds is < 0 or > 30) return null;
        var events = new HashSet<string>();
        foreach (var job in fresh)
        {
            var before = old.FirstOrDefault(j => j.Id == job.Id);
            bool same = before?.Turn == job.Turn;
            if (same && before!.Finished) continue;
            if (same && job.Waiting > 0 && job.Questions > before!.Questions) { events.Add("waiting"); continue; }
            if (job.Event is not string kind || job.Updated < stamp.AddSeconds(-10) || job.Updated > now.AddMinutes(1)) continue;
            if (!same && job.Waiting > 0) { events.Add("waiting"); continue; }
            if (same && (before!.Event == kind || kind == "running" && before.Questions > 0)) continue;
            if (job.Finished && job.End == null && before?.Active != true && before?.State != JobState.等待确认) continue;
            events.Add(kind);
        }
        return new[] { "waiting", "error", "completed", "running" }.FirstOrDefault(events.Contains);
    }
    static int Rank(Job row, DateTime now) => row.Waiting > 0 ? 0 :
        row.Finished && row.End is DateTime end && now >= end && (now - end).TotalMinutes < prefs.Retain ? 1 : row.Active ? 2 : 3;
    static void Refresh()
    {
        DateTime now = DateTime.UtcNow;
        current = sources.Where(s => s.Enabled && s.Last is DateTime stamp && (now - stamp).TotalSeconds is >= -1 and <= 30)
            .SelectMany(s => s.Rows).OrderBy(j => Rank(j, now)).ThenByDescending(j => j.Updated).ThenBy(j => j.Id).ToArray();
        cards = current.TakeWhile(j => Rank(j, now) < 3).ToArray();
        updatePage?.Invoke();
        ShowFloat();
    }
    public static void Tick()
    {
        if (stopped) return;
        foreach (var source in sources) source.Poll(false);
        if (current.Length > 0) Refresh();
    }
    static void ChangeSource(int index, bool on)
    {
        if (index == 0) prefs.Codex = on; else prefs.Agy = on;
        if (!on)
        {
            EndFold();
            reminderWindow?.Close();
            Hub.ForgetWork();
        }
        Save();
        sources[index].Stop();
        PrivacyChanged();
        Refresh();
        sources[index].Poll(true);
    }
    public static void SetHidden(bool value)
    {
        hidden = value;
        if (value)
        {
            PrivacyChanged();
            CloseChat();
            draftWindow?.Close();
            reminderWindow?.Close();
        }
        ShowFloat();
    }
    static bool foldPreferencePending;
    static void FlushFoldPreference()
    {
        if (!foldPreferencePending) return;
        foldPreferencePending = false;
        Save();
    }
    public static void ToggleFloat()
    {
        prefs.Collapsed = !prefs.Collapsed;
        // Save includes a durable disk flush. Coalesce reversals and only
        // commit the final preference once the transition is off screen.
        foldPreferencePending = true;
        if (TryFold()) return;
        ShowFloat();
        FlushFoldPreference();
    }
    public static string? Badge
    {
        get
        {
            if (!prefs.Float || cards.Length == 0 || hidden || Hub.Presenting || !Hub.PetVisible) return null;
            var parts = new List<string>();
            void Count(string text, int count) { if (count > 0) parts.Add(text + " " + count); }
            Count("…", cards.Count(j => j.Active));
            Count("✓", cards.Count(j => j.State == JobState.本轮结束));
            Count("?", cards.Sum(j => j.Questions));
            Count("!", cards.Count(j => j.State is JobState.等待确认 or JobState.失败 or JobState.中断));
            return parts.Count == 0 ? null : string.Join("   ", parts);
        }
    }
    internal static Job[] LocalJobs => Hub.ShareWork && !Hub.Presenting ? current : [];
    internal static bool NamedJobs => prefs.Names;
    internal static string JobDetail(Job job)
    {
        var title = prefs.Names ? Short(job.Project == "未分组" ? job.Title : job.Project) : "";
        return (title.Length > 0 ? title : job.Source) + " · " + (job.Questions > 0 ? "有问题等你回答" : job.State.ToString());
    }
    static string WorkLine(Job job, bool named)
    {
        string label = named && !job.IncompleteName ? Short(job.Project == "未分组" ? job.Title : job.Project) : "";
        return job.Source + " · " + job.State + (job.Questions > 0 ? " · 待答 " + job.Questions : "")
            + (label.Length == 0 ? "" : " · " + label);
    }
    public static string? Summary(bool names)
    {
        if (!Hub.ShareWork || Hub.Presenting) return null;
        var now = DateTime.UtcNow;
        var lines = current.Where(j => j.Active || j.Waiting > 0 || j.Finished && (now - j.End)?.TotalSeconds is >= 0 and <= 300)
            .Take(8).Select(job => WorkLine(job, prefs.Names && names));
        string summary = string.Join("\n", lines);
        return summary.Length == 0 ? null : summary;
    }
    public static string? JobName(string id)
    {
        var job = current.FirstOrDefault(j => j.Id == id || j.Link == id);
        return job == null ? null : job.Label(prefs.Names && !Hub.Presenting) + " · " + job.State;
    }
    public static void OpenJob(string id)
    {
        if (Hub.Testing) return;
        try
        {
            if (id == Job.AgyLink || id.StartsWith("antigravity:") && Guid.TryParseExact(id["antigravity:".Length..], "D", out _))
            {
                string[] roots = [Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs"),
                    Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles)];
                string? tool = roots.Select(root => Path.Combine(root, "Antigravity", "Antigravity.exe")).FirstOrDefault(File.Exists);
                if (tool == null) { Ui.Info("未找到 Antigravity，请确认应用已安装。"); return; }
                Process.Start(new ProcessStartInfo(tool) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(tool)! });
                return;
            }
            const string prefix = "codex://threads/";
            if (id.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) id = id[prefix.Length..];
            if (!Job.Valid(id)) { Ui.Info("本地会话地址无效。"); return; }
            Process.Start(new ProcessStartInfo(prefix + id) { UseShellExecute = true });
        }
        catch { Ui.Info("无法打开本地会话，请检查应用是否已安装。"); }
    }
}
