import Foundation
import Darwin
import SQLite3

enum DarlingJobStatus: String, Sendable, CaseIterable {
    case running = "运行中"
    case thinking = "思考中"
    case reviewing = "正在检查"
    case waiting = "等待确认"
    case ended = "本轮结束"
    case interrupted = "中断"
    case failed = "失败"
    case unknown = "状态未知"

    var active: Bool { self == .running || self == .thinking || self == .reviewing }
    var terminal: Bool { self == .ended || self == .failed || self == .interrupted }
    var event: String? {
        switch self {
        case .running, .thinking, .reviewing: return "running"
        case .waiting: return "waiting"
        case .ended: return "completed"
        case .failed: return "error"
        default: return nil
        }
    }

    /// Only use explicit state markers. A tool invocation or silence is not proof of approval or success.
    static func read(_ raw: String?, pendingItem: String?, lastSeen: Date, now: Date) -> Self {
        switch raw {
        case "completed": return .ended
        case "interrupted", "aborted": return .interrupted
        case "failed": return .failed
        default: break
        }
        guard (-60...1800).contains(now.timeIntervalSince(lastSeen)) else { return .unknown }
        switch raw {
        case "waitingOnApproval", "waitingOnUserInput": return .waiting
        case "inProgress", "in_progress":
            switch pendingItem {
            case "approvalRequest", "waitingOnApproval", "requestUserInput": return .waiting
            case "reasoning": return .thinking
            case "review", "reviewInProgress": return .reviewing
            default: return .running
            }
        default: return .unknown
        }
    }
}

struct DarlingJob: Identifiable, Equatable, Sendable {
    let id: String
    let turn: String
    let project: String
    let status: DarlingJobStatus
    let updated: Date
    let start: Date?
    let end: Date?
    let duration: TimeInterval?
    var conversation: String? = nil

    var link: URL? {
        guard Self.validID(id) else { return nil }
        return URL(string: "codex://threads/\(id)")
    }

    static func validID(_ s: String) -> Bool {
        UUID(uuidString: s) != nil || s.range(of: #"^thr_[a-zA-Z0-9_-]{1,120}\z"#, options: .regularExpression) != nil
    }
    /// IDs are for navigation and matching only, including in privacy mode.
    func label(hidden: Bool) -> String {
        if hidden { return "已隐藏的对话" }
        if let conversation { return conversation }
        return project == "未分组" ? "未命名对话" : "\(project) · 未命名对话"
    }
    func projectName(hidden: Bool) -> String? {
        guard !hidden, conversation != nil, project != "未分组", project != conversation else { return nil }
        return project
    }
    func help(hidden: Bool) -> String {
        let components = [label(hidden: hidden), projectName(hidden: hidden), "打开 Codex 会话"]
        return components.compactMap { $0 }.joined(separator: " · ")
    }

    func elapsed(now: Date) -> String? {
        let seconds: Double?
        if status.active || status == .waiting { seconds = start.map { now.timeIntervalSince($0) } }
        else if status.terminal { seconds = duration ?? start.flatMap { s in end.map { $0.timeIntervalSince(s) } } }
        else { seconds = nil }
        guard let seconds, seconds.isFinite, (0..<3_153_600_000).contains(seconds) else { return nil }
        let n = Int(seconds)
        if n >= 3600 { return String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) }
        return String(format: "%02d:%02d", n / 60, n % 60)
    }
}

enum DarlingJobIndexError: LocalizedError {
    case absent, incompatible, unavailable
    var errorDescription: String? {
        switch self {
        case .absent: return "未找到本机 Codex 项目或轮次索引。请在本机运行一次 Codex。"
        case .incompatible: return "Codex 索引格式与当前版本不兼容。已停止推断状态。"
        case .unavailable: return "暂时无法只读访问 Codex 索引，稍后会重试。"
        }
    }
}

/// One short-lived read-only connection per database. No ATTACH, migrations, hooks, or transcript access.
private final class DarlingIndexDB {
    let db: OpaquePointer

    init(_ file: URL) throws {
        guard FileManager.default.fileExists(atPath: file.path) else { throw DarlingJobIndexError.absent }
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_PRIVATECACHE | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_NOFOLLOW
        guard let parent = realpath(file.deletingLastPathComponent().path, nil) else { throw DarlingJobIndexError.unavailable }
        defer { free(parent) }
        let path = String(cString: parent) + "/" + file.lastPathComponent
        guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK,
              let opened = handle, sqlite3_db_readonly(opened, "main") == 1 else {
            if let handle { sqlite3_close(handle) }
            throw DarlingJobIndexError.unavailable
        }
        db = opened
        sqlite3_busy_timeout(opened, 120)
        sqlite3_limit(opened, SQLITE_LIMIT_LENGTH, 1 << 24)
        sqlite3_exec(opened, "PRAGMA trusted_schema=OFF; PRAGMA query_only=ON", nil, nil, nil)
    }
    deinit { sqlite3_close(db) }

    func read(_ sql: String, bindings: [String] = []) throws -> [[String:String]] {
        var handle: OpaquePointer?
        let result = sqlite3_prepare_v2(db, sql, -1, &handle, nil)
        guard result == SQLITE_OK, let stmt = handle else {
            if result == SQLITE_BUSY || result == SQLITE_LOCKED { throw DarlingJobIndexError.unavailable }
            throw DarlingJobIndexError.incompatible
        }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_stmt_readonly(stmt) == 1 else { throw DarlingJobIndexError.incompatible }
        for (index, value) in bindings.enumerated() {
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            guard sqlite3_bind_text(stmt, Int32(index + 1), value, -1, transient) == SQLITE_OK else {
                throw DarlingJobIndexError.incompatible
            }
        }
        let fields = (0..<sqlite3_column_count(stmt)).map { String(cString: sqlite3_column_name(stmt, $0)) }
        var rows = [[String:String]]()
        while true {
            try Task.checkCancellation()
            switch sqlite3_step(stmt) {
            case SQLITE_DONE: return rows
            case SQLITE_ROW:
                var row = [String:String]()
                for (i,key) in fields.enumerated() {
                    if let cell = sqlite3_column_text(stmt, Int32(i)) {
                        row[key] = String(cString: cell)
                    }
                }
                rows.append(row)
            default: throw DarlingJobIndexError.unavailable
            }
        }
    }
    func fields(_ table: String) throws -> Set<String> {
        Set(try read("PRAGMA table_info(\(table))").compactMap { $0["name"] })
    }
}

struct DarlingJobIndex: Sendable {
    let home: URL
    static var local: Self {
        if let path = ProcessInfo.processInfo.environment["CODEX_HOME"], path.hasPrefix("/") {
            return Self(home: URL(fileURLWithPath: path, isDirectory: true))
        }
        return Self(home: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex"))
    }

    private func time(_ s: String?) -> Date? {
        guard let v = s.flatMap(Double.init), v.isFinite, v > 0 else { return nil }
        let seconds = v > 10_000_000_000 ? v / 1000 : v
        guard seconds < 253402300800 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    /// Codex stores the conversation name separately. The older "title" column
    /// may hold the first user prompt, so it must not be used as a name fallback.
    private func clean(_ raw: String?, threadID: String) -> String? {
        guard let raw else { return nil }
        let pieces = raw.prefix(512).split { $0.isWhitespace || $0.isNewline }
        let text = pieces.joined(separator: " ").unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !(0x202A...0x202E).contains($0.value)
        }
        let name = String(String(text).prefix(200))
        guard !name.isEmpty, !DarlingJob.validID(name),
              name.caseInsensitiveCompare(threadID) != .orderedSame,
              name.caseInsensitiveCompare(String(threadID.suffix(6))) != .orderedSame else { return nil }
        return name
    }

    private func project(_ row: [String:String], id: String) -> String {
        if let name = clean(row["project"], threadID: id) { return name }
        guard let path = row["folder"], path.hasPrefix("/"),
              path != FileManager.default.homeDirectoryForCurrentUser.path else { return "未分组" }
        // Retain only the last component. A home directory may reveal a login name.
        let parts = path.split(separator: "/")
        guard let leaf = parts.last, leaf != ".", leaf != "..",
              !(parts.first == "Users" && parts.count <= 2),
              let name = clean(String(leaf), threadID: id) else { return "未分组" }
        return name
    }

    /// Only consult the small name index if SQLite has no name for a thread.
    /// Decode the two metadata fields from its tail, never a transcript or preview.
    private func indexedNames(for ids: Set<String>) -> [String:String] {
        guard !ids.isEmpty else { return [:] }
        struct Entry: Decodable { let id: String; let thread_name: String }
        let file = home.appendingPathComponent("session_index.jsonl")
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return [:] }
        let reader = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? reader.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return [:] }
        let limit = 512 * 1024
        let offset = max(0, info.st_size - off_t(limit))
        guard (try? reader.seek(toOffset: UInt64(offset))) != nil,
              let buffer = try? reader.read(upToCount: limit) else { return [:] }
        var result = [String:String]()
        let decoder = JSONDecoder()
        for line in buffer.split(separator: 10).reversed() {
            guard !Task.isCancelled else { break }
            guard line.count < 8192, let entry = try? decoder.decode(Entry.self, from: line),
                  ids.contains(entry.id), result[entry.id] == nil else { continue }
            result[entry.id] = clean(entry.thread_name, threadID: entry.id)
            if result.count == ids.count { break }
        }
        return result
    }

    func snapshot(now: Date = Date()) throws -> [DarlingJob] {
        try Task.checkCancellation()
        let state = try DarlingIndexDB(home.appendingPathComponent("state_5.sqlite"))
        let hist = try DarlingIndexDB(home.appendingPathComponent("thread_history_1.sqlite"))
        let columns = try state.fields("threads")
        let turns = try hist.fields("thread_turns")
        guard columns.isSuperset(of: ["id","archived","updated_at"]),
              turns.isSuperset(of: ["thread_id","turn_id","status","rollout_ordinal"]) else {
            throw DarlingJobIndexError.incompatible
        }
        let hasProjects = try state.fields("projects").isSuperset(of: ["id","name"]) && columns.contains("project_id")
        let noChildren = try state.fields("thread_spawn_edges").contains("child_thread_id")
        let attached = columns.contains("attached_thread_parent_id")
        let name = columns.contains("name") ? "substr(t.name,1,512)" : "NULL"
        let folder = columns.contains("cwd") ? "substr(t.cwd,1,4096)" : "NULL"
        let threads = try state.read("""
            SELECT t.id, t.updated_at, \(hasProjects ? "substr(p.name,1,120)" : "NULL") AS project,
                   \(name) AS conversation, \(folder) AS folder
              FROM threads t \(hasProjects ? "LEFT JOIN projects p ON t.project_id = p.id" : "")
              WHERE t.archived=0 \(attached ? "AND t.attached_thread_parent_id IS NULL" : "")
              \(noChildren ? "AND NOT EXISTS (SELECT 1 FROM thread_spawn_edges e WHERE e.child_thread_id=t.id)" : "")
              ORDER BY t.updated_at DESC, t.id LIMIT 80
            """).filter { $0["id"].map(DarlingJob.validID) == true }
        guard !threads.isEmpty else { return [] }
        let names = ["started_at","completed_at","duration_ms"].filter(turns.contains)
        let extras = names.map { ", t." + $0 }.joined()
        let ids = threads.compactMap { $0["id"] }
        var conversations = [String:String]()
        for thread in threads {
            guard let id = thread["id"] else { continue }
            conversations[id] = clean(thread["conversation"], threadID: id)
        }
        let missing = Set(ids).subtracting(conversations.keys)
        conversations.merge(indexedNames(for: missing)) { current, _ in current }
        let values = ids.map { _ in "(?)" }.joined(separator: ",")
        let latest = try hist.read("""
            WITH ids(id) AS (VALUES \(values))
            SELECT t.thread_id, t.turn_id, t.status \(extras)
              FROM ids JOIN thread_turns t ON t.thread_id=ids.id
             AND t.rollout_ordinal=(
                SELECT MAX(a.rollout_ordinal) FROM thread_turns a WHERE a.thread_id=ids.id
             )
            """, bindings: ids)
        let byID = Dictionary(latest.compactMap { row in row["thread_id"].map { ($0, row) } },
                              uniquingKeysWith: { first, _ in first })
        let hasItems = try hist.fields("thread_items").isSuperset(of:
            ["thread_id","turn_id","item_type","rollout_ordinal","created_at_ms","completed_at_ms"])
        return try threads.compactMap { row in
            guard let id = row["id"] else { return nil }
            let turn = byID[id] ?? [:]
            let turnID = turn["turn_id"] ?? ""
            let start = time(turn["started_at"])
            let end = time(turn["completed_at"])
            var pending: String?
            var last = end ?? start ?? time(row["updated_at"]) ?? .distantPast
            if hasItems, ["inProgress","in_progress","waitingOnApproval","waitingOnUserInput"].contains(turn["status"] ?? "") {
                let item = try hist.read("""
                    SELECT item_type,created_at_ms,completed_at_ms FROM thread_items
                     WHERE thread_id=? AND turn_id=? ORDER BY rollout_ordinal DESC LIMIT 1
                    """, bindings: [id,turnID]).first
                if item?["completed_at_ms"] == nil { pending = item?["item_type"] }
                if let when = time(item?["completed_at_ms"] ?? item?["created_at_ms"]) { last = max(last, when) }
            }
            let status = DarlingJobStatus.read(turn["status"], pendingItem: pending, lastSeen: last, now: now)
            return DarlingJob(id: id, turn: turnID, project: project(row, id: id), status: status,
                              updated: last, start: start, end: end,
                              duration: turn["duration_ms"].flatMap(Double.init).map { $0 / 1000 },
                              conversation: conversations[id])
        }
    }
}
