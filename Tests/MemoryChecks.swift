import Foundation

@MainActor func checkCompanionMemory() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("Darling-Memory-" + UUID().uuidString)
    let file = root.appendingPathComponent("companion-memory-v1.json")
    defer { try? fm.removeItem(at: root) }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let first = calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 10))!
    func at(_ day: Int, _ seconds: Double = 0) -> Date {
        calendar.date(byAdding: .day, value: day, to: first)!.addingTimeInterval(seconds)
    }
    let name = "private-project-样本"
    let id = "thread-Private-AAAA"
    let turn = "turn-Private-123"
    let title = "private-conversation-测试"
    func work(_ date: Date, project: String = name, thread: String = id,
              source: DarlingJobSource = .codex, status: DarlingJobStatus = .running,
              estimated: Bool = false, updated: Date? = nil) -> DarlingJob {
        DarlingJob(id: thread, turn: turn, project: project, status: status, updated: updated ?? date,
                   start: date, end: status.terminal ? date : nil, duration: nil, conversation: title,
                   source: source, observedTime: estimated)
    }
    var memory = CompanionMemory(directory: root)
    let both: Set<DarlingJobSource> = [.codex, .antigravity]
    func setup(_ date: Date, days: Int = 7, sources: Set<DarlingJobSource> = [.codex, .antigravity],
               schedule: Bool = true) {
        memory.configure(days: days, sources: sources, calendarEnabled: schedule, now: date, calendar: calendar)
    }
    func add(_ job: DarlingJob, _ date: Date) {
        memory.observe([job], now: date, calendar: calendar)
    }
    func relation(_ job: DarlingJob, _ date: Date) -> CompanionMemory.Relation? {
        memory.relation(to: job, now: date, calendar: calendar)
    }
    func prior(_ date: Date) -> Bool { memory.completedYesterday(now: date, calendar: calendar) }
    func exists() -> Bool { fm.fileExists(atPath: file.path) }

    add(work(at(0)), at(0))
    setup(at(0))
    let old = work(at(0, -60), status: .ended, updated: at(0, 5))
    memory.observe([old, work(at(-1), updated: at(0)), work(at(0, 2), status: .unknown),
                    work(at(0, 3), source: .antigravity, estimated: true), work(at(0, 30))],
                   now: at(0, 8), calendar: calendar)
    precondition(!memory.hasRecords && !exists() && memory.issue == nil)
    let live = work(at(0, 10))
    add(live, at(0, 15))
    precondition(memory.hasRecords && exists())
    let original = try Data(contentsOf: file)
    for i in 16...100 { add(live, at(0, Double(i))) }
    precondition((try? Data(contentsOf: file)) == original)
    // Next launch, same old snapshot. A new conversation in the same project
    // should match exactly one earlier day, not the previous 85 polls.
    memory = CompanionMemory(directory: root)
    setup(at(1))
    add(live, at(1))
    let second = work(at(1, 10), thread: "other-thread")
    precondition(relation(second, at(1, 10)) == .yesterday)
    precondition(relation(work(at(1), project: "other-project"), at(1)) == .changed)
    precondition(relation(work(at(1), source: .antigravity), at(1)) == nil)
    precondition(relation(work(at(1), status: .ended), at(1)) == nil)
    precondition(relation(live, at(1)) == nil)
    add(second, at(1, 20))
    precondition(relation(work(at(2)), at(2)) == .familiar)
    let other = work(at(2), project: "other-project")
    add(other, at(2))
    precondition(relation(work(at(3), project: "other-project"), at(3)) == .yesterday)
    precondition(relation(work(at(4), project: "other-project"), at(4)) == .revisit)
    let loose = work(at(4), project: "未分组", source: .antigravity)
    add(loose, at(4))
    precondition(relation(work(at(5), project: "未分组", source: .antigravity), at(5)) == .yesterday)
    precondition(relation(work(at(5), project: "未分组", thread: "unrelated", source: .antigravity), at(5)) != .yesterday)
    setup(at(5), sources: [.codex])
    precondition(relation(work(at(5), project: "未分组", source: .antigravity), at(5)) == nil)
    setup(at(5), sources: both)
    add(loose, at(5))
    precondition(relation(work(at(5), project: "未分组", source: .antigravity), at(5)) == nil)
    precondition(relation(work(at(6)), at(6)) == .familiar)
    precondition(relation(work(at(7)), at(7)) == .revisit)
    precondition(relation(work(at(8)), at(8)) == nil)
    setup(at(8), days: 3)
    precondition(!memory.hasRecords && !exists())
    setup(at(8), days: 7)
    precondition(!memory.hasRecords)
    print("PASS seven local days across year boundary, restart, repeated polls, estimate/unknown exclusion, source isolation and re-enable")

    // Observed clicks are counted on the day they happen. Distinguish recurring
    // occurrences, undo, repeated delivery, and clearing only one category.
    var event = PlannerEntry(title: "Secret calendar title", date: at(7), task: true, cycle: .day)
    let occurrence = event.occurrence(on: at(7), calendar: calendar)!
    let next = event.occurrence(on: at(8), calendar: calendar)!
    var muted = event
    muted.offsets.removeAll()
    muted.finished.insert(muted.key(occurrence))
    memory.recordCompletion(muted, occurrence: occurrence, now: at(8), calendar: calendar)
    precondition(!memory.hasRecords)
    func toggle(_ date: Date, _ instant: Date) {
        let token = event.key(date)
        if !event.finished.insert(token).inserted { event.finished.remove(token) }
        memory.recordCompletion(event, occurrence: date, now: instant, calendar: calendar)
    }
    toggle(occurrence, at(8))
    precondition(!prior(at(8)))
    toggle(next, at(8, 10))
    toggle(occurrence, at(8, 11))
    add(work(at(8, 15)), at(8, 20))
    add(work(at(8, 16), project: "未分组", source: .antigravity), at(8, 20))
    let saved = try String(contentsOf: file, encoding: .utf8)
    for value in [name, title, turn, id, event.title, event.id.uuidString] {
        precondition(!saved.contains(value))
    }
    let attrs = try fm.attributesOfItem(atPath: file.path)
    precondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    memory = CompanionMemory(directory: root)
    setup(at(9))
    precondition(prior(at(9)))
    memory.recordCompletion(event, occurrence: next, now: at(9), calendar: calendar)
    precondition(prior(at(9)))
    toggle(next, at(9))
    precondition(!prior(at(9)))
    toggle(next, at(9, 3))
    precondition(prior(at(10)))
    setup(at(10), schedule: false)
    precondition(!prior(at(10)) && memory.hasRecords)
    setup(at(10), days: 1)
    precondition(!memory.hasRecords && !exists())
    let running = work(at(10, 10))
    add(running, at(10, 11))
    memory.clear(now: at(10, 10))
    add(running, at(10, 13))
    precondition(!memory.hasRecords && !exists())
    add(work(at(10, 15)), at(10, 16))
    precondition(memory.hasRecords)
    setup(at(10, 20), days: 0)
    add(work(at(10, 22)), at(10, 25))
    precondition(!memory.hasRecords && !exists())
    print("PASS private local tokens and file mode, per-occurrence undo, calendar opt-out, 7/3/1/off, explicit clear without reimport")

    for (month, day) in [(3, 7), (10, 31)] {
        let begin = calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 23, minute: 45))!
        let end = calendar.date(byAdding: .day, value: 1, to: begin)!
        precondition(abs(end.timeIntervalSince(begin) - 86_400) == 3600)
        setup(begin)
        add(work(begin), begin)
        precondition(relation(work(end), end) == .yesterday)
        memory.clear(now: end)
    }
    try Data("invalid diary".utf8).write(to: file)
    memory = CompanionMemory(directory: root)
    setup(first)
    precondition(memory.issue != nil)
    add(work(first), first)
    precondition(relation(work(at(1)), at(1)) == nil)
    memory.clear(now: at(1))
    precondition(!exists() && memory.issue == nil)
    try fm.createDirectory(at: file, withIntermediateDirectories: false)
    let unrelated = file.appendingPathComponent("unrelated")
    try Data().write(to: unrelated)
    memory.clear(now: at(2))
    precondition(fm.fileExists(atPath: unrelated.path) && memory.issue != nil)
    print("PASS 23/25-hour local days, unreadable diary recovery and preserving unrelated files")
}
