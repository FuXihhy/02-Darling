using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace Darling;

internal static partial class Hub
{
    static readonly string[] tempers = ["自然", "更黏人", "更调皮", "安静陪伴"];
    public static string PetName => string.IsNullOrWhiteSpace(O.Name) ? "Darling" : O.Name.Trim();
    public static string Personality => tempers[O.Temper];
    public static bool ShareWork => O.Mode != 0 && O.Work;
    public static int ShareAgenda => O.Schedule;
    public static bool ChatEnabled => O.Mode == 2;
    sealed class Diary
    {
        public Guid Salt { get; set; } = Guid.NewGuid();
        public Dictionary<int, HashSet<string>> Work { get; set; } = new();
        public Dictionary<int, HashSet<string>> Done { get; set; } = new();
        public string Token(string key) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(Salt + key)));
    }
    static Diary memory = new();
    static bool memoryBlocked;
    static string memoryIssue = "";
    static DateTime observedSince = DateTime.Now;
    static int Today => DateOnly.FromDateTime(DateTime.Today).DayNumber;
    const string diaryFile = "companion-memory.json";
    public static string? MemorySummary
    {
        get
        {
            if (O.Mode == 0 || O.Days == 0 || memoryBlocked) return null;
            var parts = new List<string>();
            if (O.Schedule != 0 && memory.Done.Count > 0) parts.Add($"已完成 {memory.Done.Values.Sum(v => v.Count)} 项日程");
            if (ShareWork && memory.Work.Count > 0) parts.Add($"有 {memory.Work.Values.SelectMany(x => x).Distinct().Count()} 个项目有新进展");
            return parts.Count == 0 ? null : $"近 {O.Days} 天，" + string.Join("，", parts) + "。";
        }
    }

    // The settings pane can count anonymous records. Chat may only describe
    // an observed local day after matching a still-visible, authorized job.
    internal static bool CompletedYesterday(DateTime utcNow)
    {
        if (!ChatEnabled || Presenting || memoryBlocked || O.Days <= 1 || ShareAgenda == 0) return false;
        int today = DateOnly.FromDateTime(utcNow.ToLocalTime()).DayNumber;
        return memory.Done.TryGetValue(today - 1, out var done) && done.Count != 0;
    }
    internal static int? RememberedJobAge(Job job, DateTime utcNow)
    {
        if (!ChatEnabled || Presenting || memoryBlocked || O.Days <= 0 || !ShareWork || !Connect.NamedJobs ||
            job.State != JobState.本轮结束 || job.Estimated || job.IncompleteName || job.Start is not DateTime start ||
            start > utcNow || job.End is DateTime end && (end < start || end > utcNow) ||
            string.IsNullOrWhiteSpace(job.Project) || job.Project == "未分组") return null;
        int day = DateOnly.FromDateTime(start.ToLocalTime()).DayNumber;
        int age = DateOnly.FromDateTime(utcNow.ToLocalTime()).DayNumber - day;
        if (age < 0 || age >= O.Days || !memory.Work.TryGetValue(day, out var observed)) return null;
        return observed.Contains(memory.Token(job.Source + ":" + job.Project.Normalize())) ? age : null;
    }
    static void StoreDiary()
    {
        if (memoryBlocked) return;
        try { Save(diaryFile, memory); memoryIssue = ""; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { memoryIssue = "无法写入近期记忆，原文件未改动。"; }
    }
    static void ResetMemory()
    {
        observedSince = DateTime.Now; DelayAside();
        try
        {
            memory = Load(diaryFile, new Diary());
            if (memory.Done == null || memory.Work == null || memory.Work.Values.Concat(memory.Done.Values).Any(v => v == null)) throw new InvalidDataException();
            SweepMemory();
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Text.Json.JsonException or InvalidDataException)
        {
            memoryBlocked = true; memory = new(); memoryIssue = "无法读取近期记忆。原文件已保留，可手动清除后重试。";
        }
    }
    static void SweepMemory()
    {
        if (memoryBlocked) return;
        bool changed = false;
        foreach (var collection in new[] { memory.Work, memory.Done })
        {
            bool enabled = O.Mode != 0 && (collection == memory.Work ? ShareWork : ShareAgenda > 0);
            foreach (int day in collection.Keys.ToList())
            {
                if (!enabled || day <= Today - O.Days || day > Today || collection[day].Count == 0) { collection.Remove(day); changed = true; }
            }
        }
        if (changed) StoreDiary();
    }
    public static void ForgetWork()
    {
        DismissSpeech(false);
        observedSince = DateTime.Now;
        if (memory.Work.Count > 0) { memory.Work.Clear(); StoreDiary(); }
    }
    static void ClearMemory()
    {
        observedSince = DateTime.Now;
        memoryBlocked = false; memory = new Diary(); StoreDiary(); Connect.PrivacyChanged();
    }
    public static void ObserveJob(string source, string project, DateTime started)
    {
        if (memoryBlocked || O.Days == 0 || !ShareWork || started < observedSince || started > DateTime.Now || started.Date != DateTime.Today ||
           string.IsNullOrWhiteSpace(project) || project == "未分组") return;
        if (!memory.Work.TryGetValue(Today, out var set)) memory.Work.Add(Today, set = new());
        var token = memory.Token(source + ":" + project.Normalize());
        if (set.Add(token)) StoreDiary();
    }
    public static void MarkEvent(Guid id, DateTime? recurrenceDay, bool done)
    {
        if (O.Schedule == 0 || memoryBlocked || O.Mode == 0 || O.Days == 0) return;
        var token = memory.Token(id.ToString("N") + ":" + recurrenceDay?.Date.Ticks);
        if (done)
        {
            if (memory.Done.Values.Any(d => d.Contains(token))) return;
            if (!memory.Done.TryGetValue(Today, out var set)) memory.Done.Add(Today, set = new());
            set.Add(token);
        }
        else foreach (var set in memory.Done.Values) set.Remove(token);
        SweepMemory(); StoreDiary();
    }
    static readonly Dictionary<string, List<(string Key, string Text)>> phrases = ReadLines();
    static Dictionary<string, List<(string, string)>> ReadLines()
    {
        var data = new Dictionary<string, List<(string, string)>>();
        string topic = "";
        foreach (var line in Hub.Source("CompanionLines").Split('\n'))
        {
            var section = Regex.Match(line, @"case \.(\w+):");
            if (section.Success) { topic = section.Groups[1].Value; data[topic] = new(); continue; }
            var pair = Regex.Match(line, "say\\(\\.(\\w+), \"([^\"]+)\"\\)");
            if (pair.Success) data[topic].Add((pair.Groups[1].Value, pair.Groups[2].Value));
        }
        data["classic"] = new();
        foreach (Match m in Regex.Matches(Hub.Source("HoverSpeech"), @"\(\.(\w+), \[([^\]]+)\]\)"))
            foreach (Match line in Regex.Matches(m.Groups[2].Value, "\"([^\"]+)\""))
                data["classic"].Add((m.Groups[1].Value, line.Groups[1].Value));
        return data;
    }
    static double nextAside, lastVisit = -200;
    static string previous = "";
    static DateTime? hiddenAt;
    static (string topic, string detail, Action link)? WorkTopic(Job[] jobs, bool names, DateTime now)
    {
        if (jobs.Length == 0) return null;
        (string, string, Action) Subject(string topic, Job job) => (topic, Connect.JobDetail(job), () => Connect.OpenJob(job.Id));
        var active = jobs.Where(j => j.Active).ToArray();
        var ended = jobs.Where(j => j.State == JobState.本轮结束 && (now - j.End)?.TotalSeconds is >= 0 and <= 300).ToArray();
        if (jobs.FirstOrDefault(j => j.Waiting > 0) is Job waiting) return Subject("waiting", waiting);
        if (jobs.FirstOrDefault(j => j.State == JobState.失败 && (now - j.End)?.TotalSeconds is >= 0 and <= 120) is Job failed) return Subject("failed", failed);
        if (ended.Length > 0)
        {
            if (active.Length > 0) return ("mixed", $"{ended.Length} 轮结束 · {active.Length} 运行中", () => Go("项目动态"));
            return Subject(jobs.Any(j => j.State == JobState.状态未知) ? "ended" : "afterWork", ended[0]);
        }
        if (active.Length > 1) return ("parallel", $"{active.Length} 项运行中", () => Go("项目动态"));
        if (active.Length == 0)
        {
            if (names && O.Days > 0)
            {
                foreach (var old in jobs.Where(j => j.Finished && j.Start != null && (now - j.End)?.TotalMinutes >= 30))
                {
                    int day = DateOnly.FromDateTime(old.Start!.Value.ToLocalTime()).DayNumber;
                    if (memory.Work.TryGetValue(day, out var set) && set.Contains(memory.Token(old.Source + ":" + old.Project.Normalize())))
                        return Subject(day == Today ? "earlierToday" : "lookingBack", old);
                }
            }
            return null;
        }
        var job = active[0];
        if (!job.Estimated && (now - job.Start)?.TotalHours is >= 1 and <= 24) return Subject("longRun", job);
        if (!names) return Subject("working", job);
        if (O.Days > 1 && job.Project != "未分组")
        {
            var token = memory.Token(job.Source + ":" + job.Project.Normalize());
            var seen = memory.Work.Where(p => p.Key < Today && p.Value.Contains(token)).Select(p => p.Key).ToArray();
            if (seen.Length >= 2) return Subject("familiar", job);
            if (seen.Length == 1) return Subject(seen[0] == Today - 1 ? "yesterday" : "revisit", job);
            if (memory.Work.ContainsKey(Today - 1) && memory.Work.TryGetValue(Today, out var set) && set.Contains(token)) return Subject("changed", job);
        }
        string name = (job.Project + " " + job.Title).ToLowerInvariant();
        bool Has(params string[] words) => words.Any(name.Contains);
        return Subject(Has("02-darling", "02 · darling", "02桌宠", "zero-two-desktop-pet") ? "selfDev" :
            Has("量子", "代数", "理论物理", "数学", "几何", "场论", "algebra", "geometry", "scft", "macdonald") ? "math" :
            Has("论文", "写作", "稿件", "manuscript", "overleaf", "latex") ? "writing" :
            Has("代码", "编译", "接口", "debug", "python", "swift", "github", "typescript", "rust") ? "coding" : "working", job);
    }
    static int visitCount;
    static void DelayAside()
    {
        int minutes = O.Frequency switch { 0 => Random.Shared.Next(90, 121), 1 => Random.Shared.Next(30, 61), _ => Random.Shared.Next(15, 26) };
        nextAside = Time + minutes * (O.Temper == 3 ? 120 : 60);
    }
    static void Proactive()
    {
        if (O.Mode == 0 || !O.Proactive || Presenting || !visible || Time < nextAside || Sound.Focusing || playlist || !pet.IsVisible || orbit != null || bubble?.IsVisible == true) return;
        DelayAside(); if (action == "") Speak("idle");
    }
    static void Speak(string? request, bool animate = true)
    {
        if (Presenting || !visible || Testing && !panelProbe || ship != null) return;
        var now = DateTime.Now;
        var random = Random.Shared;
        var topic = request ?? "hello"; Action? link = null;
        string suffix = "", time = "";
        if (topic is "hello" or "idle")
        {
            visitCount = Time - lastVisit < 45 ? visitCount + 1 : 1;
            lastVisit = Time;
            var choices = new List<string> { "hello", "idle" };
            if (O.Mode == 0 && request == null) choices = ["classic"];
            else
            {
                if (now.Hour < 6 || now.Hour >= 23) choices.Add("night");
                if (now.Hour >= 6 && now.Hour < 11) choices.Add("morning");
                if (Sound.Focusing) choices = ["focus"];
                else if (Sound.Playing) choices.Add("music");
                if (O.Mode != 0)
                {
                    if (visitCount >= 2) choices.Add(visitCount == 2 ? "second" : visitCount == 3 ? "third" : "tease");
                    if (O.Temper > 0) choices.Add(new[] { "hello", "fond", "playful", "quiet" }[O.Temper]);
                    if (memory.Done.ContainsKey(Today - 1) && ShareAgenda > 0) choices.Add("yesterdayDone");
                    if (O.Schedule > 0)
                    {
                        var today = Planner.ShareAgenda(now);
                        if (today.Count >= 4) choices.Add("fullDay");
                        if (Planner.Agenda(now).Count == 0) choices.Add("free");
                    }
                    if (request == "idle") choices.Add("miss");
                }
            }
            topic = choices[random.Next(choices.Count)];
            if (O.Schedule != 0 && random.Next(3) == 0)
            {
                var e = Planner.Upcoming(now).Concat(Planner.Upcoming(now.AddDays(1)))
                    .Where(p => !p.Done && p.When >= now && p.When <= now.AddHours(O.Mode == 0 ? 2 : 12)).OrderBy(p => p.When).FirstOrDefault();
                if (e.When != default)
                {
                    topic = e.When.Date != now.Date ? "tomorrow" : e.When < now.AddMinutes(10) ? "imminent" :
                        e.When < now.AddHours(2) ? "soon" : e.When.Hour < 10 ? "early" : "today";
                    if (topic == "soon" && Connect.LocalJobs.Any(j => j.Active)) topic = "beforeWorkEvent";
                    time = e.When.ToString("HH:mm");
                    suffix = O.Schedule == 2 ? "\n" + e.Title : ""; link = () => Planner.GoDay(e.When);
                }
            }
            if (link == null && ShareWork && random.Next(3) == 0 && WorkTopic(Connect.LocalJobs, Connect.NamedJobs, DateTime.UtcNow) is { } work)
            {
                topic = work.topic; suffix = "\n" + work.detail; link = work.link;
            }
            else if (link == null && O.Mode != 0 && O.Schedule > 0 && random.Next(4) == 0)
            {
                var recent = Planner.Upcoming(now).LastOrDefault(p => !p.Done && p.When < now && p.When >= now.AddMinutes(-60));
                if (recent.When != default)
                {
                    topic = "later"; time = recent.When.ToString("HH:mm");
                    suffix = O.Schedule == 2 ? "\n" + recent.Title : ""; link = () => Planner.GoDay(recent.When);
                }
            }
        }
        if (request == "recall" && hiddenAt != null)
        {
            if (Connect.LocalJobs.Any(j => j.State == JobState.本轮结束 && j.End > hiddenAt)) topic = "backToWork";
            hiddenAt = null;
        }
        if (O.Mode == 0 && request == null) { topic = "classic"; link = null; suffix = ""; }
        var options = phrases.GetValueOrDefault(topic) ?? phrases["hello"];
        var pool = options.Where(p => p.Text != previous && (O.Edge == "" || p.Key is "pat" or "wink" or "shy" or "pout") &&
             (!Sound.Focusing || p.Key is "pat" or "wink" or "shy" or "nod" or "tilt")).ToArray();
        var chosen = pool.Length > 0 ? pool[random.Next(pool.Length)] : options[random.Next(options.Count)];
        previous = chosen.Text;
        if (animate && !playlist && action != "lifted") Play(request == "hello" && chosen.Key == "pat" ? "shy" : chosen.Key, request != null);
        Say(chosen.Text.Replace("{name}", O.Mode == 0 ? "Darling" : PetName).Replace("{time}", time) + suffix, link);
    }
    public static void OnChatReply(string text)
    {
        if (Testing || !ChatEnabled || Presenting || !visible || action == "sleepy") return;
        Play(text.Contains("喜欢") || text.Contains("抱抱") ? "shy" : text.IndexOfAny(['?', '？']) >= 0 ? "tilt" :
             text.IndexOfAny(['!', '！', '糖']) >= 0 ? "wink" : "nod", true);
    }
    public static void Complete(string title)
    {
        if (Testing || Presenting) return;
        if (O.Mode != 0) { var plan = Planner.Upcoming(DateTime.Today); Speak(O.Schedule > 0 && plan.Count > 0 && plan.All(e => e.Done) ? "allDone" : "completed"); } else Play("cheer", true);
    }
    public static void JobChanged(string kind)
    {
        if (Testing || Presenting || O.Mode != 0 && !O.Work) return;
        Play(kind switch { "running" => "busy", "waiting" => "ask", "completed" => "nod", _ => "upset" }, true);
        if (O.Mode != 0 && O.Proactive && bubble?.IsVisible != true && !Sound.Focusing && kind is "waiting" or "error")
            Speak(kind == "waiting" ? "waiting" : "failed", false);
    }
}
