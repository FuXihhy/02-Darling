import AppKit

/// Simulate an unavailable app by reconstructing each store from an isolated
/// archive. Test dates are injected; no system clocks or power state change.
@MainActor
func checkReminderRecovery() throws {
    var pacific = Calendar(identifier: .gregorian)
    pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    for (month, day, hours) in [(3, 8, 23), (11, 1, 25)] {
        let date = pacific.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
        let previous = date.addingTimeInterval(-Double(hours * 3600))
        var entry = PlannerEntry(title: "前一天", date: date, offsets: [1440])
        precondition(!entry.collect(now: previous.addingTimeInterval(-1), calendar: pacific))
        precondition(entry.collect(now: previous, calendar: pacific))
        let card = entry.notices!.first!
        let timing = card.timing(at: previous, allDay: false, calendar: pacific)
        precondition(card.trigger == previous && timing.day == "明天" && timing.time == "12:00")
        let prior = pacific.date(byAdding: .day, value: -3, to: date)!
        var multiple = PlannerEntry(title: "提前三天", date: date, offsets: [37, 1440, 4320])
        precondition(multiple.trigger(for: date, offset: 4320, calendar: pacific) == prior)
        precondition(!multiple.collect(now: prior.addingTimeInterval(-1), calendar: pacific))
        precondition(multiple.collect(now: prior, calendar: pacific))
        precondition(multiple.notices?.first?.offset == 4320)
        precondition(!multiple.collect(now: prior, calendar: pacific))
        precondition(multiple.collect(now: previous, calendar: pacific))
        precondition(multiple.collect(now: date.addingTimeInterval(-37 * 60), calendar: pacific))
        precondition(multiple.notices?.count == 1 && multiple.notices?.first?.offset == 37)
        var recurring = PlannerEntry(title: "每周", date: date, cycle: .week, offsets: [0, 4320])
        let next = pacific.date(byAdding: .day, value: 7, to: date)!
        let nextTrigger = pacific.date(byAdding: .day, value: -3, to: next)!
        precondition(recurring.collect(now: nextTrigger, since: nextTrigger.addingTimeInterval(-1), calendar: pacific))
        precondition(recurring.notices?.count == 1 && recurring.notices?.first?.occurrence == next)
    }
    print("PASS custom offsets 37 minutes and 3 days, mixed previous-day alerts, repeated poll, DST and weekly occurrence")
    let newYear = pacific.date(from: DateComponents(year: 2027, month: 1, day: 1, minute: 5))!
    let eve = newYear.addingTimeInterval(-600)
    let timing = ReminderTiming(newYear, at: eve, allDay: false, calendar: pacific)
    precondition(timing.day == "明天" && timing.date == "2027年1月1日 周五" && timing.time == "00:05")
    precondition(ReminderTiming(newYear, at: newYear, allDay: true, calendar: pacific).time == "全天")
    precondition(ReminderTiming(eve, at: newYear, allDay: false, calendar: pacific).day == "昨天")
    print("PASS previous calendar day at both DST changes, midnight, year, weekday and all-day labels")

    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent("02-reminders-" + UUID().uuidString)
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    var stores = [PlannerStore]()
    defer {
        for store in stores {
            store.reminder?.orderOut(nil)
            store.reminder?.contentView = nil
            store.reminder?.close()
            store.flush()
        }
        try? files.removeItem(at: root)
    }
    func open(_ name: String) -> PlannerStore {
        let store = PlannerStore(directory: root.appendingPathComponent(name))
        precondition(!store.blocked)
        store.testingPanel = true
        stores.append(store)
        return store
    }
    let calendar = Calendar.current
    let base = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: newYear)!
    func day(_ n: Int, _ minutes: Int = 0) -> Date {
        calendar.date(byAdding: .day, value: n, to: base)!.addingTimeInterval(Double(minutes * 60))
    }

    // The last poll may be just before, exactly at, or after the deadline.
    for seconds in [-1, 0, 60] {
        let folder = "completed-\(seconds)"
        let store = open(folder)
        let item = PlannerEntry(title: "提前完成", date: base)
        store.save(item, now: day(0, -10))
        store.toggle(item.id, on: base, now: day(0, -5))
        let poll = base.addingTimeInterval(Double(seconds))
        store.checkReminders(now: poll)
        precondition(store.pending.isEmpty)
        if seconds >= 0 {
            let saved = open(folder).event(item.id)!
            precondition(saved.delivered == ["once/0"] && saved.reminderFrom == poll)
        }
        store.toggle(item.id, on: base, now: base.addingTimeInterval(61))
        store.flush()
        let restart = open(folder)
        store.checkReminders(now: day(0, 2))
        restart.checkReminders(now: day(0, 2), resuming: true)
        precondition(!restart.event(item.id)!.isDone(base))
        precondition(store.pending.isEmpty && restart.pending.isEmpty)
    }
    print("PASS completed deadlines stay silent on reopen and restart, including exact and between-poll deadlines")

    do {
        let store = open("partial-completion")
        let item = PlannerEntry(title: "每日练习", date: base, cycle: .day, offsets: [0, 37])
        store.save(item, now: day(0, -60))
        store.toggle(item.id, on: day(1), now: day(0, -40))
        // No polls until after tomorrow's advance reminder. Today's genuinely
        // missed alerts still need recovery, and tomorrow's on-time alert is live.
        store.toggle(item.id, on: day(1), now: day(1, -36))
        store.flush()
        let restart = open("partial-completion")
        restart.checkReminders(now: day(1, -35), resuming: true)
        precondition(restart.pending.map(\.occurrence) == [base] && restart.pending[0].missed)
        restart.respond(to: restart.pending, now: day(1, -34))
        restart.checkReminders(now: day(1))
        precondition(restart.pending.map(\.occurrence) == [day(1)] && restart.pending[0].offset == 0)
        restart.respond(to: restart.pending, now: day(1, 1))
        restart.checkReminders(now: day(2, -37))
        precondition(restart.pending.map(\.occurrence) == [day(2)] && restart.pending[0].offset == 37)
        print("PASS reopening one recurrence preserves other missed, remaining and future advance reminders")
    }

    do {
        let setup = open("shutdown")
        let series = PlannerEntry(title: "阅读", date: base, cycle: .day, offsets: [0, 15, 1440])
        setup.save(series, now: day(-1, -60))
        setup.flush()
        let wake = day(2, 90)
        let recovered = open("shutdown")
        recovered.checkReminders(now: wake, resuming: true)
        let batch = recovered.pending
        precondition(batch.count == 4 && Set(batch.map(\.occurrence)) == Set([base, day(1), day(2), day(3)]))
        precondition(batch.allSatisfy { $0.missed && $0.trigger <= wake })
        precondition(recovered.event(series.id)?.delivered.count == 10)
        let tomorrow = batch.first { $0.occurrence == day(3) }!
        precondition(tomorrow.offset == 1440 && tomorrow.timing(at: wake, allDay: false).day == "明天")
        recovered.checkReminders(now: wake)
        precondition(recovered.pending == batch)
        // Simulate another shutdown immediately after display, without calling flush.
        let restart = open("shutdown")
        restart.checkReminders(now: wake, resuming: true)
        precondition(restart.pending == batch && batch.allSatisfy { restart.isRestored($0) })
        var opened: Date?
        restart.onShowCalendar = { [weak restart] in opened = restart?.selectedDay }
        restart.openCalendar(tomorrow)
        precondition(opened == day(3) && restart.pending.count == 3 && !restart.pending.contains(tomorrow))
        restart.toggle(series.id, on: day(1))
        precondition(Set(restart.pending.map(\.occurrence)) == Set([base, day(2)]))
        restart.respond(to: restart.pending, now: wake)
        let read = open("shutdown")
        read.checkReminders(now: day(3, -16), resuming: true)
        precondition(read.pending.isEmpty)
        read.checkReminders(now: day(3, -15))
        precondition(read.pending.count == 1 && read.pending[0].offset == 15 && !read.pending[0].missed)
        // A click on the older version of this occurrence cannot acknowledge the new alert.
        read.respond(to: [tomorrow], now: day(3, -15))
        precondition(read.pending.count == 1)
        print("PASS multi-day recovery, offset coalescing, unread restart, per-day jump, completion and stale actions")
    }

    do {
        let setup = open("snooze")
        let item = PlannerEntry(title: "出发", date: base)
        setup.save(item, now: day(0, -5))
        setup.checkReminders(now: base)
        precondition(setup.pending.count == 1)
        setup.respond(to: setup.pending, minutes: 10, now: base)
        let next = open("snooze")
        next.checkReminders(now: day(0, 10).addingTimeInterval(-1), resuming: true)
        precondition(next.pending.isEmpty)
        next.checkReminders(now: day(1), resuming: true)
        precondition(next.pending.count == 1 && next.pending[0].trigger == day(0, 10))
        precondition(next.pending[0].missed && next.pending[0].occurrence == base)
        next.respond(to: next.pending, now: day(1))
        next.save(item, now: day(1)) // stale editor copy
        next.flush()
        let final = open("snooze")
        final.checkReminders(now: day(2), resuming: true)
        precondition(final.pending.isEmpty)
        print("PASS snooze survives restart, never early, recovered after a day and acknowledged once")
    }

    do {
        // Creating a reminder at :37 for :00 in the current minute must have
        // the same result with and without a recent poll, including relaunch.
        for polled in [false, true] {
            let folder = polled ? "polled" : "first-poll"
            let s = open(folder)
            if polled { s.checkReminders(now: base.addingTimeInterval(29)) }
            let created = base.addingTimeInterval(37)
            s.save(PlannerEntry(title: "刚刚已过", date: base), now: created)
            s.checkReminders(now: created)
            precondition(s.pending.isEmpty)
            s.flush()
            let relaunched = open(folder)
            relaunched.checkReminders(now: day(0, 2), resuming: true)
            precondition(relaunched.pending.isEmpty)
        }
        let item = PlannerEntry(title: "提前和准时", date: base, offsets: [0, 5])
        let setup = open("next-offset")
        setup.save(item, now: day(0, -10))
        setup.checkReminders(now: day(0, -5))
        let restored = open("next-offset")
        restored.checkReminders(now: day(0, -4), resuming: true)
        precondition(restored.pending.count == 1 && restored.isRestored(restored.pending[0]))
        restored.checkReminders(now: base)
        precondition(restored.pending.count == 1 && restored.pending[0].offset == 0)
        precondition(!restored.isRestored(restored.pending[0]) && !restored.pending[0].missed)

        // 11:55 postponed by ten minutes subsumes the 12:00 alert. This
        // must survive a quit both before and after the intervening trigger.
        let delayed = open("overlap")
        delayed.save(item, now: day(0, -10))
        delayed.checkReminders(now: day(0, -5))
        delayed.respond(to: delayed.pending, minutes: 10, now: day(0, -5))
        let during = open("overlap")
        during.checkReminders(now: base, resuming: true)
        precondition(during.pending.isEmpty)
        let after = open("overlap")
        after.checkReminders(now: day(0, 5).addingTimeInterval(-1), resuming: true)
        precondition(after.pending.isEmpty)
        after.checkReminders(now: day(0, 5))
        precondition(after.pending.count == 1 && after.pending[0].trigger == day(0, 5))
        precondition(after.pending[0].occurrence == base && !after.pending[0].missed)
        after.respond(to: after.pending, now: day(0, 5))
        after.checkReminders(now: day(0, 6))
        precondition(after.pending.isEmpty)
        print("PASS current-minute creation, fresh offset after restored card, snooze across a second offset")
    }

    do {
        let s = open("changes")
        let archived = PlannerEntry(title: "补记", date: day(-1), offsets: [0, 1440])
        s.save(archived, now: day(0, -1))
        var item = PlannerEntry(title: "改期", date: base, offsets: [1440, 0])
        s.save(item, now: day(0, -1))
        s.checkReminders(now: day(0, -1))
        precondition(s.pending.isEmpty)
        s.checkReminders(now: base)
        precondition(s.pending.count == 1 && s.pending[0].event == item.id)
        item.date = day(3)
        s.save(item, now: day(0, 1))
        precondition(s.pending.isEmpty)
        s.checkReminders(now: day(2))
        precondition(s.pending.count == 1 && s.pending[0].occurrence == day(3))
        s.respond(to: s.pending, minutes: 5, now: day(2))
        item.offsets = []
        s.save(item, now: day(2, 1))
        let remove = PlannerEntry(title: "取消", date: day(2, 2))
        s.save(remove, now: day(2, 1))
        s.checkReminders(now: day(2, 2))
        precondition(s.pending.map(\.event) == [remove.id])
        s.removeEvent(remove.id)
        s.flush()
        let restart = open("changes")
        restart.checkReminders(now: day(4), resuming: true)
        precondition(restart.pending.isEmpty && restart.event(remove.id) == nil)
        print("PASS no retroactive alerts on creation, moved event, disabled snooze and deleted pending entry")
    }

    do {
        let s = open("suspend")
        s.save(PlannerEntry(title: "会议", date: base), now: day(0, -5))
        s.workspaceChanged(NSWorkspace.screensDidSleepNotification, now: day(0, -4))
        s.workspaceChanged(NSWorkspace.willSleepNotification, now: day(0, -3))
        s.workspaceChanged(NSWorkspace.sessionDidResignActiveNotification, now: day(0, -2))
        s.workspaceChanged(NSWorkspace.didWakeNotification, now: day(0, 34))
        s.workspaceChanged(NSWorkspace.screensDidWakeNotification, now: day(0, 35))
        s.checkReminders(now: day(0, 36))
        precondition(!s.mayPresent && s.pending.isEmpty)
        s.workspaceChanged(NSWorkspace.sessionDidBecomeActiveNotification, now: day(0, 37))
        precondition(s.mayPresent && s.pending.count == 1 && s.pending[0].missed)
        s.workspaceChanged(NSWorkspace.didWakeNotification, now: day(0, 38))
        precondition(s.pending.count == 1)
        let hidden = open("presentation")
        let before = Date().addingTimeInterval(-7200)
        hidden.save(PlannerEntry(title: "演示中", date: before.addingTimeInterval(3600)), now: before)
        hidden.setPresentationHidden(true)
        hidden.checkReminders(resuming: true)
        precondition(hidden.pending.isEmpty && !hidden.mayPresent)
        hidden.setPresentationHidden(false)
        precondition(hidden.pending.count == 1 && hidden.pending[0].missed)
        print("PASS concurrent sleep, screen and session transitions, repeated wake, presentation hiding")
    }

    do {
        struct Legacy: Encodable {
            let version = 1
            let notes = [PlannerNote]()
            let events: [PlannerEntry]
        }
        let dir = root.appendingPathComponent("legacy")
        try files.createDirectory(at: dir, withIntermediateDirectories: true)
        var once = PlannerEntry(title: "已读", date: day(-4))
        once.delivered = ["once/0"]
        var series = PlannerEntry(title: "提前一天", date: day(1), cycle: .week, offsets: [1440])
        series.delivered = ["\(series.key(day(1)))/1440"]
        series.deferred = day(0, 10)
        let missed = PlannerEntry(title: "旧提醒", date: day(-3))
        let data = try JSONEncoder().encode(Legacy(events: [once, series, missed]))
        try data.write(to: dir.appendingPathComponent("planner-v1.json"))
        let migration = open("legacy")
        migration.checkReminders(now: day(0, 9), resuming: true)
        precondition(migration.pending.map(\.event) == [missed.id])
        let after = open("legacy")
        after.checkReminders(now: day(0, 10))
        precondition(after.pending.count == 2 && after.pending[0].event == series.id)
        precondition(after.pending[0].occurrence == day(1) && after.event(series.id)?.deferred == nil)
        print("PASS legacy v1 missed, delivered and deferred alerts preserve the intended occurrence")
    }
}
