import Foundation
import Darwin

/// Local desktop summary only. No service discovery, transcripts, previews, tokens or RPC.
struct AntigravityJobIndex: Sendable {
    let home: URL
    static var local: Self {
        Self(home: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity"))
    }

    enum Failure: LocalizedError {
        case absent, incompatible, unavailable
        var errorDescription: String? {
            switch self {
            case .absent: return "未找到 Antigravity 会话索引，请先在本机运行一次对话。"
            case .incompatible: return "暂不支持当前 Antigravity 索引格式。"
            case .unavailable: return "暂时无法读取 Antigravity 索引，将自动重试。"
            }
        }
    }

    // When the last writer exits, Antigravity removes its WAL and shared memory
    // files. macOS SQLite may then reject normal read-only access. Only read a
    // checkpoint without locking if there are no sidecars on either side of the
    // read and the file has not changed. Never ignore a live WAL.
    private struct Stamp: Equatable {
        let inode: ino_t
        let size: off_t
        let seconds: Int
        let nanos: Int
    }
    private func checkpoint(_ file: URL) throws -> Stamp? {
        var info = stat()
        guard lstat(file.path, &info) == 0 else { throw errno == ENOENT ? Failure.absent : Failure.unavailable }
        guard (info.st_mode & S_IFMT) == S_IFREG else { throw Failure.unavailable }
        let stamp = Stamp(inode: info.st_ino, size: info.st_size, seconds: info.st_mtimespec.tv_sec, nanos: info.st_mtimespec.tv_nsec)
        var sidecars = Set<String>()
        for suffix in ["-wal", "-shm", "-journal"] {
            if lstat(file.path + suffix, &info) == 0 {
                guard (info.st_mode & S_IFMT) == S_IFREG else { throw Failure.unavailable }
                sidecars.insert(suffix)
            } else if errno != ENOENT { throw Failure.unavailable }
        }
        if sidecars.isEmpty { return stamp }
        guard sidecars == ["-wal", "-shm"] else { throw Failure.unavailable }
        return nil
    }

    func snapshot(now: Date = Date()) throws -> [DarlingJob] {
        try Task.checkCancellation()
        let file = home.appendingPathComponent("conversation_summaries.db")
        do {
            let before = try checkpoint(file)
            let db = try DarlingIndexDB(file, checkpointOnly: before != nil)
            guard try db.read("SELECT 1 FROM sqlite_master WHERE type='table' AND name='conversation_summaries'").count == 1 else {
                throw Failure.incompatible
            }
            let rows = try db.read("""
                SELECT conversation_id, substr(title,1,512) AS title,
                       substr(workspace_uris,1,16384) AS folders, status, not_fully_idle, killed,
                       (julianday(last_modified_time)-2440587.5)*86400 AS modified,
                       (julianday(last_user_input_time)-2440587.5)*86400 AS started,
                       last_user_input_time AS turn
                  FROM conversation_summaries
                 WHERE coalesce(parent_conversation_id,'')='' AND coalesce(nesting_depth,0)=0
                   AND (step_count>0 OR (status='CASCADE_RUN_STATUS_RUNNING' AND not_fully_idle=1))
                 ORDER BY last_modified_time DESC, conversation_id LIMIT 80
                """)
            if let before, try checkpoint(file) != before { throw Failure.unavailable }
            var seen = Set<String>()
            return rows.compactMap { row in
                guard let raw = row["conversation_id"], let id = UUID(uuidString: raw)?.uuidString.lowercased(),
                      seen.insert(id).inserted else { return nil }
                let modified = date(row["modified"])
                let start = date(row["started"])
                let updated = modified ?? start ?? .distantPast
                let status = state(row, updated: updated, now: now)
                let end = status.terminal && start.map({ $0 <= updated }) == true ? modified : nil
                return DarlingJob(id: "antigravity:" + id, turn: row["turn"] ?? "",
                                  project: project(row["folders"], id: id), status: status,
                                  updated: updated, start: start, end: end, duration: nil,
                                  conversation: DarlingJobIndex.clean(row["title"], threadID: id), source: .antigravity)
            }
        } catch DarlingJobIndexError.incompatible { throw Failure.incompatible }
        catch let error as Failure { throw error }
        catch is CancellationError { throw CancellationError() }
        catch { throw Failure.unavailable }
    }

    private func date(_ value: String?) -> Date? {
        guard let t = value.flatMap(Double.init), t > 0, t < 253402300800 else { return nil }
        // julianday is accurate to milliseconds but converts through a Double.
        // Round away conversion noise so a ten-second run is not shown as 00:09.
        return Date(timeIntervalSince1970: (t * 1000).rounded() / 1000)
    }

    private func project(_ text: String?, id: String) -> String {
        guard let text, let paths = try? JSONDecoder().decode([String].self, from: Data(text.utf8)) else { return "未分组" }
        for path in paths {
            guard let url = URL(string: path), url.isFileURL, (url.host ?? "").isEmpty || url.host == "localhost" else { continue }
            guard url.path.hasPrefix("/") else { continue }
            let folder = url.standardizedFileURL.path
            let label = DarlingJobIndex.project(["folder": folder], id: id)
            if label != "未分组" { return label }
        }
        return "未分组"
    }

    private func state(_ row: [String:String], updated: Date, now: Date) -> DarlingJobStatus {
        if row["killed"] == "1" { return .interrupted }
        let raw = row["status"]
        if raw == "CASCADE_RUN_STATUS_IDLE" {
            return row["not_fully_idle"] == "0" ? .ended : .unknown
        }
        // A newly launched desktop task reports RUNNING before either date
        // exists. The store bounds this provisional state by observation time.
        if updated == .distantPast, raw == "CASCADE_RUN_STATUS_RUNNING", row["not_fully_idle"] == "1" {
            return .running
        }
        guard (-60...1800).contains(now.timeIntervalSince(updated)) else { return .unknown }
        switch raw {
        case "CASCADE_RUN_STATUS_RUNNING": return .running
        case "CASCADE_RUN_STATUS_WAITING_FOR_USER", "CASCADE_RUN_STATUS_WAITING_FOR_APPROVAL": return .waiting
        default: return .unknown
        }
    }
}
