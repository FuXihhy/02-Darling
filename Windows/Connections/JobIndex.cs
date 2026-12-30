using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;

namespace Darling;

internal enum JobState { 运行中, 思考中, 正在检查, 等待确认, 本轮结束, 中断, 失败, 状态未知 }
internal sealed record Job(string Id, string Turn, string Project, string? Title, JobState State,
    DateTime Updated, DateTime? Start, DateTime? End, double? Duration = null, int Questions = 0, bool Estimated = false)
{
    // A bounded local preview is still useful on the desktop, but an
    // uninspected suffix must never be treated as a safe shareable name.
    internal bool IncompleteName { get; init; }
    internal const string AgyLink = "darling-job://antigravity";
    internal static bool Valid(string? id) => id is { Length: > 0 and <= 124 } &&
        (id.Length == 36 && Guid.TryParseExact(id, "D", out _) || Regex.IsMatch(id, @"\Athr_[a-zA-Z0-9_-]{1,120}\z"));
    internal bool Agy => Id.StartsWith("antigravity:", StringComparison.Ordinal);
    internal string Source => Agy ? "Antigravity" : "Codex";
    internal string Link => Agy ? AgyLink : "codex://threads/" + Id;
    internal string Label(bool show) => show ? Title ?? (Project == "未分组" ? "未命名对话" : Project + " · 未命名对话") : "已隐藏的对话";
    internal bool Active => State is JobState.运行中 or JobState.思考中 or JobState.正在检查;
    internal bool Finished => State is JobState.本轮结束 or JobState.中断 or JobState.失败;
    internal int Waiting => Finished ? 0 : Questions + (State == JobState.等待确认 ? 1 : 0);
    internal string? Event => Active ? "running" : State switch
    {
        JobState.等待确认 => "waiting",
        JobState.本轮结束 => "completed",
        JobState.失败 => "error",
        _ => null
    };
    internal string Elapsed(DateTime now)
    {
        double? seconds = Finished ? Duration ?? (End - Start)?.TotalSeconds :
            Active || State == JobState.等待确认 ? (now - Start)?.TotalSeconds : null;
        if (seconds is not (>= 0 and < 3153600000)) return "";
        var span = TimeSpan.FromSeconds(seconds.Value);
        return (Estimated ? "≈" : "") + (span.TotalHours >= 1 ? (int)span.TotalHours + ":" : "") + span.ToString(@"mm\:ss");
    }
}

// Short-lived read-only handles. No SQL fragments from the databases are executed.
internal sealed class IndexDb : IDisposable
{
    const string Lib = "winsqlite3.dll";
    [DllImport(Lib)] static extern int sqlite3_open_v2([MarshalAs(UnmanagedType.LPUTF8Str)] string file, out IntPtr db, int flags, IntPtr vfs);
    [DllImport(Lib)] static extern int sqlite3_close(IntPtr db);
    [DllImport(Lib)] static extern int sqlite3_busy_timeout(IntPtr db, int milliseconds);
    [DllImport(Lib)] static extern int sqlite3_limit(IntPtr db, int id, int value);
    [DllImport(Lib)] static extern int sqlite3_prepare_v2(IntPtr db, [MarshalAs(UnmanagedType.LPUTF8Str)] string sql, int size, out IntPtr stmt, IntPtr tail);
    [DllImport(Lib)] static extern int sqlite3_stmt_readonly(IntPtr stmt);
    [DllImport(Lib)] static extern int sqlite3_bind_text(IntPtr stmt, int column, [MarshalAs(UnmanagedType.LPUTF8Str)] string text, int size, IntPtr destructor);
    [DllImport(Lib)] static extern int sqlite3_step(IntPtr stmt);
    [DllImport(Lib)] static extern int sqlite3_column_count(IntPtr stmt);
    [DllImport(Lib)] static extern IntPtr sqlite3_column_text(IntPtr stmt, int index);
    [DllImport(Lib)] static extern IntPtr sqlite3_column_name(IntPtr stmt, int index);
    [DllImport(Lib)] static extern int sqlite3_finalize(IntPtr stmt);
    readonly IntPtr db;
    readonly CancellationToken token;

    internal IndexDb(string file, CancellationToken token, bool checkpoint = false)
    {
        this.token = token;
        if (!File.Exists(file)) throw new FileNotFoundException();
        if ((File.GetAttributes(file) & FileAttributes.ReparsePoint) != 0) throw new IOException();
        const int readOnly = 1, uri = 64, privateCache = 0x40000;
        var path = checkpoint ? new Uri(file).AbsoluteUri + "?mode=ro&immutable=1" : file;
        if (sqlite3_open_v2(path, out db, readOnly | privateCache | (checkpoint ? uri : 0), IntPtr.Zero) != 0)
        {
            if (db != IntPtr.Zero) sqlite3_close(db);
            throw new IOException();
        }
        sqlite3_busy_timeout(db, 120);
        sqlite3_limit(db, 0, 1 << 24);
        try { Read("PRAGMA trusted_schema=OFF"); Read("PRAGMA query_only=ON"); }
        catch { Dispose(); throw; }
    }
    public void Dispose() => sqlite3_close(db);
    internal sealed class Row : Dictionary<string, string> { public string? Get(string key) => this.GetValueOrDefault(key); }
    internal HashSet<string> Fields(string table) => Read("PRAGMA table_info(" + table + ")").Select(r => r["name"]).ToHashSet();
    internal List<Row> Read(string sql, params string[] bindings)
    {
        token.ThrowIfCancellationRequested();
        int result = sqlite3_prepare_v2(db, sql, -1, out var stmt, IntPtr.Zero);
        if (result is 5 or 6) throw new IOException();
        if (result != 0 || stmt == IntPtr.Zero) throw new InvalidDataException();
        try
        {
            if (sqlite3_stmt_readonly(stmt) == 0) throw new InvalidDataException();
            for (int i = 0; i < bindings.Length; ++i)
                if (sqlite3_bind_text(stmt, i + 1, bindings[i], -1, (IntPtr)(-1)) != 0) throw new InvalidDataException();
            string[] columns = Enumerable.Range(0, sqlite3_column_count(stmt))
                .Select(i => Marshal.PtrToStringUTF8(sqlite3_column_name(stmt, i))!).ToArray();
            var rows = new List<Row>();
            while (true)
            {
                token.ThrowIfCancellationRequested();
                int code = sqlite3_step(stmt);
                if (code == 101) return rows;
                if (code != 100) throw new IOException();
                var row = new Row();
                for (int i = 0; i < columns.Length; ++i)
                    if (Marshal.PtrToStringUTF8(sqlite3_column_text(stmt, i)) is string value) row[columns[i]] = value;
                rows.Add(row);
            }
        }
        finally { sqlite3_finalize(stmt); }
    }
}

internal sealed class JobIndex(string home)
{
    internal static string CodexHome
    {
        get
        {
            string? path = Environment.GetEnvironmentVariable("CODEX_HOME");
            return !string.IsNullOrEmpty(path) && Path.IsPathFullyQualified(path) ? Path.GetFullPath(path)
                : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".codex");
        }
    }
    internal static string AgyHome => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".gemini", "antigravity");
    readonly QuestionMarkers questions = new();

    static double? Number(string? text) => double.TryParse(text, NumberStyles.Float,
        CultureInfo.InvariantCulture, out double n) && double.IsFinite(n) ? n : null;
    static DateTime? Time(string? value)
    {
        if (Number(value) is not double n || n <= 0) return null;
        double ms = n > 10_000_000_000 ? n : n * 1000;
        return ms < 253402300799999 ? DateTimeOffset.FromUnixTimeMilliseconds((long)Math.Round(ms)).UtcDateTime : null;
    }
    internal static string? Clean(string? raw, string id)
    {
        if (string.IsNullOrWhiteSpace(raw)) return null;
        string value = Regex.Replace(raw[..Math.Min(512, raw.Length)], @"\s+", " ").Trim();
        value = new string(value.Where(c => !char.IsControl(c) && c is not (>= '\u202a' and <= '\u202e')).Take(200).ToArray());
        if (value.Length > 0 && char.IsHighSurrogate(value[^1])) value = value[..^1];
        if (value.Length == 0 || Job.Valid(value) || value.Equals(id, StringComparison.OrdinalIgnoreCase)
            || value.Equals(id[^Math.Min(id.Length, 6)..], StringComparison.OrdinalIgnoreCase)) return null;
        return value;
    }
    static string Folder(string? path, string id, out bool clipped)
    {
        clipped = false;
        if (string.IsNullOrWhiteSpace(path)) return "未分组";
        path = path.Replace('/', '\\').TrimEnd('\\');
        if (path.StartsWith(@"\\?\")) path = path[4..];
        if (!Path.IsPathFullyQualified(path) || path.StartsWith(@"\\") ||
            path.Equals(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), StringComparison.OrdinalIgnoreCase) ||
            Regex.IsMatch(path, @"^[a-z]:\\(?:Users|Documents and Settings)(?:\\[^\\]+)?$", RegexOptions.IgnoreCase))
            return "未分组";
        string leaf = Path.GetFileName(path);
        clipped = leaf.Length > 200;
        return leaf is "." or ".." ? "未分组" : Clean(leaf, id) ?? "未分组";
    }

    static JobState State(string? raw, string? pending, double age) => raw switch
    {
        "completed" => JobState.本轮结束,
        "interrupted" or "aborted" => JobState.中断,
        "failed" => JobState.失败,
        _ when age is < -60 or > 1800 => JobState.状态未知,
        "waitingOnApproval" or "waitingOnUserInput" => JobState.等待确认,
        "inProgress" or "in_progress" => pending switch
        {
            "approvalRequest" or "waitingOnApproval" or "waitingOnUserInput" or "requestUserInput" => JobState.等待确认,
            "reasoning" => JobState.思考中,
            "review" or "reviewInProgress" => JobState.正在检查,
            _ => JobState.运行中
        },
        _ => JobState.状态未知
    };

    Dictionary<string, (string? Title, bool Clipped)> Fallback(HashSet<string> missing)
    {
        var names = new Dictionary<string, (string?, bool)>();
        string file = Path.Combine(home, "session_index.jsonl");
        if (missing.Count == 0 || !File.Exists(file)) return names;
        try
        {
            if (File.GetAttributes(file).HasFlag(FileAttributes.ReparsePoint)) return names;
            using var stream = File.Open(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            long offset = Math.Max(0, stream.Length - 512 * 1024);
            stream.Position = offset;
            var buffer = new byte[512 * 1024];
            int count = stream.ReadAtLeast(buffer, buffer.Length, false);
            foreach (var line in Encoding.UTF8.GetString(buffer, 0, count).Split('\n').Skip(offset > 0 ? 1 : 0).Reverse())
            {
                if (line.Length is 0 or > 8192) continue;
                try
                {
                    using var doc = JsonDocument.Parse(line);
                    if (doc.RootElement.Field("id") is string id && missing.Contains(id) &&
                        doc.RootElement.Field("thread_name") is string raw && Clean(raw, id) is string title)
                        names.TryAdd(id, (title, raw.Length > 200));
                }
                catch (JsonException) { }
                if (names.Count == missing.Count) break;
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        return names;
    }

    internal const string RolloutPrefix = @"rollout-[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}-[0-9]{2}-[0-9]{2}-";
    static Dictionary<string, string> Aliases(List<IndexDb.Row> threads, IndexDb state)
    {
        var map = new Dictionary<string, string>();
        foreach (var row in threads)
        {
            string id = row["id"];
            if (!Guid.TryParseExact(id, "D", out _) || row.Get("path") is not string path) continue;
            var match = Regex.Match(Path.GetFileName(path), "^" + RolloutPrefix + id + @"_([a-fA-F0-9-]{36})\.jsonl\z");
            if (match.Success && Guid.TryParseExact(match.Groups[1].Value, "D", out _)) map[id] = match.Groups[1].Value;
        }
        if (map.Count == 0) return map;
        string[] keys = map.Values.Select(v => v.ToLowerInvariant()).ToArray();
        var reserved = state.Read("SELECT lower(id) AS id FROM threads WHERE lower(id) IN (" +
            string.Join(",", keys.Select(_ => "?")) + ")", keys).Select(r => r["id"]).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (var group in keys.GroupBy(k => k).Where(g => g.Count() > 1)) reserved.Add(group.Key);
        return map.Where(kv => !reserved.Contains(kv.Value)).ToDictionary();
    }

    internal List<Job> Codex(DateTime now, CancellationToken token = default)
    {
        using var state = new IndexDb(Path.Combine(home, "state_5.sqlite"), token);
        using var history = new IndexDb(Path.Combine(home, "thread_history_1.sqlite"), token);
        var cols = state.Fields("threads");
        var turns = history.Fields("thread_turns");
        if (!cols.IsSupersetOf(["id", "archived", "updated_at"]) ||
            !turns.IsSupersetOf(["thread_id", "turn_id", "status", "rollout_ordinal"])) throw new InvalidDataException();
        bool projects = cols.Contains("project_id") && state.Fields("projects").IsSupersetOf(["id", "name"]);
        bool children = state.Fields("thread_spawn_edges").Contains("child_thread_id");
        bool items = history.Fields("thread_items").IsSupersetOf(["thread_id",
            "turn_id",
            "item_type",
            "rollout_ordinal",
            "created_at_ms",
            "completed_at_ms"]);
        string Column(string field, int length) => cols.Contains(field) ? $"substr(t.{field},1,{length})" : "NULL";
        var threads = state.Read($"""
            SELECT t.id, t.updated_at, {(projects ? "substr(p.name,1,120)" : "NULL")} AS project,
                {(projects ? "substr(p.name,121,1)<>''" : "0")} AS project_cut,
                {Column("name", 512)} AS title, {Column("cwd", 4096)} AS folder,
                {(cols.Contains("rollout_path") ? "CASE WHEN length(t.rollout_path)<=4096 THEN t.rollout_path END" : "NULL")} AS path
            FROM threads t {(projects ? "LEFT JOIN projects p ON t.project_id=p.id" : "")}
            WHERE t.archived=0 {(cols.Contains("attached_thread_parent_id") ? "AND t.attached_thread_parent_id IS NULL" : "")}
            {(children ? "AND NOT EXISTS (SELECT 1 FROM thread_spawn_edges e WHERE e.child_thread_id=t.id)" : "")}
            ORDER BY t.updated_at DESC, t.id LIMIT 80
            """).Where(row => Job.Valid(row.Get("id"))).DistinctBy(row => row["id"]).ToList();
        if (threads.Count == 0) { questions.Prune([]); return []; }
        var aliases = Aliases(threads, state);
        string[] ids = threads.Select(t => t["id"]).Concat(aliases.Values).ToArray();
        var names = Fallback(threads.Where(t => Clean(t.Get("title"), t["id"]) == null).Select(t => t["id"]).ToHashSet());
        var extras = string.Concat(new[] { "started_at", "completed_at", "duration_ms" }.Where(turns.Contains).Select(f => ", t." + f));
        var latest = history.Read($"""
            WITH ids(id) AS (VALUES {string.Join(",", ids.Select(_ => "(?)"))})
            SELECT t.thread_id, t.turn_id, t.status {extras}
            FROM ids JOIN thread_turns t ON t.thread_id=ids.id
            AND t.rollout_ordinal=(SELECT MAX(a.rollout_ordinal) FROM thread_turns a WHERE a.thread_id=ids.id)
            """, ids).DistinctBy(r => r["thread_id"]).ToDictionary(r => r["thread_id"]);
        var result = new List<Job>();
        var active = new HashSet<string>();
        foreach (var row in threads)
        {
            token.ThrowIfCancellationRequested();
            string id = row["id"];
            var turn = latest.GetValueOrDefault(id) ?? new IndexDb.Row();
            string? alias = aliases.GetValueOrDefault(id);
            if (alias != null && latest.TryGetValue(alias, out var next) &&
                (turn.Count == 0 || (Time(next.Get("started_at")) ?? DateTime.MinValue) > (Time(turn.Get("started_at")) ?? DateTime.MinValue))) turn = next;
            string key = turn.Get("turn_id") ?? "";
            var start = Time(turn.Get("started_at"));
            var end = Time(turn.Get("completed_at"));
            var last = end ?? start ?? Time(row.Get("updated_at")) ?? DateTime.MinValue;
            string? pending = null;
            if (items && turn.Get("status") is "inProgress" or "in_progress" or "waitingOnApproval" or "waitingOnUserInput")
            {
                var item = history.Read("SELECT item_type,created_at_ms,completed_at_ms FROM thread_items " +
                    "WHERE thread_id=? AND turn_id=? ORDER BY rollout_ordinal DESC LIMIT 1", turn["thread_id"], key).FirstOrDefault();
                if (item?.Get("completed_at_ms") == null) pending = item?.Get("item_type");
                if (Time(item?.Get("completed_at_ms") ?? item?.Get("created_at_ms")) is DateTime date && date > last) last = date;
            }
            var rawProject = row.Get("project");
            var rawTitle = row.Get("title");
            bool clipped = row.Get("project_cut") == "1" || rawProject?.Length > 200;
            string project = Clean(rawProject, id) ?? Folder(row.Get("folder"), id, out clipped);
            if (row.Get("folder")?.Length >= 4096 && rawProject == null) clipped = true;
            var fallback = names.GetValueOrDefault(id);
            var job = new Job(id, key, project, Clean(rawTitle, id) ?? fallback.Title,
                State(turn.Get("status"), pending, (now - last).TotalSeconds),
                last, start, end, Number(turn.Get("duration_ms")) / 1000)
            {
                IncompleteName = project == "未分组" ? rawTitle?.Length > 200 || fallback.Clipped : clipped
            };
            if ((job.Active || job.Waiting != 0) && end == null && key.Length > 0 && row.Get("path") is string path)
            {
                active.Add(path);
                job = job with { Questions = questions.Count(home, path, id, alias, key, token) };
            }
            result.Add(job);
        }
        questions.Prune(active);
        return result;
    }

    static (long length, DateTime modified)? Checkpoint(string file)
    {
        var info = new FileInfo(file);
        if (!info.Exists) throw new FileNotFoundException();
        var sidecars = new[] { "-wal", "-shm", "-journal" }.Where(s => File.Exists(file + s)).ToArray();
        if (sidecars.Length == 0) return (info.Length, info.LastWriteTimeUtc);
        if (!sidecars.SequenceEqual(["-wal", "-shm"]) || sidecars.Any(s => File.GetAttributes(file + s).HasFlag(FileAttributes.ReparsePoint)))
            throw new IOException();
        return null;
    }

    internal List<Job> Antigravity(DateTime now, CancellationToken token = default)
    {
        string file = Path.Combine(home, "conversation_summaries.db");
        var stamp = Checkpoint(file);
        using var db = new IndexDb(file, token, stamp != null);
        var rows = db.Read("""
            SELECT conversation_id, substr(title,1,512) AS title, substr(workspace_uris,1,16384) AS folders,
                   status, not_fully_idle, killed, (julianday(last_modified_time)-2440587.5)*86400 AS modified,
                   (julianday(last_user_input_time)-2440587.5)*86400 AS started, last_user_input_time AS turn
            FROM conversation_summaries
            WHERE coalesce(parent_conversation_id,'')='' AND coalesce(nesting_depth,0)=0
            AND (step_count>0 OR (status='CASCADE_RUN_STATUS_RUNNING' AND not_fully_idle=1))
            ORDER BY last_modified_time DESC, conversation_id LIMIT 80
            """);
        if (stamp != null && stamp != Checkpoint(file)) throw new IOException();
        var jobs = new List<Job>();
        var seen = new HashSet<Guid>();
        foreach (var row in rows)
        {
            if (!Guid.TryParseExact(row.Get("conversation_id"), "D", out var uuid) || !seen.Add(uuid)) continue;
            string id = uuid.ToString();
            var modified = Time(row.Get("modified"));
            var start = Time(row.Get("started"));
            var updated = modified ?? start ?? DateTime.MinValue;
            var state = row.Get("status") switch
            {
                _ when row.Get("killed") == "1" => JobState.中断,
                "CASCADE_RUN_STATUS_IDLE" when row.Get("not_fully_idle") == "0" => JobState.本轮结束,
                "CASCADE_RUN_STATUS_RUNNING" when updated == DateTime.MinValue && row.Get("not_fully_idle") == "1" => JobState.运行中,
                _ when (now - updated).TotalSeconds is < -60 or > 1800 => JobState.状态未知,
                "CASCADE_RUN_STATUS_RUNNING" => JobState.运行中,
                "CASCADE_RUN_STATUS_WAITING_FOR_USER" or "CASCADE_RUN_STATUS_WAITING_FOR_APPROVAL" => JobState.等待确认,
                _ => JobState.状态未知
            };
            string project = "未分组";
            bool clipped = false;
            try
            {
                foreach (string url in JsonSerializer.Deserialize<string[]>(row.Get("folders") ?? "[]") ?? [])
                    if (Uri.TryCreate(url, UriKind.Absolute, out var u) && u.IsFile && u.Host is "" or "localhost" &&
                        (project = Folder(u.LocalPath, id, out clipped)) != "未分组") break;
            }
            catch (JsonException) { }
            jobs.Add(new("antigravity:" + id, row.Get("turn") ?? "", project, Clean(row.Get("title"), id), state, updated, start,
                state is JobState.本轮结束 or JobState.中断 && start <= modified ? modified : null)
            { IncompleteName = project == "未分组" ? row.Get("title")?.Length > 200 : clipped });
        }
        return jobs;
    }
}
