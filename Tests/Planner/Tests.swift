import Foundation
import AppKit
import SwiftUI

@main @MainActor
struct PlannerTests {
    static func main() throws {
        let file = FileManager.default
        let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("fixtures")
        precondition(!file.fileExists(atPath: root.path))
        try file.createDirectory(at: root, withIntermediateDirectories: true)
        let store = PlannerStore(directory: root)
        let id = store.newNote()
        let text = "为新项目留一张便签\n核对附件、问号和中文输入"
        let link = URL(string:"https://example.org")!
        store.update(id) { $0.text = text; $0.favorite = true; $0.link = link }
        store.schedule(id, for: .now)
        let entryID = store.linked(id)!.id
        let later = Date().addingTimeInterval(3800)
        store.schedule(id, for: later)
        precondition(store.entries.count == 1 && store.event(entryID)?.date == later)
        store.update(id) { $0.text = "更改标题\n链接仍在"; $0.pinned = true; $0.frame = CGRect(x: 10,y: 20,width: 380,height: 295) }
        precondition(store.linked(id)?.title == "更改标题")
        store.flush()
        let reload = PlannerStore(directory: root)
        precondition(reload.entries == store.entries && reload.notes == store.notes)
        reload.pin(id, false)
        precondition(reload.notes.count == 1 && reload.note(id)?.pinned == false && reload.note(id)?.favorite == true)
        reload.toggle(entryID, on: later)
        precondition(reload.event(entryID)?.isDone(later) == true)
        let day = Calendar.current.date(byAdding: .day, value: 30, to: later)!
        precondition(reload.move(entryID, to: day))
        precondition(reload.onDay(day).count == 1 && reload.onDay(later).isEmpty)
        precondition(!reload.event(entryID)!.isDone(day))
        reload.removeNote(id)
        precondition(reload.notes.isEmpty && reload.entries.isEmpty)
        reload.addReminder(title: "检查结果", date: later, link: link)
        reload.flush()
        precondition(PlannerStore(directory: root).entries.first?.link == link)
        let damaged = root.appendingPathComponent("planner-v1.json")
        let raw = Data([42,91,2])
        try raw.write(to: damaged)
        let invalid = PlannerStore(directory: root)
        invalid.addReminder(title: "abc", date: later, link: nil)
        invalid.flush()
        let preserved = try Data(contentsOf: damaged)
        precondition(invalid.blocked && invalid.storageError != nil && preserved == raw)
        print("PASS notes, pins, linked event edit/unique/remove, completion, drag, restart, corruption safety")

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        func date(_ month: Int, _ day: Int, _ hour: Int, _ min: Int, _ year: Int = 2026) -> Date {
            cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: min))!
        }
        var daily = PlannerEntry(title:"早读", date: date(3,7,9,30), cycle:.day, offsets: [0,10])
        precondition(daily.occurrence(on: date(3,8,18,15), calendar: cal) == date(3,8,9,30))
        precondition(daily.collect(now: date(3,8,9,20), calendar: cal))
        precondition(!daily.collect(now: date(3,8,9,25), calendar: cal))
        precondition(daily.collect(now: date(3,8,9,31), calendar: cal))
        var reloaded = try JSONDecoder().decode(PlannerEntry.self, from: JSONEncoder().encode(daily))
        precondition(!reloaded.collect(now: date(3,8,9,32), calendar: cal))
        reloaded.notices = nil // A pre-18 archive has only the deferred timestamp.
        reloaded.deferred = date(3,8,9,40)
        precondition(reloaded.collect(now: date(3,8,9,41), calendar: cal))
        precondition(!reloaded.collect(now: date(3,8,9,41), calendar: cal))
        var cross = PlannerEntry(title: "跨年", date: date(1,1,0,5,2027), offsets: [10,1440])
        precondition(cross.collect(now: date(12,31,0,6), calendar: cal))
        precondition(cross.collect(now: date(12,31,23,55), calendar: cal))
        precondition(!cross.collect(now: date(1,1,0,1,2027), calendar: cal))
        var repeating = PlannerEntry(title: "每月", date: date(1,31,8,0), cycle: .month)
        precondition(repeating.occurrence(on: date(2,28,1,0), calendar: cal) == nil)
        precondition(repeating.occurrence(on: date(3,31,1,0), calendar: cal) == date(3,31,8,0))
        repeating.cycle = .weekdays
        precondition(repeating.occurrence(on: date(3,8,10,30), calendar: cal) == nil)
        precondition(repeating.collect(now: date(3,9,8,50), calendar: cal))
        precondition(!repeating.collect(now: date(3,9,8,55), calendar: cal))
        print("PASS recurrence, DST, year crossing, reminder delivery, persisted duplicate prevention, snooze, overdue recovery")
        precondition(PlannerDates.defaultTime(date(1,1,0,0), now: date(1,1,9,4), in: cal) == date(1,1,9,45))
        precondition(PlannerDates.defaultTime(date(12,31,0,0), now: date(12,31,23,53), in: cal) == date(12,31,23,59))
        precondition(PlannerDates.defaultTime(date(4,1,0,0), now: date(3,3,21,0), in: cal) == date(4,1,9,0))
        precondition(PlannerDates.changing(date(1,31,18,25), year: 2024, month: 2, in: cal) == date(2,29,18,25,2024))
        precondition(PlannerDates.changing(date(2,29,18,25,2024), year: 2025, month: 2, in: cal) == date(2,28,18,25,2025))
        precondition(PlannerDates.applyingTime(date(3,7,9,30), to: date(3,8,0,0), in: cal) == date(3,8,9,30))
        precondition(PlannerDates.parseTime("02:30", on: date(3,8,0,0), in: cal) == nil)
        precondition(PlannerDates.roll(date(3,8,1,42), column:.hour, steps:1, in:cal) == date(3,8,3,42))
        precondition(PlannerDates.roll(date(3,8,3,42), column:.hour, steps:-1, in:cal) == date(3,8,1,42))
        precondition(PlannerDates.roll(date(1,4,23,59), column:.minute, steps:1, in:cal) == date(1,4,23,0))
        precondition(PlannerDates.roll(date(1,4,23,59), column:.hour, steps:1, in:cal) == date(1,4,0,59))
        precondition(PlannerDates.roll(date(1,4,0,0), column:.hour, steps:-1, in:cal) == date(1,4,23,0))
        precondition(PlannerDates.roll(date(1,4,0,0), column:.minute, steps:-1, in:cal) == date(1,4,0,59))
        print("PASS wheel skips DST gaps and wraps both columns independently without drifting across dates")
        for clock in ["9:07", "09:07", "907", "0907", "９：０７", "9：07"] {
            precondition(PlannerDates.parseTime(clock, on: date(1,2,0,0), in: cal) == date(1,2,9,7))
        }
        for bad in ["", "24:00", "09:65", "9:1", "99", "-1:00", "12:00:00", "1a0"] {
            precondition(PlannerDates.parseTime(bad, on: date(1,2,0,0), in: cal) == nil)
        }
        for (year, month, expected) in [(2021, 2, 28), (2026, 12, 35), (2026, 11, 42)] {
            let anchor = Calendar.current.date(from: DateComponents(year: year, month: month, day: 15))!
            let days = PlannerDates.days(anchor, monthly: true)
            precondition(days.count == expected && Set(days).count == expected)
            precondition(Calendar.current.component(.weekday, from: days[0]) == 2)
            precondition(Calendar.current.component(.weekday, from: days.last!) == 1)
        }
        print("PASS planner month layouts, leap years, daylight saving, 24-hour parsing and late-night defaults")
        if CommandLine.arguments.contains("--interact") {
            calendarFlow(root)
            try checkReminderRecovery()
            try checkReminderPanel(root)
            checkPaging(root)
            try checkDayMarkers(root)
            try checkEditor19()
        }
        if CommandLine.arguments.contains("--snapshot") {
            _ = NSApplication.shared
            let target = URL(fileURLWithPath: ProcessInfo.processInfo.environment["DARLING_CAL_PREVIEWS"] ?? "Tests/Planner")
            let mock = PlannerStore(directory: root.appendingPathComponent("mock"))
            let sample = mock.newNote()
            mock.update(sample) { $0.text = "关于今天\n\n喝一杯茶，去散步。\n记得买奶油蛋糕。"; $0.favorite = true }
            mock.schedule(sample, for: .now.addingTimeInterval(1000))
            mock.addReminder(title: "新项目 · 推进原型", date: .now.addingTimeInterval(3600), link: nil)
            mock.save(PlannerEntry(title: "阅读与思考", date: .now.addingTimeInterval(7200), category: 2, cycle: .day))
            func shot<V: View>(_ name: String, _ view: V, width: CGFloat = 650, height: CGFloat = 500) throws {
                let host = NSHostingView(rootView: view.frame(width: width, height: height).background(Color(nsColor: .windowBackgroundColor)))
                host.frame = NSRect(x: 0, y: 0, width: width, height: height)
                let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                if name.hasSuffix("-dark") { win.appearance = NSAppearance(named: .darkAqua) }
                win.isReleasedWhenClosed = false
                win.contentView = host
                win.layoutIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.15))
                host.layoutSubtreeIfNeeded()
                let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])!.write(to: target.appendingPathComponent(name + ".png"))
                win.close()
            }
            let blank = PlannerStore(directory: root.appendingPathComponent("blank"))
            blank.selectedDay = mock.selectedDay
            try shot("calendar-empty", PlannerCalendarView(store: blank), width: 670, height: 565)
            try shot("calendar-empty-dark", PlannerCalendarView(store: blank), width: 670, height: 565)
            try shot("calendar", PlannerCalendarView(store: mock), width: 670, height: 565)
            mock.weekExpanded = true
            try shot("calendar-expanded", PlannerCalendarView(store: mock), width: 670, height: 565)
            mock.calendarMode = 1
            try shot("calendar-week", PlannerCalendarView(store: mock), width: 670, height: 565)
            mock.calendarMode = 2
            try shot("calendar-day", PlannerCalendarView(store: mock), width: 670, height: 565)
            try shot("calendar-editor", PlannerEventEditor(store: mock, draft: mock.entries.last!), width: 620, height: 557)
            try shot("calendar-editor-dark", PlannerEventEditor(store: mock, draft: mock.entries.last!), width: 620, height: 557)
            try shot("calendar-jump", PlannerMonthGrid(selection: .constant(mock.selectedDay), close: {}), width: 264, height: 270)
            try shot("notes", PlannerNotesView(store: mock))
            try shot("pin", PlannerPaper(store: mock, id: sample, floating: true, autoFocus: false), width: 268, height: 205)
            print("PASS generated isolated offscreen planner snapshots")
        }
    }

    /// Direct process-local events to a transparent, inactive test window.
    /// Neither coordinates nor field edits are sent to the user's desktop.
    private static func calendarFlow(_ root: URL) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let model = PlannerStore(directory: root.appendingPathComponent("calendar-flow"))
        defer { model.flush() }
        let initial = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 22))!
        model.selectedDay = initial
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 670, height: 565), styleMask: [.borderless], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.alphaValue = 0
        win.ignoresMouseEvents = true
        defer { win.close() }
        func settle() {
            win.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            win.contentView?.layoutSubtreeIfNeeded()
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
        win.contentView = NSHostingView(rootView: PlannerCalendarView(store: model).frame(width: 670, height: 565))
        win.orderBack(nil)
        // Let the first hosting layout finish before dispatching the first
        // mouse-down, including when the test suite runs under load.
        settle()
        win.contentView?.displayIfNeeded()
        settle()
        click(77, 165) // empty corner of the adjacent-month cell, well outside the printed number
        precondition(PlannerDates.dayID(model.selectedDay) == "2026-11-30")
        click(55, 172)
        precondition(PlannerDates.dayID(model.selectedDay) == "2026-10-26")
        click(211, 80)
        precondition(PlannerDates.dayID(model.selectedDay) == "2026-11-26")
        click(265, 80)
        precondition(Calendar.current.isDateInToday(model.selectedDay))
        model.selectedDay = initial
        settle()
        click(574, 39)
        precondition(model.calendarMode == 1)
        click(250, 168)
        precondition(PlannerDates.dayID(model.selectedDay) == "2026-12-23")
        click(613, 39)
        precondition(model.calendarMode == 2)
        click(211, 80)
        precondition(PlannerDates.dayID(model.selectedDay) == "2026-12-24")
        var destination = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 31, hour: 14, minute: 20))!
        var closed = false
        let binding = Binding<Date>(get: { destination }, set: { destination = $0 })
        let jump = NSHostingView(rootView: PlannerMonthGrid(selection: binding, close: { closed = true }).frame(width: 264, height: 270))
        win.contentView = nil
        win.setContentSize(NSSize(width: 264, height: 270))
        win.contentView = jump
        settle()
        let year = fields(jump).first { $0.placeholderString == "年份" }!
        year.stringValue = "2024"
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: year)
        settle()
        click(132, 78)
        precondition(closed && PlannerDates.dayID(destination) == "2024-02-29" && PlannerDates.time(destination) == "14:20")
        let draft = PlannerEntry(title: "测试日程", date: initial, cycle: .week)
        win.contentView = nil
        win.setContentSize(NSSize(width: 620, height: 557))
        let editor = NSHostingView(rootView: PlannerEventEditor(store: model, draft: draft).frame(width: 620, height: 557))
        win.contentView = editor
        settle()
        func fields(_ view: NSView) -> [NSTextField] {
            [view as? NSTextField].compactMap { $0 } + view.subviews.flatMap(fields)
        }
        var field: NSTextField { fields(editor).first { $0.placeholderString == "时:分" }! }
        func enter(_ input: String) {
            field.stringValue = input
            NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
            settle()
        }
        click(550, 193) // 20:00
        click(565, 158) // +15
        precondition(field.stringValue == "20:15")
        func wheelViews(_ view: NSView) -> [PlannerWheelView] {
            [view as? PlannerWheelView].compactMap { $0 } + view.subviews.flatMap(wheelViews)
        }
        func wheel(_ column: Int) -> PlannerWheelView {
            let wheels = wheelViews(editor).sorted { $0.convert($0.bounds, to:nil).midX < $1.convert($1.bounds, to:nil).midX }
            precondition(wheels.count == 2)
            return wheels[column]
        }
        func scroll(_ column: Int, units: CGScrollEventUnit, amount: Int32) {
            // Convert to an AppKit event and deliver to this offscreen column only.
            let local = CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0)!
            wheel(column).scrollWheel(with: NSEvent(cgEvent: local)!)
            settle()
        }
        func wheelTime() -> String {
            let hour = (wheel(0).accessibilityValue() as! NSNumber).intValue
            let minute = (wheel(1).accessibilityValue() as! NSNumber).intValue
            return String(format:"%02d:%02d", hour, minute)
        }
        click(444, 158)
        settle()
        precondition(wheelTime() == "20:15", "Wheel after manual input: \(wheelTime())")
        scroll(0, units: .line, amount: -1)
        precondition(wheelTime() == "21:15")
        scroll(1, units: .pixel, amount: -11)
        precondition(wheelTime() == "21:15")
        scroll(1, units: .pixel, amount: -15)
        precondition(wheelTime() == "21:16")
        click(374, 151)
        precondition(wheelTime() == "20:16")
        click(427, 206)
        precondition(wheelTime() == "20:17")
        let arrow = NSEvent.keyEvent(with:.keyDown, location:.zero, modifierFlags:[],timestamp:1,
          windowNumber:win.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:126)!
        wheel(1).keyDown(with:arrow)
        settle()
        precondition(wheelTime() == "20:16")
        let minute = wheel(1)
        let input = CGEvent(scrollWheelEvent2Source:nil, units:.line, wheelCount:1, wheel1:-1, wheel2:0, wheel3:0)!
        for _ in 0..<4 { minute.scrollWheel(with: NSEvent(cgEvent:input)!) }
        settle()
        precondition(wheelTime() == "20:20")
        func drag(_ view: PlannerWheelView, from y: CGFloat, to end: CGFloat) {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
                let position = view.convert(NSPoint(x:view.bounds.midX, y:type == .leftMouseDown ? y : end),to:nil)
                let mouse = localClickEvent(type, in:win, at:position, time:ProcessInfo.processInfo.systemUptime, queued:false)
                if type == .leftMouseDown { view.mouseDown(with:mouse) }
                if type == .leftMouseDragged { view.mouseDragged(with:mouse) }
                if type == .leftMouseUp { view.mouseUp(with:mouse) }
            }
            settle()
        }
        drag(minute, from:11, to:63)
        precondition(wheelTime() == "20:18")
        drag(minute, from:11, to:63)
        precondition(wheelTime() == "20:16")
        func exportWheels(_ host: NSView, dark: Bool = false) {
            guard CommandLine.arguments.contains("--snapshot") else { return }
            let folder = ProcessInfo.processInfo.environment["DARLING_CAL_PREVIEWS"] ?? "Tests/Planner"
            try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            settle()
            settle()
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            let context = NSGraphicsContext(bitmapImageRep: rep)!
            context.cgContext.setBlendMode(.destinationOver)
            context.cgContext.setFillColor(NSColor(white: dark ? 0.15 : 0.98, alpha: 1).cgColor)
            context.cgContext.fill(host.bounds)
            let name = dark ? "calendar-wheel-dark.png" : "calendar-wheel.png"
            try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
        }
        exportWheels(editor)
        click(378, 180)
        settle()
        precondition(wheelViews(editor).isEmpty && field.stringValue == "20:16")
        enter("26:90")
        click(133, 316)
        click(569, 512)
        precondition(model.entries.isEmpty && field.stringValue == "26:90")
        click(444, 156)
        settle()
        precondition(wheelViews(editor).count == 2)
        click(569, 512)
        precondition(model.entries.isEmpty)
        scroll(1, units: .line, amount: 1)
        precondition(wheelTime() == "20:15", "Wheel after manual input: \(wheelTime())")
        click(529, 163)
        settle()
        precondition(wheelViews(editor).isEmpty && field.stringValue == "20:15")
        print("PASS keyboard to wheels, mouse, partial trackpad deltas, rapid scroll, drag, row clicks, arrows, direct input and validity")
        enter("９：０７")
        click(569, 512)
        precondition(model.entries.count == 1 && PlannerDates.dayID(model.selectedDay) == "2026-12-23")
        precondition(PlannerDates.time(model.selectedDay) == "09:07" && model.selectedDay == model.entries[0].date)
        print("PASS local calendar clicks, month boundary, year jump, week/day controls, invalid time guard, full-width time, presets, save")
        if CommandLine.arguments.contains("--snapshot") {
            win.contentView = nil
            win.setContentSize(NSSize(width: 620, height: 557))
            win.appearance = NSAppearance(named: .darkAqua)
            var example = draft
            example.date = PlannerDates.parseTime("20:16", on: initial)!
            let themed = NSHostingView(rootView: PlannerEventEditor(store: model, draft: example).frame(width: 620, height: 557))
            win.contentView = themed
            win.orderBack(nil)
            settle()
            click(444, 158)
            settle()
            precondition(wheelViews(themed).count == 2)
            exportWheels(themed, dark: true)
        }
    }
}
