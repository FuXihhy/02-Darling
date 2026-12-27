import Combine
import CryptoKit
import Foundation

/// A local diary of *days*, not chat or calendar snapshots. Matching is possible
/// only against a job that is already available to the desktop companion.
@MainActor final class CompanionMemory: ObservableObject {
    enum Relation: Equatable { case yesterday, familiar, revisit, changed }

    private struct Day: Codable, Equatable {
        var projects: [String: Set<Data>] = [:]
        var completions: Set<Data> = []
        var empty: Bool { projects.isEmpty && completions.isEmpty }
    }

    private struct Archive: Codable {
        // Salt is local to this diary, rotated on clear. This is pseudonymisation,
        // not encryption. Neither names nor identifiers are written as strings.
        var salt = Data(UUID().uuidString.utf8)
        var days: [Int: Day] = [:]

        func token(_ value: String) -> Data {
            Data(SHA256.hash(data: salt + Data(value.utf8)))
        }
        func project(_ job: DarlingJob) -> Data? {
            let name = job.project.trimmingCharacters(in: .whitespacesAndNewlines)
            let prefix = job.source.rawValue
            if name.isEmpty || name == "未分组" {
                guard !job.id.isEmpty else { return nil }
                return token(prefix + ":thread:" + job.id)
            }
            return token(prefix + ":project:" + name.precomposedStringWithCanonicalMapping)
        }
    }

    @Published private(set) var hasRecords = false
    @Published private(set) var issue: String?
    private let file: URL
    private var archive = Archive()
    private var loaded = false
    private var unreadable = false
    private var retention = 0
    private var calendarEnabled = false
    private var enabledSince: [DarlingJobSource: Date] = [:]
    private var lastSweep: Int?

    init(directory: URL) {
        file = directory.appendingPathComponent("companion-memory-v1.json")
    }

    /// Local civil day number. Applying the offset at the event itself handles
    /// both 23 h and 25 h days and stores no time of day or time zone.
    private func day(_ instant: Date, _ calendar: Calendar) -> Int {
        let offset = calendar.timeZone.secondsFromGMT(for: instant)
        return Int(floor((instant.timeIntervalSince1970 + Double(offset)) / 86_400))
    }

    func configure(days: Int, sources: Set<DarlingJobSource>, calendarEnabled: Bool,
                   now: Date, calendar: Calendar) {
        let limit = [1, 3, 7].contains(days) ? days : 0
        let allowed: Set<DarlingJobSource> = limit == 0 ? [] : sources
        let schedule = limit > 0 && calendarEnabled
        let changed = limit != retention || Set(enabledSince.keys) != allowed || self.calendarEnabled != schedule
        retention = limit
        self.calendarEnabled = schedule
        enabledSince = enabledSince.filter { allowed.contains($0.key) }
        for source in allowed where enabledSince[source] == nil { enabledSince[source] = now }
        if allowed.isEmpty && !schedule {
            if !loaded || changed || hasRecords { clear(now: now) }
            return
        }
        if !loaded { read() }
        if changed { lastSweep = nil }
        _ = sweep(now, calendar)
    }

    /// Clear does not change the user's preferences. The first snapshot after
    /// clearing, a restart or enabling a source is not a history import.
    func clear(now: Date) {
        // Start strictly after the clear, including on coarse provider clocks.
        let next = Date(timeIntervalSinceReferenceDate: now.timeIntervalSinceReferenceDate.nextUp)
        enabledSince = enabledSince.mapValues { _ in next }
        archive = Archive()
        loaded = true
        unreadable = false
        lastSweep = nil
        save()
    }

    @discardableResult private func sweep(_ now: Date, _ calendar: Calendar) -> Int {
        let today = day(now, calendar)
        guard retention > 0, !unreadable, lastSweep != today else { return today }
        lastSweep = today
        let old = archive.days
        let sources = Set(enabledSince.keys.map(\.rawValue))
        for (date, var bucket) in old {
            guard date > today - retention, date <= today else {
                archive.days[date] = nil
                continue
            }
            bucket.projects = bucket.projects.filter { sources.contains($0.key) && !$0.value.isEmpty }
            if !calendarEnabled { bucket.completions.removeAll() }
            archive.days[date] = bucket.empty ? nil : bucket
        }
        if archive.days != old { save() }
        return today
    }

    func observe(_ jobs: [DarlingJob], now: Date, calendar: Calendar) {
        let today = sweep(now, calendar)
        guard !unreadable, !enabledSince.isEmpty else { return }
        var bucket = archive.days[today] ?? Day()
        var changed = false
        for job in jobs {
            // A poll timestamp, a title edit and an estimated Antigravity start
            // do not establish that somebody began a new turn on this day.
            guard let since = enabledSince[job.source], job.status != .unknown,
                  !job.observedTime, let start = job.start,
                  start >= since, start <= now, day(start, calendar) == today,
                  let project = archive.project(job) else { continue }
            let source = job.source.rawValue
            if bucket.projects[source, default: []].insert(project).inserted { changed = true }
        }
        if changed {
            archive.days[today] = bucket
            save()
        }
    }

    /// Called with the post-toggle entry. The time of the click, rather than the
    /// planned start, is evidence of a completion. Undo applies to one occurrence.
    func recordCompletion(_ entry: PlannerEntry, occurrence: Date, now: Date, calendar: Calendar) {
        let today = sweep(now, calendar)
        guard calendarEnabled, !unreadable else { return }
        let key = entry.cycle == .once ? "once" : String(day(occurrence, calendar))
        let token = archive.token("event:" + entry.id.uuidString + ":" + key)
        let previous = archive.days.first { $0.value.completions.contains(token) }?.key
        if !entry.offsets.isEmpty && entry.isDone(occurrence) {
            guard previous == nil else { return }
            archive.days[today, default: Day()].completions.insert(token)
        } else if let previous {
            archive.days[previous]?.completions.remove(token)
            if archive.days[previous]?.empty == true { archive.days[previous] = nil }
        } else { return }
        save()
    }

    func relation(to job: DarlingJob, now: Date, calendar: Calendar) -> Relation? {
        let today = sweep(now, calendar)
        guard !unreadable, retention > 1, enabledSince[job.source] != nil,
              job.status.active, !job.observedTime, let start = job.start,
              start <= now, day(start, calendar) == today,
              let key = archive.project(job) else { return nil }
        let source = job.source.rawValue
        let matches = archive.days.filter { date, bucket in
            date < today && bucket.projects[source]?.contains(key) == true
        }
        if matches.count >= 2 { return .familiar }
        if matches[today - 1] != nil { return .yesterday }
        if !matches.isEmpty { return .revisit }
        if archive.days[today - 1]?.projects[source]?.isEmpty == false { return .changed }
        return nil
    }

    func completedYesterday(now: Date, calendar: Calendar) -> Bool {
        let today = sweep(now, calendar)
        return calendarEnabled && !unreadable && archive.days[today - 1]?.completions.isEmpty == false
    }

    /// Match a visible index row to an observed day before reminiscing.
    /// A title that only appears in imported history is never sufficient.
    func remembers(_ job:DarlingJob, now:Date, calendar:Calendar) -> Bool {
        let today = sweep(now,calendar)
        guard !unreadable, enabledSince[job.source] != nil, !job.observedTime,
              job.status == .ended, let start = job.start, start <= now,
              let project = archive.project(job) else {return false}
        let stamp = day(start,calendar)
        guard stamp <= today, stamp > today-retention else {return false}
        return archive.days[stamp]?.projects[job.source.rawValue]?.contains(project) == true
    }

    private func read() {
        loaded = true
        do {
            guard try hasFile() else { return }
            archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: file))
            hasRecords = !archive.days.isEmpty
        } catch {
            // Never try to infer history from a partial or incompatible archive.
            hasRecords = true
            unreadable = true
            issue = "近期记忆无法读取，已暂停记录。清除记忆后可重新开始。"
        }
    }

    /// A name collision with a directory or link must never cause a recursive
    /// delete during Clear or when switching back to the classic mode.
    private func hasFile() throws -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: file.path) else { return false }
        let attributes = try fm.attributesOfItem(atPath: file.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw CocoaError(.fileReadUnknown)
        }
        return true
    }

    private func save() {
        let fm = FileManager.default
        let empty = archive.days.isEmpty
        do {
            let existing = try hasFile()
            if empty {
                if existing { try fm.removeItem(at: file) }
            } else {
                try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(archive).write(to: file, options: .atomic)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            }
            if hasRecords == empty { hasRecords = !empty }
            if issue != nil { issue = nil }
        } catch {
            hasRecords = !empty || fm.fileExists(atPath: file.path)
            issue = empty ? "近期记忆未能从磁盘清除。请检查文件夹权限后重试。"
                          : "无法保存近期记忆的更改。请检查文件夹权限。"
        }
    }
}
