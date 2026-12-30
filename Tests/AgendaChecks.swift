import Foundation

/// Exercise the same calendar archive as the app, under a disposable directory.
@MainActor func checkAgenda(_ dir: URL) async throws {
    let calendar = PlannerDates.calendar
    func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2052, month: 5, day: day, hour: hour))!
    }
    let now = date(19, 12)
    var appointment = PlannerEntry(title: "讨论草稿", date: date(19, 8), offsets: [20])
    let first = PlannerStore(directory: dir)
    first.hidden = true
    first.save(appointment, now: now)
    first.flush()

    let planner = PlannerStore(directory: dir)
    planner.hidden = true
    let tasks = TodoStore(planner: planner, directory: dir)
    func rows(_ term: String = "", at instant: Date? = nil) -> [TodoAgendaDay.Row] {
        TodoAgendaDay.days(planner.entries, matching: term, now: instant ?? now).flatMap(\.rows)
    }
    precondition(rows().map(\.id) == [appointment.id] && tasks.items.isEmpty)
    let allDay = PlannerEntry(title: "展览开幕", date: date(19, 19), allDay: true)
    let repeatEvent = PlannerEntry(title: "晚间散步", date: date(17, 20), cycle: .day)
    let older = PlannerEntry(title: "取票", date: date(18, 10))
    let task = PlannerEntry(title: "提交表格", date: date(20, 15), task: true)
    for entry in [task, repeatEvent, older, allDay] { planner.save(entry, now: now) }
    tasks.syncCalendar(now: now)
    let before = planner.entries
    precondition(rows().map(\.id) == [older.id, allDay.id, appointment.id, repeatEvent.id, task.id])
    precondition(rows("明天").map(\.id) == [task.id] && rows(" 昨天 ").map(\.id) == [older.id])
    precondition(rows("2052-05-19").count == 3 && rows("今天").count == 3 && rows("不存在").isEmpty)
    precondition(planner.entries == before && tasks.items.map(\.eventID) == [task.id])
    precondition(rows("散步").first?.occurrence == date(19, 20))
    rows("散步")[0].toggle(in: planner)
    precondition(rows("散步")[0].done && !rows("散步", at: date(20, 9))[0].done)
    precondition(rows("散步", at: date(20, 9))[0].occurrence == date(20, 20))
    planner.toggle(repeatEvent.id, on: now)
    precondition(!rows("散步")[0].done)
    rows("表格")[0].toggle(in: planner)
    tasks.syncCalendar(now: now)
    precondition(tasks.items.count == 1 && tasks.items[0].completed)
    tasks.toggle(tasks.items[0].id, now: now)
    precondition(!rows("表格")[0].done)
    appointment.title = "讨论提纲"
    appointment.date = date(21, 14)
    planner.save(appointment, now: now)
    precondition(rows("草稿").isEmpty && rows().last?.id == appointment.id)
    precondition(rows("提纲").first?.occurrence == date(21, 14))
    rows("提纲")[0].toggle(in: planner)
    precondition(planner.event(appointment.id)?.isDone(appointment.date) == true)
    planner.removeEvent(older.id)
    planner.flush()
    let reopened = PlannerStore(directory: dir)
    reopened.hidden = true
    let restored = TodoAgendaDay.days(reopened.entries, matching: "", now: now).flatMap(\.rows)
    precondition(restored.map(\.id) == [allDay.id, repeatEvent.id, task.id, appointment.id])
    precondition(restored.last?.done == true && restored.last?.entry.offsets == [20])
    precondition(tasks.items.count == 1 && tasks.items.first?.eventID == task.id)
    print("PASS calendar agenda, existing and new events, grouped all-day and past dates, search, rename, reschedule, deletion and restart")
    print("PASS calendar agenda, single recurring occurrence, two-way completion and no extra tasks or reminders")
}
