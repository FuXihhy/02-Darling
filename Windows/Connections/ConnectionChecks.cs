using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using static Darling.JobState;

namespace Darling;

internal static partial class Connect
{
    // Explicit --self-test only. No real indexes, Windows credentials, providers or command-line clients.
    public static void Test()
    {
        if (!Hub.Testing) throw new InvalidOperationException("需要隔离目录。");
        static void Check(bool ok, string scenario)
        {
            if (!ok) throw new InvalidOperationException("连接测试失败 · " + scenario);
        }
        static void Reject(Action action, string scenario)
        {
            try { action(); }
            catch (ChatFailure) { return; }
            throw new InvalidOperationException("连接测试未能拒绝 · " + scenario);
        }
        static byte[] Bytes(string text) => Encoding.UTF8.GetBytes(text);
        var open = Provider.OpenAI;
        var ds = Provider.DeepSeek;
        var generic = Provider.Compatible;
        var local = Provider.Ollama;
        const string fake = "test-only";
        Message[] prompt = [new("user", "问候")];
        var api = ChatHttp.Target(generic, "https://example.invalid/custom/v1/");
        Check(api == ChatHttp.Target(generic, "https://example.invalid/custom/v1/chat/completions/"), "兼容地址");
        Check(ChatHttp.Target(generic, "http://[::1]:8888").AbsolutePath == "/v1/chat/completions", "IPv6 环回");
        foreach (var invalid in new[] { "http://example.invalid", "https://u@example.invalid", "https://local%68ost/",
            "http://localhost:70000", "file:///etc/config", "https://example.invalid/?key=test", "https://example.invalid/a#token" })
            Reject(() => ChatHttp.Target(generic, invalid), "地址 " + invalid);
        Reject(() => ChatHttp.Target(local, "https://example.invalid"), "非本机 Ollama");
        Reject(() => ChatHttp.Request(open, ModelProfile.Default(open), prompt, "bad\r\nHeader: 1"), "非法密钥");
        Reject(() => ChatHttp.Request(generic, new("model", api.AbsoluteUri), prompt, ""), "远程免密钥");
        var account = Credentials.Scope(generic, api);
        Credentials.Change(account, fake);
        Reject(() => Credentials.Change(account, new string('x', 2049)), "超长密钥覆盖");
        Check(Credentials.Read(account) == fake &&
            Credentials.Read(Credentials.Scope(generic, new("https://example.invalid/Custom/v1/chat/completions"))) == "" &&
            Credentials.Scope(ds, ChatHttp.Target(ds), true) != Credentials.Scope(ds, ChatHttp.Target(ds)), "凭据范围");
        Credentials.Change(account, null);
        Check(Credentials.Read(account) == "", "移除凭据");
        using (var query = ChatHttp.Request(local, ModelProfile.Default(local), prompt, fake))
            Check(query.Headers.Authorization == null && query.RequestUri?.AbsoluteUri == "http://127.0.0.1:11434/v1/chat/completions", "本机免密钥");
        using (var query = ChatHttp.Request(open, ModelProfile.Default(open), prompt, fake))
        {
            using var body = JsonDocument.Parse(query.Content!.ReadAsByteArrayAsync().GetAwaiter().GetResult());
            Check(query.RequestUri?.AbsoluteUri == "https://api.openai.com/v1/responses" &&
                !body.RootElement.GetProperty("store").GetBoolean() &&
                body.RootElement.GetProperty("input")[0].Field("content") == "问候", "Responses 请求");
        }
        using (var query = ChatHttp.Request(ds, ModelProfile.Default(ds), prompt, fake, true))
        {
            using var body = JsonDocument.Parse(query.Content!.ReadAsByteArrayAsync().GetAwaiter().GetResult());
            Check(body.RootElement.GetProperty("thinking").Field("type") == "disabled" &&
                body.RootElement.GetProperty("response_format").Field("type") == "json_object", "草稿请求");
        }
        Check(ChatHttp.Parse(Bytes("""{"status":"completed","output":[{"type":"reasoning","content":[{"text":"private"}]},{"type":"message","role":"assistant","content":[{"type":"output_text","text":"你好"}]}]}"""), open) == "你好", "仅显示最终答复");
        Check(ChatHttp.Parse(Bytes("""{"choices":[{"finish_reason":"stop","message":{"content":"<think>private</think> 在呢"}}]}"""), ds) == "在呢", "过滤推理文本");
        Reject(() => ChatHttp.Parse(Bytes("""{"choices":[{"finish_reason":"length","message":{"content":"private"}}]}"""), ds), "截断回复");
        Reject(() => ChatHttp.Parse(new byte[524289], open), "超长回复");
        Check(Short("备份 /Volumes/Team/secret.pdf") == "" && Short(@"看 D:\work\file") == "" && Short("组会") == "组会", "路径过滤");
        turns.Add(new("普通", "答复", null));
        turns.Add(new("单次数据", "包含摘要的回复", "工作"));
        attachment = new("今天", "14:00");
        var context = Messages("问题");
        Check(context.Length == 4 && context.Last().content.Contains("14:00") &&
            context.All(m => !m.content.Contains("单次数据") && !m.content.Contains("包含摘要的回复")), "一次性摘要");
        using (var send = session = new())
        using (var test = probe = new())
        {
            PrivacyChanged();
            Check(send.IsCancellationRequested && test.IsCancellationRequested && turns.Count == 0 && attachment == null,
                "撤回权限会停止在途请求并清除摘要会话");
            probe = null;
        }
        using (var send = session = new())
        using (var test = probe = new())
        {
            SetHidden(true);
            Check(send.IsCancellationRequested && test.IsCancellationRequested, "演示隐藏取消对话与试连接");
            session = probe = null;
            SetHidden(false);
        }
        Check(ParseDraft("""{"title":"组会","local":"2028-02-29 14:00","offsets":[37,0,37]}""") is
        { Date.Hour: 14, Offsets: [37, 0] }, "不重复扣除提前量");
        Reject(() => ParseDraft("""{"title":"组会","local":"2027-02-29 14:00"}"""), "不存在日期");
        Reject(() => ParseDraft("""{"title":"组会","local":"2028-02-29 14:00","offsets":[525601]}"""), "超长提前量");
        int announced = 0;
        var reader = new ChatCLI.ReplyReader(false, id => { if (id == "thr_fixture") ++announced; });
        foreach (var line in new[] {
            """{"type":"thread.started","thread_id":"thr_fixture"}""", """{"type":"thread.started","thread_id":"thr_fixture"}""",
            """{"type":"item.completed","item":{"type":"reasoning","text":"private"}}""",
            """{"type":"item.completed","item":{"type":"agent_message","text":"收到"}}""", """{"type":"turn.completed"}""" })
            reader.Consume(Bytes(line));
        Check(reader.Finish() == "收到" && announced == 1, "Codex 事件");
        var agyReader = new ChatCLI.ReplyReader(true, null);
        agyReader.Consume(Bytes("""{"event":"result","result":{"status":"SUCCESS","response":"已收到"}}"""));
        Check(agyReader.Finish() == "已收到", "agy 事件");
        var cli = ChatCLI.CodexArgs(["one.png"]);
        Check(cli.Contains("read-only") && cli.Contains("features.shell_tool=false") && cli.Contains("--image")
            && !cli.Contains("--web-search") && !cli.Contains("--ephemeral") && cli[^1] == "-", "暂存舱命令");
        Check(!Job.Valid("thr_valid/../../other") && Job.Valid("thr_valid"), "会话导航");

        string folder = Path.Combine(Hub.Root, "synthetic-jobs-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(folder);
        var index = new JobIndex(folder);
        const string id = "17899a66-81e1-47ef-abdc-112233445500";
        const string alias = "17899a66-81e1-47ef-abdc-112233445501";
        string directory = Path.Combine(folder, "sessions", "2026", "11", "01");
        Directory.CreateDirectory(directory);
        string file = Path.Combine(directory, "rollout-2026-11-01T20-59-32-" + id + "_" + alias + ".jsonl");
        string state = Path.Combine(folder, "state_5.sqlite");
        string history = Path.Combine(folder, "thread_history_1.sqlite");
        var now = DateTimeOffset.FromUnixTimeSeconds(1800000000).UtcDateTime;
        SyntheticDb(state, $"""
            CREATE TABLE threads(id TEXT PRIMARY KEY,archived INTEGER,updated_at INTEGER,name TEXT,cwd TEXT,rollout_path TEXT,title TEXT);
            CREATE TABLE thread_spawn_edges(child_thread_id TEXT);
            INSERT INTO threads VALUES('{id}',0,1799999988,NULL,'D:\Work\星图','{file.Replace("'", "''")}','private'),
                ('thr_child',0,1799999999,'worker',NULL,NULL,NULL);
            INSERT INTO thread_spawn_edges VALUES('thr_child');
            """);
        SyntheticDb(history, $"""
            CREATE TABLE thread_turns(thread_id TEXT, turn_id TEXT,status TEXT,rollout_ordinal INTEGER,
                started_at INTEGER,completed_at INTEGER,duration_ms INTEGER);
            CREATE TABLE thread_items(thread_id TEXT, turn_id TEXT,item_type TEXT,rollout_ordinal INTEGER,
                created_at_ms INTEGER,completed_at_ms INTEGER);
            INSERT INTO thread_turns VALUES('{id}','old','completed',7,1799999600,1799999700,100000),
                ('{alias}','new','inProgress',1,1799999960,NULL,NULL);
            INSERT INTO thread_items VALUES('{alias}','new','reasoning',1,1799999999000,NULL);
            """);
        Job Read(DateTime? instant = null) => index.Codex(instant ?? now).Single();
        Check(Read() is { Id: id, State: 思考中, Project: "星图", Title: null }, "父会话和轮换索引隔离");
        File.WriteAllText(Path.Combine(folder, "session_index.jsonl"), JsonSerializer.Serialize(new { id, thread_name = "合成任务" }) + "\n");
        const string request = """{"type":"response_item","payload":{"type":"function_call","status":"completed","name":"request_user_input_async","arguments":"{}","call_id":"call_one","internal_chat_message_metadata_passthrough":{"turn_id":"new"}}}""";
        const string reply = """{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"<send_user_message_question_reply>\n[{\"questionItemId\":\"[\\\"request_user_input_async\\\",\\\"call_one\\\",0]\",\"answer\":\"mock\"}]"}]}}""";
        File.WriteAllText(file, request + "\n" + request + "\n");
        var running = Read();
        Check(running.Questions == 1 && running.Title == "合成任务" && running.Elapsed(now) == "00:40", "待答去重");
        File.AppendAllText(file, reply.Replace("user\",\"content", "assistant\",\"content") + "\n" + reply);
        Check(Read().Questions == 1, "忽略未写完的回复与引用");
        File.AppendAllText(file, "\n");
        Check(Read().Questions == 0 && Read(now.AddHours(1)).State == 状态未知, "拆行回复与过时轮次");
        SyntheticDb(history, $"UPDATE thread_turns SET status='completed',completed_at=1799999999 WHERE thread_id='{alias}';");
        var finished = Read();
        Check(Changes([running], [finished], now.AddSeconds(-2), now) == "completed" &&
            Changes([finished], [finished], now, now) == null && Changes([], [finished], null, now) == null, "状态变更去重");
        string agy = Path.Combine(folder, "conversation_summaries.db");
        SyntheticDb(agy, $"""
            CREATE TABLE conversation_summaries(conversation_id TEXT,title TEXT,workspace_uris TEXT,status TEXT,
                not_fully_idle INTEGER,killed INTEGER,last_modified_time TEXT,last_user_input_time TEXT,
                parent_conversation_id TEXT,nesting_depth INTEGER,step_count INTEGER);
            INSERT INTO conversation_summaries VALUES('{id}','临时项目','["file:///D:/work/Chart"]',
                'CASCADE_RUN_STATUS_RUNNING',1,0,'{now:O}','{now.AddMinutes(-5):O}',NULL,0,1);
            """);
        var clock = new TurnClock();
        var initial = clock.Apply(index.Antigravity(now), now).Single();
        Check(initial.Estimated && initial.Project == "Chart" && initial.Elapsed(now.AddSeconds(3)) == "≈00:03", "首次观测时间");
        var corrected = clock.Apply([initial with { Start = now.AddSeconds(1), Updated = now.AddSeconds(3) }], now.AddSeconds(3)).Single();
        Check(!corrected.Estimated && corrected.Turn == initial.Turn, "迟到的输入时间");
        var done = corrected with { State = 本轮结束, End = now.AddSeconds(9), Start = now.AddSeconds(1) };
        clock.Apply([done], now.AddSeconds(9));
        var renamed = clock.Apply([done with { End = now.AddSeconds(20), Title = "已改名" }], now.AddSeconds(20)).Single();
        Check(renamed.End == done.End && renamed.Elapsed(now.AddSeconds(20)) == "00:09", "完成后更名不重置耗时");
    }

    [DllImport("winsqlite3.dll")] static extern int sqlite3_open([MarshalAs(UnmanagedType.LPUTF8Str)] string path, out IntPtr db);
    [DllImport("winsqlite3.dll")] static extern int sqlite3_exec(IntPtr db, [MarshalAs(UnmanagedType.LPUTF8Str)] string sql, IntPtr callback, IntPtr data, IntPtr error);
    [DllImport("winsqlite3.dll")] static extern int sqlite3_close(IntPtr db);
    static void SyntheticDb(string file, string sql)
    {
        if (!Hub.Testing || !Path.GetFullPath(file).StartsWith(Path.GetFullPath(Hub.Root) + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException();
        if (sqlite3_open(file, out var db) != 0) throw new IOException("测试数据库无法创建。");
        try { if (sqlite3_exec(db, sql, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero) != 0) throw new IOException("测试数据库准备失败。"); }
        finally { sqlite3_close(db); }
    }
}
