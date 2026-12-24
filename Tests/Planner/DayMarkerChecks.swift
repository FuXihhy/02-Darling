import AppKit
import SwiftUI

@MainActor func checkDayMarkers(_ root: URL) throws {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let store = PlannerStore(directory: root.appendingPathComponent("day-markers"))
    store.testingPanel = true
    let cal = PlannerDates.calendar
    func date(_ day: Int, _ hour: Int = 12) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }
    @discardableResult
    func add(_ day: Int, _ hour: Int, _ title: String, done: Bool = false,
             category: Int = 1, cycle: PlannerEntry.Cycle = .once) -> PlannerEntry {
        let item = PlannerEntry(title: title, date: date(day, hour), category: category, cycle: cycle, offsets: [])
        store.save(item)
        if done { store.toggle(item.id, on: item.date) }
        return item
    }
    add(8, 10, "取书", done: true)
    add(14, 10, "排练", category: 0)
    add(17, 13, "读书会", done: true)
    add(17, 18, "散步", category: 3)
    add(21, 9, "借书", done: true)
    add(22, 12, "午餐")
    add(23, 10, "练习", done: true)
    add(23, 16, "植物浇水")
    let first = add(24, 9, "整理读书会讲义")
    add(24, 12, "午间讲座", done: true, category: 0)
    add(24, 16, "归还图书", done: true, category: 2)
    add(25, 8, "取件")
    add(25, 9, "布置书桌", category: 3)
    add(25, 10, "系里例会", category: 0)
    add(25, 11, "午餐")
    add(25, 14, "练琴", done: true)
    let daily = add(26, 7, "晨跑", done: true, cycle: .day)
    precondition(store.event(daily.id)!.isDone(date(26, 7)) && !store.event(daily.id)!.isDone(date(27, 7)))
    store.selectedDay = date(24)

    let size = CGSize(width: 670, height: 565)
    let win = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
                       backing: .buffered, defer: false)
    win.alphaValue = 0
    win.ignoresMouseEvents = true
    win.isReleasedWhenClosed = false
    defer { win.close(); store.flush() }
    let host = NSHostingView(rootView: PlannerCalendarView(store: store)
        .frame(width: size.width, height: size.height).background(Color(nsColor: .windowBackgroundColor)))
    win.contentView = host
    win.appearance = NSAppearance(named: .aqua)
    win.orderBack(nil)

    func settle() {
        win.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.17))
        host.layoutSubtreeIfNeeded()
    }
    func click(_ x: CGFloat, _ y: CGFloat) {
        let point = CGPoint(x: x, y: size.height - y)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            NSApp.postEvent(localClickEvent(type, in: win, at: point, time: ProcessInfo.processInfo.systemUptime), atStart: false)
        }
        while let event = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseUp],
                                           until: .distantPast, inMode: .default, dequeue: true) {
            win.sendEvent(event)
        }
        settle()
    }
    func capture(_ name: String? = nil) throws -> NSBitmapImageRep {
        settle()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        if let name, let target = ProcessInfo.processInfo.environment["DARLING_REMINDER_PREVIEW"] {
            let out = URL(fileURLWithPath: target, isDirectory: true)
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
        }
        return rep
    }
    // At this fixed viewport the fourth December row is Dec 21–27.
    // Read the actual symbol pixels in each cell, excluding the agenda.
    // Saturation thresholds tolerate both appearances and edge antialiasing.
    func marks(_ rep: NSBitmapImageRep, _ day: Int, week: Bool = false) -> (checks: Int, dots: Int) {
        let scale = CGFloat(rep.pixelsWide) / size.width
        let center = (week ? 75.5 : 58.0) + CGFloat(day - 21) * (week ? 86.5 : 49.5)
        let height: CGFloat = week ? 181 : 418
        var checks = 0, dots = 0
        for y in Int((height - 12) * scale)...Int((height + 12) * scale) {
            for x in Int((center - 22) * scale)...Int((center + 22) * scale) {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let r = color.redComponent, g = color.greenComponent, b = color.blueComponent
                if g - r > 0.16 && g - b > 0.05 { checks += 1 }
                if r - g > 0.18 && g - b > 0.20 { dots += 1 }
            }
        }
        return (checks, dots)
    }
    func check(_ rep: NSBitmapImageRep, week: Bool = false) {
        let row = (21...27).map { marks(rep, $0, week: week) }
        let expected = [(true, false), (false, true), (true, true), (true, true),
                        (true, true), (true, false), (false, true)]
        for (i, observed) in row.enumerated() {
            let (hasCheck, hasDot) = expected[i]
            precondition((observed.checks >= 4) == hasCheck && (observed.dots >= 4) == hasDot,
                         "Wrong completion marks on Dec \(21 + i), week mode \(week): \(observed)")
        }
        // The selected 24th shows two completed items and one open. The
        // crowded 25th must keep both kinds even though its last item is done.
        precondition(row[3].checks > row[0].checks && store.onDay(date(25)).count == 5)
    }
    let before = try capture("month-markers")
    check(before)
    click(428, 168)
    precondition(store.event(first.id)!.isDone(first.date))
    let complete = try capture("month-complete")
    let all = marks(complete, 24)
    precondition(all.dots == 0 && all.checks > marks(before, 24).checks)
    click(428, 168)
    precondition(!store.event(first.id)!.isDone(first.date))
    check(try capture())
    win.appearance = NSAppearance(named: .darkAqua)
    check(try capture("month-markers-dark"))
    win.appearance = NSAppearance(named: .aqua)
    store.calendarMode = 1
    check(try capture("week-markers"), week: true)
    print("PASS month and week marker pixels, light/dark, overflow, daily series, clicked complete and restore")

    store.calendarMode = 0
    store.selectedDay = cal.date(from: DateComponents(year: 2027, month: 1, day: 31))!
    settle()
    click(211, 80)
    precondition(PlannerDates.dayID(store.selectedDay) == "2027-02-28")
    click(179, 80)
    precondition(PlannerDates.dayID(store.selectedDay) == "2027-01-31")
    print("PASS month arrows retain January 31 after visiting February 28")
}
