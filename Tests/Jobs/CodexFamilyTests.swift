import Foundation

/// A Codex thread can keep its public ID while its newer turns are keyed by
/// the second UUID in its rollout filename. All fixtures are synthetic.
enum CodexFamilyTests {
    static func run(in home: URL) throws {
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let state = home.appendingPathComponent("state_5.sqlite")
        let history = home.appendingPathComponent("thread_history_1.sqlite")
        let index = DarlingJobIndex(home: home)
        let t = 1_800_000_000
        let now = Date(timeIntervalSince1970: Double(t))
        let root = "17899a66-81e1-47ef-abdc-112233445500"
        let alias = "17899a66-81e1-47ef-abdc-112233445501"
        let named = "17899a66-81e1-47ef-abdc-112233445502"
        let unnamed = "17899a66-81e1-47ef-abdc-112233445503"
        func path(_ owner: String) -> String {
            "/tmp/sessions/rollout-2026-11-01T20-59-32-\(owner)_\(alias).jsonl"
        }
        exec(state, """
            CREATE TABLE threads(id TEXT PRIMARY KEY, archived INTEGER, updated_at INTEGER,
                attached_thread_parent_id TEXT, name TEXT, project_id TEXT, cwd TEXT);
            CREATE TABLE projects(id TEXT PRIMARY KEY, name TEXT);
            CREATE TABLE thread_spawn_edges(parent_thread_id TEXT, child_thread_id TEXT PRIMARY KEY, status TEXT);
            INSERT INTO projects VALUES ('p','星图集');
            INSERT INTO threads VALUES
              ('\(root)',0,\(t-18),NULL,'校对十二月星图','p','/tmp/charts'),
              ('\(named)',0,\(t-1),NULL,'子任务名称',NULL,'/tmp/worker'),
              ('\(unnamed)',0,\(t-2),NULL,NULL,NULL,'/tmp/other');
            INSERT INTO thread_spawn_edges VALUES ('\(root)','\(named)','open'), ('\(root)','\(unnamed)','open');
            """)
        exec(history, """
            CREATE TABLE thread_turns(thread_id TEXT, turn_id TEXT, status TEXT, rollout_ordinal INTEGER,
                started_at INTEGER, completed_at INTEGER, duration_ms INTEGER);
            CREATE UNIQUE INDEX turns ON thread_turns(thread_id,rollout_ordinal);
            CREATE TABLE thread_items(thread_id TEXT, turn_id TEXT, item_type TEXT, rollout_ordinal INTEGER,
                created_at_ms INTEGER, completed_at_ms INTEGER);
            INSERT INTO thread_turns VALUES
              ('\(root)','old','interrupted',28,\(t-3700),\(t-3600),100000),
              ('\(alias)','new','inProgress',1,\(t-89),NULL,NULL),
              ('\(named)','a','inProgress',1,\(t-10),NULL,NULL),
              ('\(unnamed)','b','inProgress',1,\(t-30),NULL,NULL);
            INSERT INTO thread_items VALUES
              ('\(alias)','new','reasoning',2,\((t-18)*1000),NULL),
              ('\(named)','a','reasoning',2,\((t-1)*1000),NULL),
              ('\(unnamed)','b','review',2,\((t-2)*1000),NULL);
            """)

        func card() throws -> DarlingJob {
            let rows = try index.snapshot(now: now)
            precondition(rows.count == 1, "Expected one parent card despite the two active workers")
            let job = rows[0]
            precondition(job.source == .codex && job.id == root && job.link?.absoluteString == "codex://threads/\(root)")
            precondition(job.conversation == "校对十二月星图" && job.projectName(hidden: false) == "星图集")
            precondition(!job.help(hidden: false).contains(alias) && !job.help(hidden: true).contains("星图"))
            return job
        }

        // Neither a legacy database nor a filename belonging to someone else
        // permits using the suffix UUID or borrowing activity from children.
        let legacy = try card()
        precondition(legacy.status == .interrupted && legacy.turn == "old")
        exec(state, """
            ALTER TABLE threads ADD COLUMN rollout_path TEXT;
            UPDATE threads SET rollout_path='\(path(named))' WHERE id='\(root)';
            """)
        let foreign = try card()
        precondition(foreign == legacy)
        exec(state, "UPDATE threads SET rollout_path='\(path(root))' WHERE id='\(root)';")

        // Ordinals are local to each history key. Turn 1 can be newer than 28.
        let thinking = try card()
        precondition(thinking.status == .thinking && thinking.turn == "new" && thinking.end == nil)
        precondition(WorkSignals([thinking]).active == 1 && thinking.elapsed(now: now) == "01:29")
        var changes = DarlingJobChanges()
        precondition(changes.receive([thinking], now: now) == nil)
        let folder = home.appendingPathComponent("sessions/2026/11/01")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(URL(fileURLWithPath: path(root)).lastPathComponent)
        func point(at url: URL) {
            exec(state, "UPDATE threads SET rollout_path='\(url.path.replacingOccurrences(of: "'", with: "''"))' WHERE id='\(root)';")
        }
        func append(_ value: String) throws {
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(value.utf8))
        }
        func expect(_ count: Int, _ status: DarlingJobStatus = .thinking) throws {
            let current = try card()
            precondition(current.pendingQuestions == count && current.status == status)
        }
        func request(_ id: String, turn: String = "new") -> String {
            #"{"type":"response_item","payload":{"type":"function_call","status":"completed","name":"request_user_input_async","arguments":"{}","call_id":"call_\#(id)","internal_chat_message_metadata_passthrough":{"turn_id":"\#(turn)"}}}"# + "\n"
        }
        func reply(_ id: String, tag: String = "reply", role: String = "user") -> String {
            #"{"type":"response_item","payload":{"type":"message","role":"\#(role)","content":[{"type":"input_text","text":"<send_user_message_question_\#(tag)>\n[{\"questionItemId\":\"[\\\"request_user_input_async\\\",\\\"call_\#(id)\\\",0]\",\"answer\":\"mock\"}]"}]}}"# + "\n"
        }
        let ack = #"{"type":"response_item","payload":{"type":"function_call_output","call_id":"call_a","output":"accepted"}}"# + "\n"
        let start = #"{"type":"event_msg","payload":{"type":"task_started","turn_id":"new"}}"# + "\n"
        let end = #"{"type":"event_msg","payload":{"type":"turn_aborted","turn_id":"new"}}"# + "\n"
        point(at: file)
        try expect(0)
        try Data((start + request("old", turn: "old") + request("a") + ack).utf8).write(to: file)
        try expect(1)
        try expect(1)
        try append(request("a") + reply("a", role: "assistant") + reply("b") + request("b"))
        try expect(2)
        try append(String(reply("a").dropLast()))
        try expect(2)
        try append("\n")
        try expect(1)
        try append(reply("b", tag: "dismissed"))
        try expect(0)
        try append(request("c") + end)
        try expect(0)
        try append(request("failed").replacingOccurrences(of: "completed", with: "failed"))
        try append(#"{"type":"compacted","payload":{"history":["# + request("copied").dropLast() + "]}}\n")
        try expect(0)
        // A large record can straddle the initial tail. Ignore both the old
        // request beyond the cap and the cut record; still see the new one.
        var long = Data(request("earlier").utf8)
        long.append(Data(repeating: 32, count: 8 * 1024 * 1024))
        long.append(Data(("\n" + request("current")).utf8))
        try long.write(to: file, options: .atomic)
        try expect(1)
        try append(reply("current"))
        try expect(0)
        try Data((start + request("d")).utf8).write(to: file, options: .atomic)
        try expect(1)
        let stale = try index.snapshot(now: now.addingTimeInterval(1900))
        precondition(stale.first?.status == .unknown && stale.first?.pendingQuestions == 0)
        try expect(1)

        let offsite = home.appendingPathComponent(file.lastPathComponent)
        try FileManager.default.moveItem(at: file, to: offsite)
        point(at: offsite)
        try expect(0)
        point(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: offsite)
        try expect(0)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: offsite, to: file)
        let linked = home.appendingPathComponent("sessions/2025")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: home.appendingPathComponent("sessions/2026"))
        point(at: linked.appendingPathComponent("11/01").appendingPathComponent(file.lastPathComponent))
        try expect(0)
        point(at: file)
        try expect(1)
        print("PASS concurrent async questions, immediate ACK, split reply, dismissal, rotation, stale turns and symlink refusal")
        exec(history, """
            INSERT INTO thread_items VALUES ('\(alias)','new','approvalRequest',3,\((t-6)*1000),NULL);
            """)
        let waiting = try card()
        precondition(waiting.status == .waiting && waiting.pendingQuestions == 1 && changes.receive([waiting], now: now) == "waiting")
        exec(history, """
            UPDATE thread_turns SET status='completed',completed_at=\(t-5),duration_ms=84000
              WHERE thread_id='\(alias)' AND turn_id='new';
            """)
        let finished = try card()
        precondition(finished.status == .ended && finished.pendingQuestions == 0 && finished.elapsed(now: now) == "01:24")
        precondition(changes.receive([finished], now: now) == "completed")
        precondition(changes.receive([finished], now: now) == nil)
        print("PASS Codex secondary history key, real parent identity and authoritative completion over active workers")

        // The original ID may resume receiving newer turns.
        exec(history, """
            INSERT INTO thread_turns VALUES ('\(root)','latest','inProgress',29,\(t-4),NULL,NULL);
            INSERT INTO thread_items VALUES ('\(root)','latest','review',30,\((t-3)*1000),NULL);
            """)
        let resumed = try card()
        precondition(resumed.status == .reviewing && resumed.turn == "latest" && resumed.pendingQuestions == 0)

        // Another conversation owns the suffix UUID and must remain separate.
        exec(state, """
            INSERT INTO threads VALUES ('\(alias)',0,\(t-1),NULL,'另一场观测',NULL,'/tmp/other',NULL);
            """)
        exec(history, """
            INSERT INTO thread_turns VALUES ('\(alias)','other','inProgress',2,\(t-2),NULL,NULL);
            INSERT INTO thread_items VALUES ('\(alias)','other','requestUserInput',3,\((t-1)*1000),NULL);
            """)
        let independent = try index.snapshot(now: now)
        precondition(independent.count == 2 && independent.first(where: { $0.id == root }) == resumed)
        let other = independent.first { $0.id == alias }
        precondition(other?.conversation == "另一场观测" && other?.status == .waiting)
        print("PASS Codex original ID recovery, legacy schema and unrelated history key isolation")
    }
}
