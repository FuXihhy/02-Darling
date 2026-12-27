import AppKit
import SwiftUI

/// Exercise the same sheet and local event queue as a normal calendar edit.
/// Use a disposable store and do not deliver events to the user's workspace.
@MainActor
func checkEditor19() throws {
    let c = Calendar.current
    func date(_ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0, year: Int = 2055) -> Date {
        c.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
    }
    let late = date(12, 31, 23, 59, 37)
    let finalMinute = PlannerDates.defaultTime(late, now: late)
    let lateDraft = CalendarDraft(PlannerEntry(title: "今天", date: finalMinute), original: nil, now: late)
    precondition(c.isDate(lateDraft.entry.date, inSameDayAs: late) && lateDraft.recordOnly && lateDraft.entry.offsets.isEmpty)
    precondition(CalendarDraft.suggestedDate(after: late, allDay: false) == date(1, 1, 9, year: 2056))
    let noon = date(1, 5)
    let partial = PlannerEntry(title: "读书", date: date(1, 5, 12, 8), offsets: [0, 5, 10, 1440])
    let filtered = CalendarDraft(partial, original: nil, now: noon)
    precondition(!filtered.recordOnly && filtered.entry.offsets == [0, 5] && filtered.expired == [10, 1440])
    let allDay = PlannerEntry(title: "整理笔记", date: date(1, 5, 18), allDay: true)
    precondition(CalendarDraft(allDay, original: nil, now: noon).recordOnly)
    var old = partial
    old.deferred = date(1, 5, 13)
    let untouched = CalendarDraft(old, original: old, now: date(1, 5, 12, 15))
    precondition(untouched.preservesSchedule && !untouched.recordOnly && untouched.entry == old)
    let series = PlannerEntry(title: "读书", date: date(1, 2), cycle: .weekdays, offsets: [0, 1440])
    let after = CalendarDraft(series, original: nil, now: noon)
    precondition(!after.recordOnly && after.entry.offsets == series.offsets)
    precondition(after.first == date(1, 4) && after.entry.date == after.first)
    var sunday = series
    sunday.date = date(1, 3, 17, 25)
    sunday.allDay = true
    let start = CalendarDraft(sunday, original: nil, now: date(1, 1))
    precondition(start.first == date(1, 4, 9) && start.entry.date == date(1, 4, 17, 25))
    print("PASS explicit record-only at 23:59:37, next year suggestion, past all-day, mixed offsets, preserved snooze and series")

    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = PlannerStore(directory: root)
    model.testingPanel = true
    let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 557),
                       styleMask: .borderless, backing: .buffered, defer: false)
    win.alphaValue = 0
    win.ignoresMouseEvents = true
    win.isReleasedWhenClosed = false
    defer {
        win.close()
        model.flush()
        try? FileManager.default.removeItem(at: root)
    }
    func settle() {
        win.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.10))
        win.contentView?.layoutSubtreeIfNeeded()
    }
    func show(_ draft: PlannerEntry, dark: Bool = false) {
        win.contentView = nil
        win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let view = PlannerEventEditor(store: model, draft: draft)
            .frame(width: 620, height: 557).background(Color(nsColor: .windowBackgroundColor))
        win.contentView = NSHostingView(rootView: view)
        win.orderBack(nil)
        settle()
        settle()
    }
    func capture(_ name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["DARLING_EDITOR_PREVIEW"] else { return }
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let v = win.contentView!
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name + ".png"))
    }
    func click(_ x: CGFloat, _ y: CGFloat) {
        let point = CGPoint(x: x, y: win.contentView!.bounds.height - y)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = localClickEvent(type, in: win, at: point, time: ProcessInfo.processInfo.systemUptime)
            NSApp.postEvent(event, atStart: false)
        }
        while let event = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseUp],
                                          until: .distantPast, inMode: .default, dequeue: true) {
            win.sendEvent(event)
        }
        settle()
    }
    func fields(_ v: NSView) -> [NSTextField] {
        [v as? NSTextField].compactMap { $0 } + v.subviews.flatMap(fields)
    }
    func type(_ value: String, in placeholder: String) {
        let field = fields(win.contentView!).first { $0.placeholderString == placeholder }!
        field.stringValue = value
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
        settle()
    }
    model.selectedDay = series.date
    show(series)
    try capture("weekday")
    click(560, 512)
    precondition(model.selectedDay == date(1, 4) && model.event(series.id)?.date == date(1, 4))
    for offset in -2...11 {
        let day = c.date(byAdding: .day, value: offset, to: date(1, 4))!
        let weekday = (2...6).contains(c.component(.weekday, from: day))
        precondition(model.onDay(day).count == (weekday ? 1 : 0))
    }
    model.selectedDay = date(1, 12)
    show(model.event(series.id)!)
    click(564, 158)
    click(560, 512)
    precondition(model.selectedDay == date(1, 12, 12, 15) && model.event(series.id)?.date == date(1, 4, 12, 15))
    print("PASS weekend start saves on Monday, 14-day grid and later occurrence retained after editing series time")

    // Pre-19 files can store Saturday as a series start. The first actual
    // occurrence stays Monday when updating its clock or switching to all-day.
    let legacy = PlannerEntry(title: "早读", date: date(1, 2), cycle: .weekdays)
    model.save(legacy)
    model.toggle(legacy.id, on: date(1, 4))
    model.selectedDay = date(1, 12)
    show(model.event(legacy.id)!)
    click(564, 158)
    click(560, 512)
    let revised = model.event(legacy.id)!
    precondition(model.selectedDay == date(1, 12, 12, 15) && revised.date == date(1, 4, 12, 15))
    precondition(revised.isDone(revised.date) && !revised.isDone(date(1, 5, 12, 15)))
    show(revised)
    click(574, 118)
    click(560, 512)
    let full = model.event(legacy.id)!
    precondition(full.allDay && model.selectedDay == date(1, 12, 9) && full.isDone(date(1, 4, 9)))
    print("PASS legacy weekend-start series retained completed Monday and selected Tuesday after time and all-day edits")

    let past = PlannerEntry(title: "整理读书笔记", date: date(1, 8, year: 2025))
    show(past)
    try capture("past")
    click(560, 512)
    precondition(model.event(past.id)?.offsets == [] && model.selectedDay == past.date)
    let future = PlannerEntry(title: "整理读书笔记", date: past.date)
    show(future, dark: true)
    try capture("past-dark")
    click(398, 362)
    click(560, 512)
    let saved = model.event(future.id)!
    precondition(saved.date > Date() && saved.offsets == [0])
    let expired = PlannerEntry(title: "准备材料", date: Date().addingTimeInterval(1800), offsets: [120])
    show(expired)
    try capture("expired-offset")
    click(472, 374)
    click(560, 512)
    precondition(model.event(expired.id)?.offsets == [0])
    print("PASS clicked record-only, explicit future time, corrected expired lead time without changing the event")

    let item = PlannerEntry(title: "保留草稿", date: date(2, 9))
    show(item)
    let field = "关联网址或文件（可选）"
    type("https://", in: field)
    try capture("invalid-url")
    click(560, 512)
    precondition(model.event(item.id) == nil)
    type("https://example.org/reference", in: field)
    click(560, 512)
    model.flush()
    let reload = PlannerStore(directory: root)
    precondition(reload.event(item.id)?.link?.host == "example.org" && reload.event(item.id)?.title == item.title)
    precondition(reload.event(past.id)?.offsets == [] && reload.event(series.id)?.date == date(1, 4, 12, 15))
    precondition(PlannerLink.url("file:///tmp/test%20a")?.path == "/tmp/test a")
    precondition(PlannerLink.url("codex://threads/example")?.scheme == "codex")
    precondition(PlannerLink.url("darling-job://antigravity") == AntigravityApp.link)
    for invalid in ["darling-job://antigravity/open", "darling-job://antigravity?command=run",
                    "darling-job://other", "antigravity://open?prompt=test"] {
        precondition(PlannerLink.url(invalid) == nil)
    }
    precondition(PlannerLink.url("https://") == nil && PlannerLink.url("http:///missing") == nil)
    print("PASS rejected incomplete URL, corrected and saved original draft, file and Codex schemes, reloaded from disk")

    func monthEnd(from start: Date, to expected: Date, _ navigate: () throws -> Void) rethrows {
        let draft = PlannerEntry(title: "月末总结", date: start)
        show(draft)
        try navigate()
        click(560, 512)
        precondition(model.event(draft.id)?.date == expected, "Expected \(expected), got \(String(describing: model.event(draft.id)?.date))")
    }
    let jan = date(1, 31, 18, 30)
    try monthEnd(from: jan, to: date(3, 31, 18, 45)) {
        click(300, 134)
        try capture("month-short")
        click(564, 158) // +15 minutes in February should not reset the day.
        click(300, 134)
        try capture("month-restored")
    }
    monthEnd(from: jan, to: jan) { click(300, 134); click(255, 134) }
    monthEnd(from: jan, to: date(3, 28, 18, 30)) {
        click(300, 134)
        click(296, 354) // Explicitly choose the already highlighted February 28.
        click(300, 134)
    }
    monthEnd(from: jan, to: date(3, 24, 18, 30)) {
        click(300, 134)
        click(134, 354) // February 24
        click(300, 134)
    }
    monthEnd(from: jan, to: date(4, 7, 18, 30)) {
        click(300, 134)
        click(285, 407) // One week later
        click(300, 134)
    }
    monthEnd(from: date(1, 31, year: 2056), to: date(2, 29, year: 2056)) { click(300, 134) }
    monthEnd(from: date(3, 31, year: 2056), to: date(1, 31, year: 2056)) { click(255, 134); click(255, 134) }
    monthEnd(from: date(12, 31), to: date(1, 31, year: 2056)) { click(300, 134) }
    print("PASS month-end editor navigation in both directions, clock and day edits, shortcut reset, leap day and year boundary")

    let note = model.newNote(PlannerNote(text: "月末寄信"))
    model.schedule(note, for: jan)
    var closed = false
    win.contentView = nil
    win.setContentSize(CGSize(width: 310, height: 544))
    win.contentView = NSHostingView(rootView: NoteReminderEditor(store: model, id: note) { closed = true }
        .frame(width: 310, height: 544).background(Color(nsColor: .windowBackgroundColor)))
    win.orderBack(nil)
    settle()
    settle()
    click(277, 52)
    click(277, 52)
    try capture("note-restored")
    click(270, 518)
    precondition(closed && model.linked(note)?.date == date(3, 31, 18, 30))
    print("PASS linked note reminder from January 31 through February to March 31 with original time")
    var linked = model.linked(note)!
    linked.offsets = [0, 20, 60, 2880]
    model.save(linked)
    show(linked)
    try capture("calendar-custom-reminder")
    click(443, 319) // add 5 minutes and keep the custom values
    click(560, 512)
    precondition(model.linked(note)?.offsets == linked.offsets.union([5]) && model.linked(note)?.id == linked.id)
    print("PASS calendar editor preserves linked multi-selection with custom lead times")
}
