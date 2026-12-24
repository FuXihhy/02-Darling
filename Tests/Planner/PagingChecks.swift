import SwiftUI
import AppKit

/// Unlike a CGEvent, this event belongs to a known, invisible test window.
/// It never enters a system input queue.
private final class PageInput: NSEvent {
    weak var owner: NSWindow?
    var position = CGPoint.zero
    var vector = CGPoint.zero
    var clock = 0.0
    var kind: NSEvent.Phase = .began
    var inertia: NSEvent.Phase = []
    var flags: NSEvent.ModifierFlags = []
    override var type: NSEvent.EventType { .scrollWheel }
    override var window: NSWindow? { owner }
    override var windowNumber: Int { owner?.windowNumber ?? 0 }
    override var locationInWindow: CGPoint { position }
    override var scrollingDeltaX: CGFloat { vector.x }
    override var scrollingDeltaY: CGFloat { vector.y }
    override var timestamp: TimeInterval { clock }
    override var phase: NSEvent.Phase { kind }
    override var momentumPhase: NSEvent.Phase { inertia }
    override var modifierFlags: NSEvent.ModifierFlags { flags }
    override var hasPreciseScrollingDeltas: Bool { true }
}

@MainActor func checkPaging(_ root: URL) {
    let calendar = PlannerDates.calendar
    let model = PlannerStore(directory: root.appendingPathComponent("paging"))
    model.testingPanel = true
    let initial = calendar.date(from: DateComponents(year: 2027, month: 1, day: 31))!
    model.selectedDay = initial
    let win = NSWindow(contentRect: NSRect(x: 20, y: 20, width: 670, height: 565),
                       styleMask: [.borderless], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.alphaValue = 0
    win.ignoresMouseEvents = true
    let host = NSHostingView(rootView: PlannerCalendarView(store: model).frame(width: 670, height: 565))
    win.contentView = host
    win.orderBack(nil)
    defer { win.close() }
    func settle() {
        win.layoutIfNeeded()
        RunLoop.main.run(until: .init(timeIntervalSinceNow: 0.065))
        host.layoutSubtreeIfNeeded()
    }
    func areas(_ v: NSView) -> [CalendarPagingView] {
        if let a = v as? CalendarPagingView { return [a] }
        return v.subviews.flatMap(areas)
    }
    func zone(_ grid: Bool) -> CalendarPagingView {
        let list = areas(host).filter { $0.vertical == grid }
        precondition(list.count == 1)
        return list[0]
    }
    var time = 1.0
    func event(_ x: CGFloat, _ y: CGFloat, grid: Bool = true) -> PageInput {
        let view = zone(grid)
        let e = PageInput()
        e.owner = win
        time += 0.025
        e.clock = time
        e.position = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        e.vector = CGPoint(x: x, y: y)
        return e
    }
    func send(_ x: CGFloat, _ y: CGFloat, _ phase: NSEvent.Phase, grid: Bool = true) {
        let input = event(x, y, grid: grid)
        input.kind = phase
        NSApp.sendEvent(input)
        settle()
    }
    func swipe(_ x: CGFloat, _ y: CGFloat, to expected: String, grid: Bool = true) {
        let original = model.selectedDay
        send(x, y, .began, grid: grid)
        precondition(model.selectedDay == original, "Preview must not alter selection")
        send(0, 0, .ended, grid: grid)
        precondition(PlannerDates.dayID(model.selectedDay) == expected, "Expected \(expected) got \(model.selectedDay)")
    }
    // Compare the agenda itself, not just selectedDay: the old sliding
    // agenda also kept the selection stable while moving the entire list.
    func agendaImage() -> Data {
        let pane = zone(false)
        let rect = pane.convert(pane.bounds, to: host).insetBy(dx: 1, dy: 1).integral
        let bitmap = host.bitmapImageRepForCachingDisplay(in: rect)!
        host.cacheDisplay(in: rect, to: bitmap)
        return bitmap.representation(using: .png, properties: [:])!
    }
    func restAfterRelease() {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.32))
        settle()
    }
    // A missing attachment exercises the real opener without launching a
    // browser or another application. Click both the mark and the arrow.
    let missing = root.appendingPathComponent(UUID().uuidString + ".pdf")
    let linked = PlannerEntry(title: "整理期末报告与参考资料", date: initial.addingTimeInterval(9 * 3600),
                              link: missing, task: true, cycle: .week, offsets: [15])
    model.save(linked)
    restAfterRelease()
    let before = model.entries
    let agenda = zone(false)
    for inset in [63.0, 46.0] {
        let point = agenda.convert(CGPoint(x: agenda.bounds.maxX - inset, y: agenda.bounds.maxY - 59), to: nil)
        let stamp = ProcessInfo.processInfo.systemUptime
        NSApp.postEvent(localClickEvent(.leftMouseUp, in: win, at: point, time: stamp), atStart: true)
        win.sendEvent(localClickEvent(.leftMouseDown, in: win, at: point, time: stamp, queued: false))
        while let next = NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .default, dequeue: true) {
            win.sendEvent(next)
        }
        settle()
        precondition(model.message?.contains("重新关联") == true)
        precondition(model.entries == before && model.selectedDay == initial && win.attachedSheet == nil)
        model.message = nil
        settle()
    }
    model.removeEvent(linked.id)
    print("PASS resource mark and arrow open a missing-file notice without editing or completing the event")
    model.save(PlannerEntry(title: "归还图书", date: initial.addingTimeInterval(9 * 3600), offsets: []))
    model.save(PlannerEntry(title: "午间讲座", date: initial.addingTimeInterval(12 * 3600), offsets: []))
    for mode in 0...2 {
        model.calendarMode = mode
        model.selectedDay = initial
        restAfterRelease()
        let original = agendaImage()
        send(0, -110, .began)
        precondition(agendaImage() == original, "Vertical preview moved the agenda")
        send(0, 0, .cancelled)
        restAfterRelease()
        precondition(agendaImage() == original, "Cancelled page changed the agenda")
        send(-80, 0, .began)
        send(-95, 0, .changed)
        precondition(agendaImage() == original, "Horizontal preview moved the agenda")
        send(0, 0, .ended)
        restAfterRelease()
        precondition(model.selectedDay != initial && agendaImage() != original, "Committed day did not replace the agenda")
    }
    model.calendarMode = 0
    model.selectedDay = initial
    print("PASS agenda pixels unchanged until release and on cancellation, then replaced in month/week/day")
    settle()
    swipe(-75, 4, to: "2027-02-28")
    let tail = event(-90, 0)
    tail.kind = []
    tail.inertia = .began
    NSApp.sendEvent(tail)
    settle()
    precondition(PlannerDates.dayID(model.selectedDay) == "2027-02-28")
    swipe(1, -64, to: "2027-03-31")
    swipe(68, 0, to: "2027-02-28")
    swipe(0, 80, to: "2027-01-31")
    swipe(0, 60, to: "2026-12-31")
    swipe(-64, 0, to: "2027-01-31")
    send(0, -130, .began)
    send(0, 120, .changed)
    send(0, 0, .ended)
    precondition(model.selectedDay == initial)
    send(-150, 1, .began)
    send(0, 0, .cancelled)
    precondition(model.selectedDay == initial)
    send(140, 0, .began)
    send(-230, -210, .changed)
    send(0, 0, .ended)
    precondition(PlannerDates.dayID(model.selectedDay) == "2027-02-28")
    swipe(72, 0, to: "2027-01-31")
    print("PASS preview, rollback, OS cancellation, reversal with axis lock and fast consecutive swipes")
    for (mode, next) in [(1,"2027-02-07"), (2,"2027-02-01")] {
        model.calendarMode = mode
        settle()
        swipe(0, -75, to: next)
        swipe(80, 0, to: "2027-01-31")
        swipe(-70, 0, to: next, grid: false)
        swipe(3, 67, to: "2027-01-31")
        let agenda = zone(false)
        precondition(!agenda.route(event(0, 80, grid: false)))
        precondition(!agenda.route(event(-80, 0)))
        let modifier = event(-80, 0)
        modifier.flags = .option
        precondition(!zone(true).route(modifier))
        modifier.flags = []
        modifier.owner = nil
        precondition(!zone(true).route(modifier))
    }
    swipe(-20, 0, to: "2027-01-31")
    send(-20, 0, .began)
    send(-24, 0, .changed)
    send(0, 0, .ended)
    precondition(PlannerDates.dayID(model.selectedDay) == "2027-02-01")
    func drag(_ dx: CGFloat, _ dy: CGFloat) {
        let v = zone(true)
        let start = v.convert(CGPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil)
        let startTime = ProcessInfo.processInfo.systemUptime
        var events = [NSEvent]()
        for (kind, fraction) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseDragged, 0.4),
                                  (.leftMouseDragged, 1.0), (.leftMouseUp, 1.0)] {
            let p = CGPoint(x: start.x+dx*fraction, y: start.y+dy*fraction)
            events.append(localClickEvent(kind, in: win, at: p, time: startTime+fraction*0.15))
        }
        for event in events { NSApp.postEvent(event, atStart: false) }
        while let e = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp],
                                      until: .distantPast, inMode: .default, dequeue: true) {
            win.sendEvent(e)
        }
        settle()
    }
    model.calendarMode = 0
    model.selectedDay = initial
    settle()
    drag(-80, 0)
    precondition(PlannerDates.dayID(model.selectedDay) == "2027-02-28", "dragged left: \(model.selectedDay)")
    drag(0, -80)
    precondition(PlannerDates.dayID(model.selectedDay) == "2027-01-31", "dragged down: \(model.selectedDay)")
    print("PASS calendar pointer drag left and down without changing the day by click")
    var wheel = CalendarPaging()
    precondition(wheel.step(x: 0, y: -1, time: 1, precise: false)?.direction == 1)
    precondition(wheel.step(x: 0, y: -1, time: 1.02, precise: false) == nil)
    precondition(wheel.step(x: 0, y: 1, time: 1.4, precise: false)?.direction == -1)
    precondition(wheel.step(x: 47, y: -46, time: 2, precise: true, phase: .began) == nil)
    precondition(wheel.step(x: 80, y: 0, time: 2.1, precise: true, phase: .cancelled)?.commits != true)
    // Adjacent months can share a week, or meet exactly on a Monday.
    // At every point in the glide there must be one row per week and
    // neither a gap nor an overlap, even with a taller selected week.
    var layouts = 0
    for month in 0..<24 {
        let from = calendar.date(byAdding: .month, value: month, to: initial)!
        for direction in [-1, 1] {
            let to = calendar.date(byAdding: .month, value: direction, to: from)!
            let pair = CalendarSlide.Pair(from: from, to: to, mode: 0, vertical: true, direction: direction)
            for expanded in [true, false] {
                let size = CGSize(width: 346, height: 359)
                let rows = CalendarWeekFrame.rows(from, pair: pair, expanded: expanded, size: size)
                precondition(Set(rows.map(\.monday)).count == rows.count)
                for step in 0...20 {
                    let t = CGFloat(step)/20
                    let bands = rows.map { row in
                        let y = row.start.minY * (1-t) + row.end.minY * t
                        let bottom = row.start.maxY * (1-t) + row.end.maxY * t
                        return y...bottom
                    }
                    precondition(bands.first!.lowerBound < 0.01 && bands.last!.upperBound >= size.height - 0.01)
                    for (a,b) in zip(bands, bands.dropFirst()) {
                        precondition(abs(a.upperBound - b.lowerBound) < 0.01)
                    }
                    layouts += 1
                }
            }
        }
    }
    print("PASS", layouts, "normal and expanded vertical month layouts without gaps or duplicate weeks")
    let slide = CalendarSlide()
    let gesture = CalendarPan(vertical: true, distance: -100)
    slide.receive(gesture, store: model, reduceMotion: true)
    precondition(slide.pair == nil && model.selectedDay == initial)
    slide.receive(.page(1), store: model, reduceMotion: true)
    precondition(slide.pair == nil && PlannerDates.dayID(model.selectedDay) == "2027-02-28")
    print("PASS reduced motion skips preview and changes only on release")
    print("PASS local four-way scroll events across month, week and day, short months, inertia, dead zone, vertical list scroll and window isolation")
}
