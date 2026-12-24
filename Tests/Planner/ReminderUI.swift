import AppKit
import SwiftUI

/// Use NSPanel and the real hosting view with private fixtures and no user input.
@MainActor func checkReminderPanel(_ root: URL) throws {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    var model = PlannerStore(directory: root.appendingPathComponent("notification-test"))
    model.testingPanel = true
    var calendarJumps = 0
    model.onShowCalendar = { calendarJumps += 1 }
    model.onShowNotes = {}
    let calendar = Calendar.current
    func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    func settle() {
        model.reminder?.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.13))
        model.reminder?.contentView?.layoutSubtreeIfNeeded()
    }
    func capture(_ name: String, dark: Bool = false) throws {
        guard let panel = model.reminder, let v = panel.contentView else { preconditionFailure("Missing panel") }
        precondition(!panel.isKeyWindow && panel.level == .normal && panel.styleMask.contains(.nonactivatingPanel))
        precondition(panel.alphaValue == 0 && panel.ignoresMouseEvents)
        panel.appearance = .init(named: dark ? .darkAqua : .aqua)
        settle()
        guard let target = ProcessInfo.processInfo.environment["DARLING_REMINDER_PREVIEW"] else { return }
        let out = URL(fileURLWithPath: target, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
        ctx.setBlendMode(.destinationOver)
        ctx.setFillColor(NSColor(white: dark ? 0.14 : 0.98, alpha: 1).cgColor)
        ctx.fill(v.bounds)
        try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
    }
    func click(_ x: CGFloat, _ y: CGFloat) {
        let panel = model.reminder!
        let point = CGPoint(x: x, y: panel.contentView!.bounds.height - y)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = localClickEvent(type, in: panel, at: point, time: ProcessInfo.processInfo.systemUptime)
            NSApp.postEvent(event, atStart: false)
        }
        while let event = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseUp],
                                           until: .distantPast, inMode: .default, dequeue: true) {
            panel.sendEvent(event)
        }
        settle()
    }
    let first = PlannerEntry(title: "午间讲座", date: date(17, 12), cycle: .week, offsets: [1440])
    model.save(first, now: date(22, 9))
    model.checkReminders(now: date(23, 12))
    try capture("tomorrow")
    try capture("tomorrow-dark", dark: true)
    click(358, 24)
    precondition(calendarJumps == 1 && model.selectedDay == date(24, 12) && model.reminder == nil)
    print("PASS clicked calendar on advance reminder for next week's occurrence")
    let directory = root.appendingPathComponent("notification-test")
    let a = PlannerEntry(title: "整理资料，记得带上昨天借来的图书和讨论会记录", date: date(23, 10), offsets: [0, 5, 10])
    let b = PlannerEntry(title: "校对读书会讲义", date: date(23, 17), offsets: [60])
    let c = PlannerEntry(title: "第二天的专题讨论", date: date(24, 13), offsets: [1440])
    for event in [a, b, c] { model.save(event, now: date(22, 10)) }
    model.flush()
    model = PlannerStore(directory: directory)
    model.testingPanel = true
    model.onShowCalendar = {}
    model.checkReminders(now: date(23, 8))
    model.workspaceChanged(NSWorkspace.willSleepNotification, now: date(23, 9))
    model.workspaceChanged(NSWorkspace.didWakeNotification, now: date(23, 16, 30))
    precondition(model.pending.count == 3)
    try capture("missed")
    try capture("missed-dark", dark: true)
    click(350, 24)
    precondition(model.pending.isEmpty && model.reminder == nil)
    print("PASS clicked bulk acknowledgement on a single non-activating sleep recovery panel")
}
