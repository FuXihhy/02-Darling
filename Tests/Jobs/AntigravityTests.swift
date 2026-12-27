import Foundation
import SQLite3

/// Synthetic local indices only. Neither app needs to be installed or running.
@MainActor
enum AntigravityTests {
    private static func wait(_ condition: () -> Bool, line: UInt = #line) async throws {
        for _ in 0..<150 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        preconditionFailure("Timed out while checking project sources", line: line)
    }

    /// Antigravity can advertise the next run while its user input timestamp
    /// still refers to the previous turn. Drive polls using a synthetic clock.
    private static func checkTurnClock() {
        let origin = Date(timeIntervalSince1970: 1_800_000_000)
        func time(_ offset: Int) -> Date { origin.addingTimeInterval(Double(offset)) }
        let formatter = ISO8601DateFormatter()
        let first = "antigravity:00000000-0000-4000-8000-000000000001"
        let second = "antigravity:00000000-0000-4000-8000-000000000002"
        func summary(_ id: String, _ status: DarlingJobStatus, _ input: Int, _ modified: Int,
                     _ title: String) -> DarlingJob {
            let start = time(input), change = time(modified)
            return DarlingJob(id: id, turn: formatter.string(from: start), project: "星图集",
                              status: status, updated: change, start: start, end: status.terminal ? change : nil,
                              duration: nil, conversation: title, source: .antigravity)
        }

        for gap in [120, 900] {
            var clock = AntigravityTurnClock()
            var changes = DarlingJobChanges()
            @discardableResult
            func poll(_ at: Int, _ status: DarlingJobStatus, input: Int, modified: Int? = nil,
                      title: String = "检查星图", elapsed: String, event: String? = nil,
                      line: UInt = #line) -> DarlingJob {
                let now = time(at)
                let focus = summary(first, status, input, modified ?? at, title)
                let other = summary(second, .running, -2, at, "生成预览")
                let codex = DarlingJob(id: "thr_fixture", turn: "unrelated", project: "资料整理",
                                       status: .thinking, updated: now, start: time(-180), end: nil, duration: nil)
                let rows = clock.apply(at.isMultiple(of: 2) ? [focus, other, codex] : [codex, other, focus], now: now)
                precondition(rows.count == 3 && rows.contains(codex), line: line)
                let parallel = rows.first { $0.id == second }
                precondition(parallel?.elapsed(now: now) == other.elapsed(now: now), line: line)
                guard let task = rows.first(where: { $0.id == first }) else {
                    preconditionFailure("Missing conversation", line: line)
                }
                precondition(task.status == status && task.conversation == title, line: line)
                precondition(task.elapsed(now: now) == elapsed, line: line)
                precondition(changes.receive([task], now: now) == event, line: line)
                return task
            }

            // Reconnecting with no baseline must not display the age of a
            // previous user input as the duration of a newly observed task.
            var cold = AntigravityTurnClock()
            let joined = cold.apply([summary(first, .running, -gap, 0, "检查星图")], now: time(0))[0]
            precondition(joined.observedTime && joined.elapsed(now: time(0)) == "00:00")
            precondition(joined.elapsedLabel(now: time(0)) == "≈00:00")
            let later = cold.apply([summary(first, .running, -gap, 68, "检查星图")], now: time(68))[0]
            precondition(later.observedTime && later.elapsedLabel(now: time(68)) == "≈01:08")

            var late = AntigravityTurnClock()
            let firstSeen = late.apply([summary(first, .running, -gap, 0, "延迟")], now: time(0))[0]
            let confirmed = late.apply([summary(first, .running, 1, 3, "延迟")], now: time(3))[0]
            precondition(firstSeen.turn == confirmed.turn && confirmed.elapsed(now: time(3)) == "00:03")
            // An unset input may be populated with a previous date only at
            // completion. Keep the same frozen duration on subsequent polls.
            var missing = AntigravityTurnClock()
            let empty = DarlingJob(id: first, turn: "", project: "未分组", status: .running,
                                   updated: .distantPast, start: nil, end: nil, duration: nil, source: .antigravity)
            _ = missing.apply([empty], now: time(0))
            let done = summary(first, .ended, -gap, 12, "延迟")
            for at in [12, 15, 18] {
                let item = missing.apply([done], now: time(at))[0]
                precondition(item.elapsedLabel(now: time(at)) == "≈00:12" && item.end == time(12))
            }
            let staleInput = -gap - 37
            poll(-2, .ended, input: staleInput, modified: -gap, elapsed: "00:37")
            let observed = poll(0, .running, input: staleInput, elapsed: "00:00", event: "running")
            precondition(observed.elapsedLabel(now: time(0)) == "≈00:00")
            poll(3, .running, input: staleInput, elapsed: "00:03")
            // The real input arrives late. It must not produce a second start.
            let corrected = poll(6, .running, input: 0, elapsed: "00:06")
            precondition(!corrected.observedTime && corrected.elapsedLabel(now: time(6)) == "00:06")
            poll(10, .waiting, input: 0, elapsed: "00:10", event: "waiting")
            poll(14, .running, input: 0, elapsed: "00:14", event: "running")
            poll(36, .running, input: 0, elapsed: "00:36")
            poll(60, .running, input: 0, elapsed: "01:00")
            poll(75, .running, input: 0, elapsed: "01:15")
            let ended = poll(84, .ended, input: 0, elapsed: "01:24", event: "completed")
            let renamed = poll(90, .ended, input: 0, title: "十二月星图", elapsed: "01:24")
            // End time also determines when the pinned completion card expires.
            precondition(ended.end == time(84) && renamed.end == ended.end)
            poll(98, .running, input: 98, title: "十二月星图", elapsed: "00:00", event: "running")
        }
        print("PASS Antigravity turn clock, delayed input, independent timers and stable completion expiry")
    }

    static func run(in home: URL) async throws {
        checkTurnClock()
        let fm = FileManager.default
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        let ag = AntigravityJobIndex(home: home)
        let file = home.appendingPathComponent("conversation_summaries.db")
        do { _ = try ag.snapshot(); preconditionFailure("Absent index accepted") }
        catch AntigravityJobIndex.Failure.absent { precondition(!fm.fileExists(atPath: file.path)) }

        let now = Date()
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.calendar = Calendar(identifier: .gregorian)
        stamp.timeZone = TimeZone(secondsFromGMT: 8*3600)
        stamp.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSXXXXX"
        func date(_ age: TimeInterval) -> String { stamp.string(from: now.addingTimeInterval(-age)) }
        func uuid(_ digit: Int) -> String { "ab348a8e-29b6-4131-9260-12341234123\(digit)" }
        func id(_ digit: Int) -> String { "antigravity:" + uuid(digit) }

        exec(file, """
            PRAGMA journal_mode=WAL;
            CREATE TABLE conversation_summaries(
                conversation_id TEXT PRIMARY KEY, title TEXT DEFAULT '', preview TEXT DEFAULT '正文勿用',
                step_count INTEGER DEFAULT 8, last_modified_time DATETIME DEFAULT '\(date(6))',
                last_user_input_time DATETIME DEFAULT '\(date(73.5))', last_user_input_step_index INTEGER DEFAULT 1,
                workspace_uris TEXT DEFAULT '["file:///tmp/Star%20Maps"]', project_id TEXT DEFAULT '\(uuid(9))',
                source TEXT DEFAULT '', status TEXT DEFAULT 'CASCADE_RUN_STATUS_RUNNING',
                not_fully_idle NUMERIC DEFAULT 0, killed NUMERIC DEFAULT 0,
                parent_conversation_id TEXT DEFAULT '', nesting_depth INTEGER DEFAULT 0, raw_summary BLOB
            );
            INSERT INTO conversation_summaries(conversation_id, title) VALUES
              ('\(uuid(0))','周末观星'), ('\(uuid(1))','生成预览'), ('\(uuid(2))','子任务'),
              ('\(uuid(3))','嵌套任务'), ('\(uuid(4))','可能仍有后台活动'), ('\(uuid(5))','已中断'),
              ('\(uuid(6))','过期的运行标记'), ('\(uuid(7))',''), ('\(uuid(8))','空对话'), ('../bad','无效编号');
            UPDATE conversation_summaries SET status='CASCADE_RUN_STATUS_IDLE'
              WHERE conversation_id IN ('\(uuid(1))','\(uuid(4))','\(uuid(5))');
            UPDATE conversation_summaries SET parent_conversation_id='\(uuid(0))' WHERE conversation_id='\(uuid(2))';
            UPDATE conversation_summaries SET nesting_depth=1 WHERE conversation_id='\(uuid(3))';
            UPDATE conversation_summaries SET not_fully_idle=1 WHERE conversation_id='\(uuid(4))';
            UPDATE conversation_summaries SET killed=1 WHERE conversation_id='\(uuid(5))';
            UPDATE conversation_summaries SET last_modified_time='\(date(1900))', last_user_input_time='\(date(2000))'
              WHERE conversation_id='\(uuid(6))';
            UPDATE conversation_summaries SET status='UNRECOGNIZED',workspace_uris='not JSON'
              WHERE conversation_id='\(uuid(7))';
            UPDATE conversation_summaries SET step_count=0 WHERE conversation_id='\(uuid(8))';
            """)
        exec(file, """
            UPDATE conversation_summaries SET last_user_input_time='2026-12-25 12:01:02Z',
                last_modified_time='2026-12-25 12:01:12Z' WHERE conversation_id='\(uuid(1))'
            """)
        let ten = try ag.snapshot(now: now).first { $0.id == id(1) }
        precondition(ten?.elapsed(now: now) == "00:10")
        exec(file, "UPDATE conversation_summaries SET last_user_input_time='\(date(73.5))', last_modified_time='\(date(6))' WHERE conversation_id='\(uuid(1))'")
        let before = try Data(contentsOf: file)
        let snapshot = try ag.snapshot(now: now)
        let after = try Data(contentsOf: file)
        precondition(before == after)
        let rows = Dictionary(uniqueKeysWithValues: snapshot.map { ($0.id, $0) })
        precondition(Set(rows.keys) == Set([0,1,4,5,6,7].map(id)))
        precondition(snapshot.allSatisfy { $0.source == .antigravity })
        let first = rows[id(0)]!
        precondition(first.status == .running && first.conversation == "周末观星")
        precondition(first.project == "Star Maps" && first.projectName(hidden: true) == nil)
        precondition(first.openTitle == "打开 Antigravity" && first.link?.absoluteString == "darling-job://antigravity")
        precondition(!first.help(hidden: true).contains("观星") && !first.help(hidden: true).contains("Maps"))
        precondition(abs(first.updated.timeIntervalSince(now) + 6) < 0.01)
        precondition(rows[id(1)]?.status == .ended && rows[id(1)]?.elapsed(now: now) == "01:07")
        precondition(rows[id(5)]?.status == .interrupted)
        precondition([4,6,7].allSatisfy { rows[id($0)]?.status == .unknown })
        precondition(rows[id(7)]?.conversation == nil && rows[id(7)]?.project == "未分组")
        precondition(snapshot.allSatisfy { !$0.help(hidden: false).contains("正文勿用") && !$0.help(hidden: false).contains("/tmp/") })
        print("PASS Antigravity status, stale/partial activity, parent filtering, time zone and private labels")

        // macOS can retain WAL sidecars after sqlite3_close. Copy the fully
        // checkpointed database to simulate the desktop app's closed index.
        exec(file, "PRAGMA wal_checkpoint(TRUNCATE)")
        let closed = home.appendingPathComponent("closed")
        try fm.createDirectory(at: closed, withIntermediateDirectories: true)
        let copy = closed.appendingPathComponent(file.lastPathComponent)
        try fm.copyItem(at: file, to: copy)
        let offline = AntigravityJobIndex(home: closed)
        let baseline = try offline.snapshot(now: now)
        precondition(baseline == snapshot)
        // A half-created WAL must not silently fall back to the stale main file.
        let wal = URL(fileURLWithPath: copy.path + "-wal")
        try Data().write(to: wal, options: .withoutOverwriting)
        do { _ = try offline.snapshot(now: now); preconditionFailure("Accepted incomplete WAL") }
        catch AntigravityJobIndex.Failure.unavailable { }
        try fm.removeItem(at: wal)

        // On desktop 2.43 the agent reports RUNNING before its first step.
        // Keep idle drafts out, and tolerate a blank workspace in No Project.
        exec(file, "UPDATE conversation_summaries SET not_fully_idle=1,workspace_uris='' WHERE conversation_id='\(uuid(8))'")
        let starting = try ag.snapshot(now: now).first { $0.id == id(8) }
        precondition(starting?.status == .running && starting?.project == "未分组")
        exec(file, "UPDATE conversation_summaries SET status='CASCADE_RUN_STATUS_IDLE',not_fully_idle=0 WHERE conversation_id='\(uuid(8))'")
        let emptyAgain = try ag.snapshot(now: now)
        precondition(emptyAgain == snapshot)
        exec(file, """
            UPDATE conversation_summaries SET status='CASCADE_RUN_STATUS_RUNNING',not_fully_idle=1,
                   last_user_input_time='0001-01-01 00:00:00Z',last_modified_time='0001-01-01 00:00:00Z'
             WHERE conversation_id='\(uuid(8))'
            """)
        var opening = AntigravityTurnClock()
        let zero = try ag.snapshot(now: now).first { $0.id == id(8) }!
        precondition(zero.start == nil && zero.status == .running)
        let fresh = opening.apply([zero], now: now)[0]
        precondition(fresh.elapsedLabel(now: now) == "≈00:00")
        exec(file, "UPDATE conversation_summaries SET step_count=1, last_user_input_time='\(date(1))', last_modified_time='\(date(1))' WHERE conversation_id='\(uuid(8))'")
        let real = try ag.snapshot(now: now.addingTimeInterval(4)).first { $0.id == id(8) }!
        let adjusted = opening.apply([real], now: now.addingTimeInterval(4))[0]
        precondition(adjusted.turn == fresh.turn && !adjusted.observedTime && adjusted.start == real.start)
        let stale = opening.apply([zero], now: now.addingTimeInterval(1801))[0]
        precondition(stale.status == .unknown)
        exec(file, "UPDATE conversation_summaries SET step_count=0, status='CASCADE_RUN_STATUS_IDLE',not_fully_idle=0 WHERE conversation_id='\(uuid(8))'")
        print("PASS active first step, blank workspace, zero dates, timestamp correction and abandoned draft")

        // Keep a writer open so a reader ignoring the WAL would miss the transition.
        var writer: OpaquePointer?
        precondition(sqlite3_open(file.path, &writer) == SQLITE_OK)
        defer { sqlite3_close(writer) }
        let finish = "UPDATE conversation_summaries SET status='CASCADE_RUN_STATUS_IDLE', last_modified_time='\(date(1))' WHERE conversation_id='\(uuid(0))'"
        precondition(sqlite3_exec(writer, finish, nil, nil, nil) == SQLITE_OK)
        let finished = try ag.snapshot(now: now)
        var changes = DarlingJobChanges()
        precondition(changes.receive(snapshot, now: now) == nil)
        precondition(changes.receive(finished, now: now) == "completed")
        precondition(changes.receive(finished, now: now) == nil)
        let nextTurn = """
            UPDATE conversation_summaries SET status='CASCADE_RUN_STATUS_WAITING_FOR_APPROVAL',
                last_user_input_time='\(date(0.5))', last_modified_time='\(date(0))'
              WHERE conversation_id='\(uuid(0))'
            """
        precondition(sqlite3_exec(writer, "BEGIN; \(nextTurn)", nil, nil, nil) == SQLITE_OK)
        let uncommitted = try ag.snapshot(now: now)
        precondition(uncommitted == finished)
        precondition(sqlite3_exec(writer, "COMMIT", nil, nil, nil) == SQLITE_OK)
        let next = try ag.snapshot(now: now)
        precondition(changes.receive(next, now: now) == "waiting")
        precondition(sqlite3_exec(writer, "UPDATE conversation_summaries SET status='CASCADE_RUN_STATUS_IDLE' WHERE conversation_id='\(uuid(0))'", nil, nil, nil) == SQLITE_OK)
        print("PASS live Antigravity WAL and one completion per turn")

        // Reuse the very same UUID across providers to exercise stable card identity.
        let codex = DarlingJobIndex(home: home)
        let t = Int(now.timeIntervalSince1970)
        exec(home.appendingPathComponent("state_5.sqlite"), """
            CREATE TABLE threads(id TEXT PRIMARY KEY, archived INTEGER, updated_at INTEGER, name TEXT);
            INSERT INTO threads VALUES ('\(uuid(0))',0,\(t),'生成周报');
            """)
        let history = home.appendingPathComponent("thread_history_1.sqlite")
        exec(history, """
            CREATE TABLE thread_turns(thread_id TEXT,turn_id TEXT,status TEXT,rollout_ordinal INT,started_at INT);
            INSERT INTO thread_turns VALUES ('\(uuid(0))','round-a','inProgress',0,\(t-4));
            """)
        let store = JobStore(directory: home, index: codex, antigravityIndex: ag)
        store.floating = false
        var events: [String] = []
        store.onEvent = { events.append($0) }
        precondition(!store.anyEnabled)
        store.antigravityEnabled = true
        try await wait { store.jobs.count == snapshot.count }
        precondition(!store.enabled && store.anyEnabled && store.jobs.allSatisfy { $0.source == .antigravity })
        store.enabled = true
        try await wait { store.jobs.count == snapshot.count + 1 }
        let signals = WorkSignals(store.foreground)
        precondition(signals.active == 1 && signals.ended == 2 && events.isEmpty)
        precondition(Set(store.jobs.map(\.id)).count == store.jobs.count)
        precondition(DarlingJobFilter.all.apply(to: store.jobs, project: nil, query: "Antigravity", hidden: false).count == snapshot.count)
        for hidden in [true, false] {
            let filtered = DarlingJobFilter.all.apply(to: store.jobs, project: nil, query: "", hidden: hidden, source: .antigravity)
            precondition(filtered.count == snapshot.count && filtered.allSatisfy { $0.source == .antigravity })
            let original = DarlingJobFilter.all.apply(to: store.jobs, project: nil, query: "", hidden: hidden, source: .codex)
            precondition(original.count == 1 && original[0].source == .codex)
        }
        let card = store.jobs.first { $0.id == first.id }!
        var reminders: [(String, URL?, Set<Int>)] = []
        store.onReminder = { title, _, link, offsets in reminders.append((title, link, offsets)) }
        store.hidden = true
        precondition(store.remind(card, .later) && reminders.count == 1)
        precondition(reminders[0].1 == first.link && !reminders[0].0.contains("观星") && !reminders[0].0.contains("Maps"))
        precondition(store.remind(card, at: Date().addingTimeInterval(4 * 86400), offsets: [0,37,2880]))
        precondition(reminders.count == 2 && reminders[1].1 == first.link && reminders[1].2 == [0,37,2880])
        store.stop()

        let prefs = try Data(contentsOf: home.appendingPathComponent("job-display-v1.json"))
        let settings = try JSONSerialization.jsonObject(with: prefs) as! [String:Any]
        precondition(Set(settings.keys) == ["enabled","antigravityEnabled","hidden","floating","retention","collapsed"])
        let restored = JobStore(directory: home, index: codex, antigravityIndex: ag)
        defer { restored.stop() }
        precondition(restored.enabled && restored.antigravityEnabled && restored.hidden && !restored.floating)
        try await wait { restored.jobs.count == snapshot.count + 1 }
        restored.antigravityEnabled = false
        try await wait { restored.jobs.count == 1 && restored.jobs.first?.source == .codex }
        precondition(restored.anyEnabled && restored.issue == nil && restored.partialIssue == nil)
        restored.antigravityEnabled = true
        try await wait { restored.jobs.count == snapshot.count + 1 }
        restored.enabled = false
        try await wait { restored.jobs.count == snapshot.count }
        precondition(restored.anyEnabled && restored.jobs.allSatisfy { $0.source == .antigravity })
        print("PASS independent switches, mixed counts, private reminders and restored opt-in")

        // Either index can become unavailable during an app update.
        precondition(sqlite3_exec(writer, "ALTER TABLE conversation_summaries RENAME TO paused", nil, nil, nil) == SQLITE_OK)
        restored.enabled = true
        try await wait { restored.partialIssue != nil && restored.jobs.count == 1 }
        precondition(restored.issue == nil && restored.jobs.first?.source == .codex && restored.activeCount == 1)
        precondition(sqlite3_exec(writer, "ALTER TABLE paused RENAME TO conversation_summaries", nil, nil, nil) == SQLITE_OK)
        restored.refresh()
        try await wait { restored.partialIssue == nil && restored.jobs.count == snapshot.count + 1 }
        exec(history, "DROP TABLE thread_turns;")
        restored.refresh()
        try await wait { restored.partialIssue != nil }
        precondition(restored.issue == nil && restored.jobs.count == snapshot.count && restored.updated != nil)
        precondition(sqlite3_exec(writer, "DROP TABLE conversation_summaries", nil, nil, nil) == SQLITE_OK)
        restored.refresh()
        try await wait { restored.issue != nil && restored.jobs.isEmpty }
        precondition(restored.partialIssue == nil && restored.foreground.isEmpty)
        restored.enabled = false
        restored.antigravityEnabled = false
        precondition(!restored.anyEnabled && restored.issue == nil && restored.partialIssue == nil)
        print("PASS failed index isolation, all-offline handling and disconnect cleanup")
    }
}
