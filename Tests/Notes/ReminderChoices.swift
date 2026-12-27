import SwiftUI
import AppKit

extension NoteFlow {
    static func reminderChoices(in folder: URL) throws {
        let store = PlannerStore(directory: folder)
        store.testingPanel = true
        store.onShowCalendar = {}
        let note = store.newNote(PlannerNote(text: "午后的读书会\n带上读书笔记。"))
        var closed = 0
        func popup(_ height: CGFloat = 544) -> NSWindow {
            window(NoteReminderEditor(store: store, id: note) { closed += 1 }, 310, height)
        }
        let create = popup()
        click(create, x: 263, y: 294) // next week
        fill("1200", in: create)
        click(create, x: 263, y: 454) // 15 minutes
        click(create, x: 119, y: 486) // one hour
        click(create, x: 263, y: 486) // previous day
        try snapshot(create, "associate-advance")
        precondition(store.linked(note) == nil)
        click(create, x: 269, y: 519)
        create.close()
        let event = store.linked(note)!
        precondition(closed == 1 && event.offsets == [0,15,60,1440] && PlannerDates.time(event.date) == "12:00")
        let edit = popup()
        click(edit, x: 275, y: 422) // off
        click(edit, x: 275, y: 422) // on restores earlier choices
        click(edit, x: 46, y: 453)  // remove on-time
        precondition(key("\r", code: 36, flags: [], in: edit))
        edit.close()
        let revised = store.linked(note)!
        precondition(revised.offsets == [15,60,1440] && store.entries.count == 1 && revised.id == event.id)
        store.flush()
        let copy = PlannerStore(directory: folder)
        copy.testingPanel = true
        precondition(copy.linked(note)?.offsets == revised.offsets)
        for offset in [1440,60,15] {
            let time = revised.trigger(for: revised.date, offset: offset, calendar: .current)
            copy.checkReminders(now: time.addingTimeInterval(-1))
            precondition(copy.pending.isEmpty)
            copy.checkReminders(now: time)
            precondition(copy.pending.count == 1 && copy.pending.first?.offset == offset)
            copy.respond(to: copy.pending, minutes: nil, now: time)
        }
        copy.checkReminders(now: revised.date)
        precondition(copy.pending.isEmpty)
        print("PASS create, select four leads, mute and restore, deselect on-time, reload and fire only three selected alerts")

        var custom = revised
        custom.offsets = [0, 37, 60, 2880]
        store.save(custom)
        let inherited = popup(576)
        inherited.appearance = NSAppearance(named: .darkAqua)
        settle()
        try snapshot(inherited, "associate-custom-dark")
        click(inherited, x: 42, y: 518) // remove 37 minutes
        precondition(key("\r", code: 36, flags: [], in: inherited))
        inherited.close()
        precondition(store.linked(note)?.offsets == [0,60,2880])
        let cancel = popup(576)
        click(cancel, x: 46, y: 454)
        click(cancel, x: 209, y: 550)
        cancel.close()
        precondition(closed == 4 && store.linked(note)?.offsets == [0,60,2880])
        store.flush()
        precondition(PlannerStore(directory: folder).linked(note)?.offsets == [0,60,2880])
        print("PASS non-preset 37 minutes and 2 days, remove one, cancel changes and reopen")

        typealias Editor = PlannerCustomReminderEditor
        precondition(Editor.minutes("０３", unit: 60) == 180)
        precondition(Editor.minutes("365", unit: 1440) == 525600)
        for bad in ["","0","-2","2.5","366","999999999999999999999"] {
            precondition(Editor.minutes(bad, unit: 1440) == nil)
        }
        var selected: Set<Int> = [0,5]
        var accepted = false
        let field = window(Editor(selection: Binding(get: { selected }, set: { selected = $0 }),
                                  elapsed: { $0 >= 90 }, close: { accepted = true }), 292, 151)
        for value in ["5", "95", "0"] {
            fill(value, in: field)
            _ = key("\r", code: 36, flags: [], in: field)
            precondition(!accepted && selected == [0,5])
        }
        fill("37", in: field)
        try snapshot(field, "custom-reminder-input")
        precondition(key("\r", code: 36, flags: [], in: field))
        field.close()
        precondition(accepted && selected == [0,5,37])
        print("PASS custom reminder entry and Return, full-width digits, duplicate, elapsed, invalid and overflow guards")
    }
}
