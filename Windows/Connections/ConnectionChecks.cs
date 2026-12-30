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
        var limit = new string('B', 2048);
        foreach (var kind in new[] { open, ds, generic })
        {
            var profile = kind == generic ? new ModelProfile("model", api.AbsoluteUri) : ModelProfile.Default(kind);
            string scope = Credentials.Scope(kind, ChatHttp.Target(kind, profile.Endpoint));
            Credentials.Change(scope, " " + limit + "\n");
            Check(Credentials.Read(scope) == limit, $"M05 {kind} 接受 2048 字节");
            Reject(() => Credentials.Change(scope, limit + "C"), $"M05 {kind} 拒绝 2049 字节");
            Reject(() => Credentials.Change(scope, "ab\u007f"), $"M05 {kind} 拒绝控制字符");
            Reject(() => Credentials.Change(scope, "ab中文"), $"M05 {kind} 拒绝非 ASCII 字符");
            Check(Credentials.Read(scope) == limit, $"M05 {kind} 保留旧凭据");
            using var query = ChatHttp.Request(kind, profile, prompt, " " + limit + "\n");
            Check(query.Headers.Authorization?.Parameter == limit, $"M05 {kind} 请求长度上限");
            Reject(() => ChatHttp.Request(kind, profile, prompt, limit + "C"), $"M05 {kind} 拒绝过长请求密钥");
            Credentials.Change(scope, null);
        }
        CheckInvalidReplacement(limit + "C");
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
        var later = DateTime.Today.AddDays(1).AddHours(14);
        foreach (string title in new[] {
            "备份 /Volumes/Example/demo.pdf", @"归档 D:\Examples\demo.pdf", @"共享 \\server\example",
            "读 ~/demo", "检查 https://example.invalid", "同步thr_sample的内容", "同步THR_sample的内容",
            "整理00000000-0000-4000-8000-000000000003的笔记", "复核 " + new string('x', 60) + "/private",
            "检查 ／例子", "检查 ＼例子", "附带ＴＨＲ＿sample", "保留正常标题" })
        {
            bool safe = title == "保留正常标题";
            var task = new Job("thr_sample", "example", title, null, 运行中, later, later, null, Questions: 2);
            string hiddenTime = AgendaLine(1, later, false, null);
            string hiddenState = WorkLine(task, false);
            string suffix = safe ? " · " + title : "";
            Check(hiddenTime.Length > 2 && AgendaLine(1, later, false, title) == hiddenTime + suffix,
                "M06 隐藏路径和会话标识，保留日程时间");
            Check(hiddenState.Contains("运行中 · 待答 2") && WorkLine(task, true) == hiddenState + suffix &&
                WorkLine(task with { Project = "未分组", Title = title }, true) == hiddenState + suffix,
                "M06 隐藏项目或对话中的路径和标识，保留工作状态");
        }
        Check(Short("  组会\t安排  ") == "组会 安排" &&
            Short(new string('甲', 49) + "😊乙") == new string('甲', 49) + "😊", "M06 标题按完整字符截断");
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
        var cli = ChatCLI.CodexArgs([]);
        var chat = ChatCLI.ChatArgs("");
        Check(chat.Count(a => a == "--ephemeral") == 1 && !cli.Contains("--ephemeral") && chat[^1] == "-" &&
            cli[^2..].SequenceEqual(["--", "-"]) && chat[..^1].Where(a => a != "--ephemeral").SequenceEqual(cli[..^2]),
            "模型对话与暂存舱共用受限配置，分别使用临时和可返回会话");
        Check(chat.Take(7).SequenceEqual(["--no-daemon", "-a", "never", "exec", "--skip-git-repo-check", "--ephemeral", "--ignore-user-config"]) &&
            chat[7..9].SequenceEqual(["--sandbox", "read-only"]) &&
            !chat.Any(a => a is "--web-search" or "--no-read-memories" or "--no-subagents" or "--disable"), "兼容旧版 Codex 参数");
        foreach (string config in new[] { "web_search=\"disabled\"", "project_doc_max_bytes=0", "skills.bundled.enabled=false",
            "skills.include_instructions=false", "mcp_servers={}", "features.shell_tool=false", "features.apps=false",
            "features.plugins=false", "features.hooks=false", "features.memories=false", "features.multi_agent=false",
            "features.multi_agent_v2=false", "features.browser_use=false", "features.computer_use=false", "features.image_generation=false" })
            Check(chat.Zip(chat.Skip(1)).Any(p => p.First == "-c" && p.Second == config), "Codex 受限配置 " + config);
        Check(ChatCLI.CodexArgs(["one.png", "含空格 two.png"])[^6..].SequenceEqual(
            ["--image", "one.png", "--image", "含空格 two.png", "--", "-"]) &&
            ChatCLI.ChatArgs("model")[^3..].SequenceEqual(["--model", "model", "-"]), "图片和指定模型参数");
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
        SyntheticDb(state, $"""
            ALTER TABLE threads ADD COLUMN project_id TEXT;
            CREATE TABLE projects(id TEXT PRIMARY KEY,name TEXT);
            INSERT INTO projects VALUES('fixture','{new string('甲', 120)}/private');
            UPDATE threads SET project_id='fixture' WHERE id='{id}';
            """);
        var clipped = Read();
        Check(clipped.Project.Length == 120 && clipped.IncompleteName && WorkLine(clipped, true) == WorkLine(clipped, false),
            "M06 本机项目预览先截断时，不分享未经完整检查的名称");
        SyntheticDb(state, $"UPDATE projects SET name='{new string('甲', 120)}';");
        var exact = Read();
        Check(!exact.IncompleteName && WorkLine(exact, true).EndsWith(new string('甲', 50)), "M06 未截断的普通项目名");
        SyntheticDb(state, $"UPDATE threads SET project_id=NULL,cwd=NULL,name='{new string('乙', 200)}/private';");
        var longTitle = Read();
        Check(longTitle.IncompleteName && WorkLine(longTitle, true) == WorkLine(longTitle, false), "M06 对话名超过本机预览长度");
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

        // Exercise the same templates and card metrics as production, with no
        // visible window, real index or provider. Do not persist the sample rows.
        var oldPreferences = prefs;
        var oldRows = current;
        var oldCards = cards;
        try
        {
            prefs = new Preferences { Codex = true, Agy = true };
            current = cards = [finished, done, running, initial];
            var ticker = new List<Action>();
            var work = FloatContent(cards, 4, ticker);
            work.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            Check(work.DesiredSize is { Width: 316, Height: > 330 and < 500 } && ticker.Count == 4, "工作卡片尺寸");
            foreach (var tick in ticker) tick();
            var visible = new Rect(120, 160, work.DesiredSize.Width, work.DesiredSize.Height);
            var bubble = new Rect(510, 48, 64, 49);
            var start = FoldFrame(visible, bubble, 0);
            var mid = FoldFrame(visible, bubble, .5);
            var end = FoldFrame(visible, bubble, 1);
            Check(start.Opacity == 0 && bubble.Contains(start.Bounds) && end.Opacity == 1 &&
                Math.Abs(end.Bounds.Top - visible.Top) < .001 && end.Bounds.Width == visible.Width &&
                mid.Opacity is > 0 and < 1 && mid.Bounds.Width > start.Bounds.Width &&
                Math.Abs(mid.Bounds.Width / mid.Bounds.Height - visible.Width / visible.Height) < 1e-6, "折叠轨迹");
            var page = Jobs();
            page.Measure(new Size(680, 530));
            page.Arrange(new Rect(0, 0, 680, 530));
            foreach (var provider in Enum.GetValues<Provider>())
            {
                prefs.Source = provider;
                var fields = ModelSettings();
                fields.Measure(new Size(590, 500));
                Check(fields.DesiredSize.Height is > 65 and < 380, "模型设置 " + provider);
            }
            prefs.Names = false;
            Check(Project(running) == "" && !JobHelp(running).Contains("合成任务"), "浮窗隐藏名称");
        }
        finally
        {
            prefs = oldPreferences;
            current = oldRows;
            cards = oldCards;
        }
    }

    // Exercise the real Save button with a pending profile edit. Validating
    // only in the credential store would already have discarded the draft.
    static void CheckInvalidReplacement(string replacement)
    {
        static IEnumerable<DependencyObject> Children(DependencyObject node)
        {
            yield return node;
            for (int i = 0; i < VisualTreeHelper.GetChildrenCount(node); i++)
                foreach (var part in Children(VisualTreeHelper.GetChild(node, i))) yield return part;
        }
        if (!Hub.Testing) throw new InvalidOperationException();
        var previous = prefs;
        string previousDraft = draft;
        const Provider kind = Provider.OpenAI;
        var scope = Credentials.Scope(kind, ChatHttp.Target(kind));
        try
        {
            Credentials.Change(scope, "old-fixture");
            draft = "尚未发送";
            prefs = new Preferences { Source = kind };
            var fields = ModelSettings();
            fields.Measure(new Size(640, 480));
            fields.Arrange(new Rect(0, 0, 640, 480));
            fields.UpdateLayout();
            var controls = Children(fields).ToArray();
            controls.OfType<TextBox>().Single().Text = "edited-model";
            controls.OfType<PasswordBox>().Single().Password = replacement;
            var save = controls.OfType<Button>().Single(b => b.Content as string == "保存");
            save.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if (draft != "尚未发送" || Credentials.Read(scope) != "old-fixture" || prefs.Profile(kind) != ModelProfile.Default(kind)
                || !controls.OfType<TextBlock>().Any(b => b.Visibility == Visibility.Visible && b.Text.Contains("2048")))
                throw new InvalidOperationException("M05 无效密钥必须保留旧密钥、模型和未发送的草稿，并提示长度限制。");
        }
        finally
        {
            Credentials.Change(scope, null);
            prefs = previous;
            draft = previousDraft;
        }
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
