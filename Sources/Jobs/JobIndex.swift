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
            case "approvalRequest", "waitingOnApproval", "waitingOnUserInput", "requestUserInput": return .waiting
            case "reasoning": return .thinking
            case "review", "reviewInProgress": return .reviewing
            default: return .running
            }
        default: return .unknown
        }
    }
}

enum DarlingJobSource: String, Sendable, CaseIterable {
    case codex, antigravity
    var displayName: String { self == .codex ? "Codex" : "Antigravity" }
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
    var source: DarlingJobSource = .codex
    var observedTime = false
    /// Distinct asynchronous question cards. Work can continue while these are open.
    var pendingQuestions: Int = 0

    var elapsedHint: String {
        observedTime ? "未确认本轮开始时间，从桌宠发现运行时开始计时。" : "本轮耗时"
    }
    func elapsedLabel(now: Date) -> String? {
        elapsed(now: now).map { observedTime ? "≈" + $0 : $0 }
    }

    var openTitle: String { source == .codex ? "返回 Codex 会话" : "打开 Antigravity" }
    var link: URL? {
        if source == .antigravity { return AntigravityApp.link }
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
        let components = [label(hidden: hidden), projectName(hidden: hidden), source == .codex ? "打开 Codex 会话" : openTitle]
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
final class DarlingIndexDB {
    let db: OpaquePointer

    init(_ file: URL, checkpointOnly: Bool = false) throws {
        guard FileManager.default.fileExists(atPath: file.path) else { throw DarlingJobIndexError.absent }
        var handle: OpaquePointer?
        var flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_PRIVATECACHE | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_NOFOLLOW
        guard let parent = realpath(file.deletingLastPathComponent().path, nil) else { throw DarlingJobIndexError.unavailable }
        defer { free(parent) }
        var path = String(cString: parent) + "/" + file.lastPathComponent
        if checkpointOnly {
            path = URL(fileURLWithPath: path).absoluteString + "?mode=ro&immutable=1"
            flags |= SQLITE_OPEN_URI
        }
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
    private let questions = CodexQuestionMarkers()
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
    static func clean(_ raw: String?, threadID: String) -> String? {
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

    static func project(_ row: [String:String], id: String) -> String {
        if let name = Self.clean(row["project"], threadID: id) { return name }
        guard let path = row["folder"], path.hasPrefix("/"),
              path != FileManager.default.homeDirectoryForCurrentUser.path else { return "未分组" }
        // Retain only the last component. A home directory may reveal a login name.
        let parts = path.split(separator: "/")
        guard let leaf = parts.last, leaf != ".", leaf != "..",
              !(parts.first == "Users" && parts.count <= 2),
              let name = Self.clean(String(leaf), threadID: id) else { return "未分组" }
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
            result[entry.id] = Self.clean(entry.thread_name, threadID: entry.id)
            if result.count == ids.count { break }
        }
        return result
    }

    // Some long conversations keep the original UI id but index later turns under
    // a second UUID. Only accept the exact two-id filename, never a free-form
    // suffix or the id of another (even archived or child) conversation.
    private func historyAliases(_ threads: [[String:String]], in state: DarlingIndexDB) throws -> [String:String] {
        var aliases = [String:String]()
        for row in threads {
            guard let id = row["id"], UUID(uuidString: id) != nil,
                  let path = row["rollout_path"] else { continue }
            let suffix = String(path.suffix(108))
            guard suffix.hasPrefix("/rollout-") || suffix.hasPrefix("rollout-"),
                  suffix.hasSuffix(".jsonl") else { continue }
            let file = suffix.hasPrefix("/") ? String(suffix.dropFirst()) : suffix
            guard file.utf8.count == 107, file.range(of: #"^rollout-[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}-[0-9]{2}-[0-9]{2}-"#, options: .regularExpression) != nil else { continue }
            let key = file.dropFirst(28).dropLast(6)
            guard key.hasPrefix(id + "_") else { continue }
            let alias = String(key.suffix(36))
            guard UUID(uuidString: alias) != nil, alias.lowercased() != id.lowercased() else { continue }
            aliases[id] = alias
        }
        guard !aliases.isEmpty else { return [:] }
        let keys = aliases.values.map { $0.lowercased() }
        let values = keys.map { _ in "?" }.joined(separator: ",")
        let occupied = try state.read("SELECT lower(id) AS id FROM threads WHERE lower(id) IN (\(values))", bindings: keys)
        let reserved = Set(occupied.compactMap { $0["id"] })
        let counts = Dictionary(grouping: keys, by: { $0 })
        return aliases.filter { !reserved.contains($0.value.lowercased()) && counts[$0.value.lowercased()]?.count == 1 }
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
        let path = columns.contains("rollout_path") ? "CASE WHEN length(t.rollout_path)<=4096 THEN t.rollout_path END" : "NULL"
        let threads = try state.read("""
            SELECT t.id, t.updated_at, \(hasProjects ? "substr(p.name,1,120)" : "NULL") AS project,
                   \(name) AS conversation, \(folder) AS folder, \(path) AS rollout_path
              FROM threads t \(hasProjects ? "LEFT JOIN projects p ON t.project_id = p.id" : "")
              WHERE t.archived=0 \(attached ? "AND t.attached_thread_parent_id IS NULL" : "")
              \(noChildren ? "AND NOT EXISTS (SELECT 1 FROM thread_spawn_edges e WHERE e.child_thread_id=t.id)" : "")
              ORDER BY t.updated_at DESC, t.id LIMIT 80
            """).filter { $0["id"].map(DarlingJob.validID) == true }
        var activePaths = Set<String>()
        defer { questions.prune(keeping: activePaths) }
        guard !threads.isEmpty else { return [] }
        let names = ["started_at","completed_at","duration_ms"].filter(turns.contains)
        let extras = names.map { ", t." + $0 }.joined()
        let ids = threads.compactMap { $0["id"] }
        var conversations = [String:String]()
        for thread in threads {
            guard let id = thread["id"] else { continue }
            conversations[id] = Self.clean(thread["conversation"], threadID: id)
        }
        let missing = Set(ids).subtracting(conversations.keys)
        conversations.merge(indexedNames(for: missing)) { current, _ in current }
        let aliases = try historyAliases(threads, in: state)
        let historyIDs = ids + aliases.values
        let values = historyIDs.map { _ in "(?)" }.joined(separator: ",")
        let latest = try hist.read("""
            WITH ids(id) AS (VALUES \(values))
            SELECT t.thread_id, t.turn_id, t.status \(extras)
              FROM ids JOIN thread_turns t ON t.thread_id=ids.id
             AND t.rollout_ordinal=(
                SELECT MAX(a.rollout_ordinal) FROM thread_turns a WHERE a.thread_id=ids.id
             )
            """, bindings: historyIDs)
        let byID = Dictionary(latest.compactMap { row in row["thread_id"].map { ($0, row) } },
                              uniquingKeysWith: { first, _ in first })
        let hasItems = try hist.fields("thread_items").isSuperset(of:
            ["thread_id","turn_id","item_type","rollout_ordinal","created_at_ms","completed_at_ms"])
        return try threads.compactMap { row in
            guard let id = row["id"] else { return nil }
            // Ordinals belong to individual histories and reset upon rotation.
            // Compare actual turn starts, keeping the original identity for the UI.
            var turn = byID[id] ?? [:]
            if let alias = aliases[id], let newer = byID[alias],
               turn.isEmpty || (time(newer["started_at"]) ?? .distantPast) > (time(turn["started_at"]) ?? .distantPast) {
                turn = newer
            }
            let turnID = turn["turn_id"] ?? ""
            let start = time(turn["started_at"])
            let end = time(turn["completed_at"])
            var pending: String?
            var last = end ?? start ?? time(row["updated_at"]) ?? .distantPast
            if hasItems, ["inProgress","in_progress","waitingOnApproval","waitingOnUserInput"].contains(turn["status"] ?? "") {
                let item = try hist.read("""
                    SELECT item_type,created_at_ms,completed_at_ms FROM thread_items
                     WHERE thread_id=? AND turn_id=? ORDER BY rollout_ordinal DESC LIMIT 1
                    """, bindings: [turn["thread_id"] ?? id,turnID]).first
                if item?["completed_at_ms"] == nil { pending = item?["item_type"] }
                if let when = time(item?["completed_at_ms"] ?? item?["created_at_ms"]) { last = max(last, when) }
            }
            let status = DarlingJobStatus.read(turn["status"], pendingItem: pending, lastSeen: last, now: now)
            var open = 0
            if (status.active || status == .waiting), end == nil, !turnID.isEmpty,
               let path = row["rollout_path"] {
                activePaths.insert(path)
                open = questions.count(home: home, path: path, owner: id, alias: aliases[id], turn: turnID)
            }
            return DarlingJob(id: id, turn: turnID, project: Self.project(row, id: id), status: status,
                              updated: last, start: start, end: end,
                              duration: turn["duration_ms"].flatMap(Double.init).map { $0 / 1000 },
                              conversation: conversations[id], pendingQuestions: open)
        }
    }
}

/// SQLite records the active turn but omits Codex's non-blocking questions.
/// Keep only the request IDs and file cursor. No transcript decoder, argument
/// decoding, output inspection, reply text, history import or disk cache.
private final class CodexQuestionMarkers: @unchecked Sendable {
    private struct Cursor {
        var turn: String
        var info: stat
        var resume: off_t = 0
        var pending = Set<String>()
        var current = false
    }
    private let lock = NSLock()
    private var cursors = [String:Cursor]()
    private let limit: off_t = 8 * 1024 * 1024

    func prune(keeping paths: Set<String>) {
        lock.lock()
        defer { lock.unlock() }
        cursors = cursors.filter { paths.contains($0.key) }
    }

    // Open each component relative to the previous descriptor. A path from an
    // index cannot cross symlinks, traverse "..", or select another thread.
    private func session(_ home: URL, _ path: String, owner: String, alias: String?) -> Int32? {
        let prefix = home.appendingPathComponent("sessions").path + "/"
        guard path.hasPrefix(prefix), !path.contains("\0") else { return nil }
        let parts = path.dropFirst(prefix.count).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.prefix(3).allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let name = parts.last, name.hasPrefix("rollout-"),
              name.range(of: #"^rollout-[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}-[0-9]{2}-[0-9]{2}-"#,
                         options: .regularExpression) != nil,
              name.dropFirst(28) == owner + (alias.map { "_" + $0 } ?? "") + ".jsonl"
        else { return nil }
        let flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
        var fd = open(home.path, flags | O_DIRECTORY)
        guard fd >= 0 else { return nil }
        for directory in ["sessions"] + parts.dropLast().map(String.init) {
            let child = openat(fd, directory, flags | O_DIRECTORY)
            close(fd)
            guard child >= 0 else { return nil }
            fd = child
        }
        let file = openat(fd, String(name), flags)
        close(fd)
        return file >= 0 ? file : nil
    }

    func count(home: URL, path: String, owner: String, alias: String?, turn: String) -> Int {
        guard !Task.isCancelled, let fd = session(home, path, owner: owner, alias: alias) else { return 0 }
        defer { close(fd) }
        lock.lock()
        defer { lock.unlock() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_nlink == 1, info.st_size > 0 else { cursors[path] = nil; return 0 }
        var cursor = Cursor(turn: turn, info: info)
        if let previous = cursors[path], previous.turn == turn, previous.info.st_dev == info.st_dev,
           previous.info.st_ino == info.st_ino {
            let old = previous.info
            if old.st_size == info.st_size, old.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec,
               old.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec { return previous.pending.count }
            if info.st_size > old.st_size, info.st_size - previous.resume <= limit {
                cursor = previous
                cursor.info = info
            }
        }
        // Cold start, truncation or rotation: discard a cut first record. A
        // partial final record is re-read on append without caching its bytes.
        let start = max(cursor.resume, info.st_size - limit)
        var bytes = Data(count: Int(info.st_size - start))
        let n = bytes.withUnsafeMutableBytes { pread(fd, $0.baseAddress, $0.count, start) }
        guard n == bytes.count else { return 0 }
        var offset = 0
        while let newline = bytes.range(of: Self.newline, in: offset..<bytes.count)?.lowerBound {
            if Task.isCancelled { return 0 }
            if (offset > 0 || start == cursor.resume), newline - offset <= 128 * 1024 {
                Self.consume(bytes[offset..<newline], cursor: &cursor)
            }
            offset = newline + 1
        }
        cursor.resume = start + off_t(offset)
        cursors[path] = cursor
        return cursor.pending.count
    }

    private static let newline = Data([10])
    private static let event = Data(#""type":"event_msg","payload":{"type":""#.utf8)
    private static let response = Data(#""type":"response_item","payload":{"type":""#.utf8)
    private static let request = Data(#""name":"request_user_input_async""#.utf8)
    private static let reply = Data(#""role":"user","content":[{"type":"input_text","text":"<send_user_message_question_"#.utf8)
    private static let itemID = #"\"questionItemId\":\"[\\\"request_user_input_async\\\",\\\""#

    private static func token(_ bytes: Data, after marker: String) -> String? {
        guard let start = bytes.range(of: Data(marker.utf8))?.upperBound else { return nil }
        let value = bytes[start...].prefix(129).prefix {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 45
        }
        guard (1...128).contains(value.count) else { return nil }
        return String(decoding: value, as: UTF8.self)
    }

    private static func consume(_ line: Data, cursor: inout Cursor) {
        // Require an outer event, never an embedded copy in a compacted history.
        let header = line.prefix(180)
        guard let position = header.range(of: Data(#""type":""#.utf8))?.lowerBound else { return }
        let outer = header[position...]
        if outer.starts(with: event) {
            let record = line[(position + event.count)...]
            if record.starts(with: #"task_started""#.utf8) {
                cursor.current = token(record.prefix(1024), after: #""turn_id":""#) == cursor.turn
                cursor.pending.removeAll()
            } else if record.starts(with: #"task_complete""#.utf8) || record.starts(with: #"turn_aborted""#.utf8) {
                cursor.current = false
                cursor.pending.removeAll()
            }
            return
        }
        guard outer.starts(with: response) else { return }
        let record = line[(position + response.count)...]
        if record.starts(with: #"function_call""#.utf8), record.range(of: request) != nil,
           (token(record, after: #""turn_id":""#).map { $0 == cursor.turn } ?? cursor.current),
           let id = token(record, after: #""call_id":""#), id.hasPrefix("call_"), id.count > 5 {
            switch token(record, after: #""status":""#) {
            case "failed", "aborted", "cancelled", "canceled": cursor.pending.remove(id)
            default: if cursor.pending.count < 64 { cursor.pending.insert(id) }
            }
        } else if !cursor.pending.isEmpty, record.starts(with: #"message""#.utf8),
                  let tag = record.prefix(320).range(of: reply)?.upperBound {
            let marker = record[tag...].prefix(320)
            guard ["reply>", "dismiss>", "dismissed>", "cancel>", "cancelled>"].contains(where: { marker.starts(with: $0.utf8) }),
                  let id = token(marker, after: itemID) else { return }
            cursor.pending.remove(id)
        }
        // A function_call_output is the immediate receipt, not a user reply.
    }
}
