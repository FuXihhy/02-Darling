import AppKit
import SwiftUI

/// Runs with an empty, temporary application support directory and invisible
/// windows. Neither the system pasteboard nor any real task data is used.
@MainActor func checkTodo(_ dir: URL) async throws {
    let planner = PlannerStore(directory: dir)
    planner.hidden = true
    let todo = TodoStore(planner: planner, directory: dir)
    let cargo = CargoStore(directory: dir)
    cargo.protectedIDs = { [weak todo] in todo?.protectedIDs ?? [] }
    var completions = 0
    todo.onComplete = { completions += 1 }
    func waitUntil(_ predicate: () -> Bool) async throws {
        for _ in 0..<200 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        precondition(predicate())
    }
    func snapshot(_ name: String, width: CGFloat = 732, dark: Bool = false) async throws {
        let height: CGFloat = 537
        let host = NSHostingView(rootView: TodoView(store: todo, cargo: cargo)
            .frame(width: width, height: height)
            .background(dark ? Color(red: 0.112, green: 0.105, blue: 0.126) : Color(red: 0.998, green: 0.994, blue: 0.987))
            .environment(\.locale, Locale(identifier: "zh_CN")))
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        host.frame = rect
        let win = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.alphaValue = 0
        win.ignoresMouseEvents = true
        win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        win.contentView = host
        win.orderBack(nil)
        defer { win.close() }
        try await Task.sleep(for: .milliseconds(230))
        host.layoutSubtreeIfNeeded()
        precondition(host.fittingSize.width <= width + 1)
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { preconditionFailure("todo capture") }
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name + ".png"))
    }
    let location = dir.appendingPathComponent("todo-v1.json")
    todo.draft = "  \n"
    precondition(todo.addDraft() == nil && !FileManager.default.fileExists(atPath: location.path))
    todo.draft = ""
    try await snapshot("todo-empty")
    cargo.addText("校样与批注")
    try await waitUntil { !cargo.busy && cargo.items.count == 1 }
    let sourceID = cargo.items[0].id
    await checkNoteUndoLinks(dir.appendingPathComponent("note-undo"), cargoID: sourceID)
    todo.create(from: [sourceID,sourceID])
    precondition(todo.items.isEmpty && todo.draftCargo == [sourceID])
    precondition(todo.protectedIDs.contains(sourceID))
    todo.draft = "   整理阅读笔记   "
    let first = todo.addDraft()!
    todo.importLines(["准备周五的讨论提纲", "", "给新拍的照片分类", "看完本周的阅读材料", "整理下载目录"])
    precondition(todo.items.count == 5 && todo.item(first)?.title == "整理阅读笔记")
    let second = todo.items[1].id, third = todo.items[2].id, fourth = todo.items[3].id
    precondition(todo.indent(third))
    precondition(todo.item(third) == nil && todo.item(second)?.steps.first?.id == third)
    todo.undo()
    precondition(todo.indent(third))
    todo.promote(todo.item(second)!.steps[0], from: second)
    precondition(todo.item(second)?.steps.isEmpty == true && todo.items[2].id == third)
    todo.move(third, to: first)
    precondition(todo.items.map(\.id).prefix(3) == [third, first, second])
    todo.undo()
    precondition(todo.items[0].id == first)
    precondition(TodoDrop.move([TodoDrop.provider(third)], store: todo, to: second))
    try await waitUntil { todo.items[1].id == third }
    todo.nudge(third, by: 1)
    precondition(todo.items[1].id == second)
    let provider = NSItemProvider()
    provider.registerDataRepresentation(forTypeIdentifier: TodoDrop.cargoType, visibility: .ownProcess) { completion in
        completion(Data("\(UUID().uuidString),\(sourceID.uuidString),\(sourceID.uuidString)".utf8), nil)
        return nil
    }
    precondition(TodoDrop.accept([provider], cargo: cargo, attach: { todo.attach($0, to: second) }))
    try await waitUntil { todo.item(second)?.cargo == [sourceID] }
    precondition(!todo.indent(second))
    todo.update(first) { $0.starred = true }
    todo.update(third) { $0.starred = true }
    todo.filter = .starred
    todo.move(third, to: first)
    precondition(todo.items.map(\.id).prefix(3) == [third, second, first])
    todo.undo()
    todo.filter = .all
    todo.toggle(third)
    precondition(completions == 1 && todo.done(todo.item(third)!))
    todo.undo()
    precondition(!todo.done(todo.item(third)!))
    let note = planner.newNote(PlannerNote(text: "双翼备忘"))
    todo.update(first) { $0.noteID = note }
    todo.addStep("补上资料链接", to: first)
    todo.addStep("确认最终版本", to: first)
    todo.update(first) { $0.steps[0].done = true }
    todo.query = "最终"
    precondition(todo.items.filter { todo.visible($0) }.map(\.id) == [first])
    todo.query = ""
    print("PASS blank draft, cargo references, multi-line import, drop providers, keyboard and filtered ordering, restore, notes and subtask search")
    var link = todo.schedule(second)!
    let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now)!
    link.date = Calendar.current.date(bySettingHour: 14, minute: 30, second: 0, of: tomorrow)!
    link.offsets = [0,37,2880]
    planner.save(link)
    todo.attachEvent(link, to: second)
    planner.save(PlannerEntry(title: "普通日程", date: tomorrow))
    todo.syncCalendar()
    precondition(todo.items.count == 5 && planner.entries.count == 2)
    todo.toggle(second)
    precondition(planner.event(link.id)!.isDone(link.date) && completions == 1)
    planner.toggle(link.id, on: link.date)
    precondition(!todo.done(todo.item(second)!))
    todo.rename(second, "完善讨论提纲")
    precondition(planner.event(link.id)?.title == "完善讨论提纲")
    precondition(planner.event(link.id)?.offsets == [0,37,2880])
    var revised = planner.event(link.id)!
    revised.title = "准备小组讨论提纲"
    planner.save(revised)
    try await waitUntil { todo.item(second)?.title == revised.title }
    todo.unschedule(second)
    precondition(planner.event(link.id) == nil && todo.item(second)?.eventID == nil)
    todo.undo()
    precondition(todo.item(second)?.eventID == link.id)
    todo.remove(second)
    precondition(todo.item(second) == nil && planner.event(link.id) == nil)
    todo.undo()
    precondition(todo.items[1].id == second && planner.event(link.id) != nil)
    let regular = PlannerEntry(title: "复习课堂笔记", date: .now, task: true, cycle: .day, offsets: [])
    planner.save(regular)
    todo.syncCalendar()
    let repeatTask = todo.items.first { $0.eventID == regular.id }!
    todo.toggle(repeatTask.id)
    precondition(todo.done(repeatTask) && !todo.done(repeatTask, now: tomorrow))
    planner.removeEvent(regular.id)
    todo.syncCalendar()
    precondition(todo.item(repeatTask.id)?.eventID == nil)
    todo.associate(fourth, jobID: "sample")
    todo.linkedJob = { _ in "Codex 已完成" }
    precondition(!todo.done(todo.item(fourth)!))
    todo.toggle(todo.items[4].id)
    todo.selected = nil
    planner.flush()
    let reopen = PlannerStore(directory: dir)
    let restored = TodoStore(planner: reopen, directory: dir)
    precondition(restored.items == todo.items && restored.protectedIDs == [sourceID])
    print("PASS two-way completion and rename, custom reminders, detach, restore, recurrence, independent Codex state and reload")
    try await snapshot("todo-board")
    try await snapshot("todo-dark", width: 670, dark: true)
    let damaged = dir.appendingPathComponent("corrupted")
    let empty = PlannerStore(directory: damaged)
    let bad = damaged.appendingPathComponent("todo-v1.json")
    let original = Data("invalid test".utf8)
    try original.write(to: bad)
    let invalid = TodoStore(planner: empty, directory: damaged)
    invalid.importLines(["should not be saved"])
    let preserved = try Data(contentsOf: bad)
    precondition(invalid.blocked && preserved == original)
    print("PASS preserved unreadable todo file, rendered light, dark, empty and compact board")
}

@MainActor private func checkNoteUndoLinks(_ dir: URL, cargoID: UUID) async {
    let domain = "local.darling.test.undo." + UUID().uuidString
    let preferences = UserDefaults(suiteName: domain)!
    defer { preferences.removePersistentDomain(forName: domain) }
    let planner = PlannerStore(directory: dir, preferences: preferences)
    planner.hidden = true
    planner.askBeforeDeletingNotes = false
    let todo = TodoStore(planner: planner, directory: dir)
    // Let the actual planner observer consume the deletion before undoing it.
    func drainSync() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
    let note = planner.newNote(PlannerNote(text: "复核材料"))
    let date = Date.now.addingTimeInterval(3600)
    planner.schedule(note, for: date, offsets: [])
    var event = planner.linked(note)!
    event.task = true
    planner.save(event)
    await drainSync()
    let id = todo.items[0].id
    todo.addStep("核对附件", to: id)
    todo.attach([cargoID], to: id)
    let original = todo.item(id)!
    planner.requestNoteDeletion(note, in: nil)
    await drainSync()
    precondition(todo.items.count == 1 && todo.item(id)?.eventID == nil && todo.protectedIDs == [cargoID])
    planner.undoNoteRemoval()
    // The planner has already flushed. A restart before the next main-queue
    // turn must not create a second task from the restored entry either.
    let reopened = PlannerStore(directory: dir, preferences: preferences)
    reopened.hidden = true
    precondition(TodoStore(planner: reopened, directory: dir).items == [original])
    await drainSync()
    precondition(todo.items == [original])
    planner.toggle(event.id, on: date)
    await drainSync()
    precondition(todo.item(id)?.completed == true)
    todo.toggle(id)
    precondition(planner.event(event.id)?.isDone(date) == false)
    print("PASS undo after note deletion reuses the original task, checklist, cargo and completion link across deferred sync and reload")

    planner.requestNoteDeletion(note, in: nil)
    await drainSync()
    let replacement = PlannerEntry(title: original.title, date: date, task: true, offsets: [])
    planner.save(replacement)
    todo.attachEvent(replacement, to: id)
    planner.undoNoteRemoval()
    await drainSync()
    precondition(todo.item(id)?.eventID == replacement.id && todo.item(id)?.cargo == [cargoID])
    precondition(todo.items.count == 2 && todo.items.filter { $0.eventID == event.id }.count == 1)
    print("PASS undo does not replace a newer schedule or merge equal titles")
}
