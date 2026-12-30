import AppKit
import Combine

struct TodoStep: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var done = false
}

struct TodoItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var detail = ""
    var starred = false
    var completed = false
    var steps: [TodoStep] = []
    var cargo: [UUID] = []
    var noteID: UUID?
    var eventID: UUID?
    // An undoable note deletion detaches this row. Keep the exact event ID
    // across the gap between the planner's save and our deferred sync.
    var undoEventID: UUID?
    var jobID: String?
}

enum TodoSection: String, CaseIterable, Identifiable {
    case tasks = "待办", agenda = "日历日程", wishes = "想做的事"
    var id: Self {self}
    var symbol: String {
        switch self {
        case .tasks: "checklist"
        case .agenda: "calendar"
        case .wishes: "heart"
        }
    }
    var searchHint: String {
        switch self {
        case .tasks: "搜索待办"
        case .agenda: "搜索日程"
        case .wishes: "搜索想法或备注"
        }
    }
}

enum TodoFilter: String, CaseIterable, Identifiable {
    case all = "全部", today = "今天", starred = "重要", planned = "已安排", completed = "已完成"
    var id: Self { self }
}

@MainActor final class TodoStore: ObservableObject {
    let planner: PlannerStore
    let wishes: WishStore
    @Published var section = TodoSection.tasks
    @Published var agendaQuery = ""
    @Published var wishQuery = ""
    var searchText: String {
        get {
            switch section {
            case .tasks: query
            case .agenda: agendaQuery
            case .wishes: wishQuery
            }
        }
        set {
            switch section {
            case .tasks: query = newValue
            case .agenda: agendaQuery = newValue
            case .wishes: wishQuery = newValue
            }
        }
    }
    private let file: URL
    private var observer: AnyCancellable?
    private var pendingSync = false
    private(set) var blocked = false
    @Published private(set) var items = [TodoItem]()
    @Published private(set) var error: String?
    @Published var draft = ""
    @Published var draftCargo = [UUID]()
    @Published var focusRequest = 0
    @Published var selected: UUID?
    @Published var filter = TodoFilter.all
    @Published var query = ""
    @Published var expandDone = false
    @Published private(set) var notice: String?
    private var undoAction: (() -> Void)?
    private var heldCargo = Set<UUID>()
    private var noticeWork: DispatchWorkItem?
    private var canModify: Bool { !blocked && !planner.blocked }
    var onHandoff: (([UUID], String, UUID) -> Void)?
    var onNote: ((UUID) -> Void)?
    var onCalendar: ((Date) -> Void)?
    var onCargo: (([UUID]) -> Void)?
    var onComplete: (() -> Void)?
    var linkedJob: ((String) -> String?)?
    var onJob: ((String) -> Void)?
    var protectedIDs: Set<UUID> {
        Set(items.flatMap(\.cargo)).union(draftCargo).union(heldCargo)
    }

    init(planner: PlannerStore, directory: URL) {
        self.planner = planner
        wishes = WishStore(directory: directory)
        file = directory.appendingPathComponent("todo-v1.json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: file.path) {
                let saved = try JSONDecoder().decode([TodoItem].self, from: Data(contentsOf: file))
                let links = saved.compactMap(\.eventID)
                guard Set(saved.map(\.id)).count == saved.count, Set(links).count == links.count
                else { throw CocoaError(.fileReadCorruptFile) }
                items = saved
            }
        } catch {
            blocked = true
            self.error = "无法读取待办，原文件已保留。请检查本地数据目录。"
        }
        syncCalendar()
        // Multiple @Published notifications can precede a single planner edit.
        // Wait for the whole transaction before reading its final state.
        observer = planner.objectWillChange.sink { [weak self] _ in
            guard let self, !self.pendingSync else { return }
            self.pendingSync = true
            DispatchQueue.main.async { [weak self] in
                self?.pendingSync = false
                self?.syncCalendar()
            }
        }
    }
    @discardableResult private func commit(_ next: [TodoItem]) -> Bool {
        guard canModify else { return false }
        if items == next { return true }
        do {
            let data = try JSONEncoder().encode(next)
            try data.write(to: file, options: .atomic)
            items = next
            error = nil
            return true
        } catch {
            self.error = "未能保存待办，请检查磁盘空间和写入权限。"
            return false
        }
    }

    private func clearUndo() {
        noticeWork?.cancel()
        noticeWork = nil
        notice = nil
        undoAction = nil
        heldCargo.removeAll()
    }
    private func record(_ message: String, cargo: [UUID] = [], undo: @escaping () -> Void) {
        clearUndo()
        notice = message
        heldCargo = Set(cargo)
        undoAction = undo
        let job = DispatchWorkItem { [weak self] in self?.clearUndo() }
        noticeWork = job
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: job)
    }
    func undo() {
        let action = undoAction
        clearUndo()
        action?()
    }
    func item(_ id: UUID?) -> TodoItem? { items.first { $0.id == id } }
    func event(_ item: TodoItem) -> PlannerEntry? {
        guard let id = item.eventID, let e = planner.event(id), e.task else { return nil }
        return e
    }
    // Show one row per series. Its checkmark belongs to the next scheduled
    // local day (including today), never to the entire recurrence.
    static func occurrence(_ e: PlannerEntry, at now: Date, calendar: Calendar = .current) -> Date {
        let first = e.firstOccurrence(calendar: calendar)
        if e.cycle == .once || now <= first { return first }
        for offset in 0...62 {
            if let day = calendar.date(byAdding: .day, value: offset, to: now),
               let next = e.occurrence(on: day, calendar: calendar) { return next }
        }
        return first
    }
    func deadline(_ item: TodoItem, now: Date = .now) -> Date? {
        event(item).map { Self.occurrence($0, at: now) }
    }
    func done(_ item: TodoItem, now: Date = .now) -> Bool {
        guard let e = event(item) else { return item.completed }
        return e.isDone(Self.occurrence(e, at: now))
    }
    func visible(_ item: TodoItem, now: Date = .now) -> Bool {
        switch filter {
        case .all: break
        case .today:
            guard let due = deadline(item, now: now), Calendar.current.isDate(due, inSameDayAs: now) else { return false }
        case .planned: guard event(item) != nil else { return false }
        case .starred: guard item.starred else { return false }
        case .completed: guard done(item, now: now) else { return false }
        }
        let word = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return word.isEmpty || item.title.localizedCaseInsensitiveContains(word)
            || item.detail.localizedCaseInsensitiveContains(word)
            || item.steps.contains { $0.title.localizedCaseInsensitiveContains(word) }
    }
    func syncCalendar(now: Date = .now) {
        guard canModify else { return }
        let entries = planner.entries.filter(\.task)
        var byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        let linked = Set(items.compactMap(\.eventID))
        var next = items
        for i in next.indices {
            // Only reclaim our own event, and never displace a newer link.
            let previous = next[i].undoEventID.flatMap { linked.contains($0) ? nil : $0 }
            next[i].undoEventID = nil
            guard let id = next[i].eventID ?? previous else { continue }
            if let e = byID.removeValue(forKey: id) {
                next[i].eventID = id
                next[i].title = e.title
                next[i].completed = e.isDone(Self.occurrence(e, at: now))
            } else {
                // Calendar deletion or conversion to an ordinary appointment
                // must never discard the user's attachments or checklist.
                if planner.canUndoRemoval(ofEvent: id) { next[i].undoEventID = id }
                next[i].eventID = nil
            }
        }
        for e in entries where byID[e.id] != nil {
            next.append(TodoItem(title: e.title, completed: e.isDone(Self.occurrence(e, at: now)),
                                 noteID: e.noteID, eventID: e.id))
        }
        commit(next)
    }
    func schedule(_ id: UUID) -> PlannerEntry? {
        guard let t = item(id) else { return nil }
        if let existing = event(t) { return existing }
        let due = CalendarDraft.suggestedDate(after: .now, allDay: false)
        return PlannerEntry(title: t.title, date: due, task: true)
    }
    func attachEvent(_ event: PlannerEntry, to id: UUID) {
        guard let current = item(id), event.task, planner.event(event.id) != nil else { return }
        if current.eventID == nil {
            update(id) { $0.eventID = event.id }
            if current.completed, !event.isDone(Self.occurrence(event, at: .now)) {
                planner.toggle(event.id, on: Self.occurrence(event, at: .now))
            }
        }
        planner.flush()
        syncCalendar()
    }
    func unschedule(_ id: UUID) {
        guard canModify, let task = item(id), let e = event(task) else { return }
        let complete = done(task)
        guard update(id, { $0.eventID = nil; $0.completed = complete }) else { return }
        planner.removeEvent(e.id)
        planner.flush()
        record("已取消日程和提醒") { [weak self] in
            guard let self, self.item(id)?.eventID == nil, self.item(id) != nil else { return }
            self.restore(e, to: id)
        }
    }
    private func restore(_ e: PlannerEntry, to id: UUID) {
        guard planner.event(e.id) == nil, let task = item(id) else { return }
        if let note = e.noteID, planner.note(note) == nil || planner.linked(note) != nil { return }
        var restored = e
        restored.title = task.title
        planner.save(restored)
        attachEvent(restored, to: id)
    }
    func associate(_ id: UUID, jobID: String) { update(id) { $0.jobID = jobID } }
    func create(from ids: [UUID]) {
        section = .tasks
        filter = .all
        query = ""
        for id in ids where !draftCargo.contains(id) { draftCargo.append(id) }
        focusRequest += 1
    }
    func importLines(_ lines: [String]) {
        let fresh = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.map { TodoItem(title: $0) }
        guard !fresh.isEmpty, commit(items + fresh) else { return }
        section = .tasks
        filter = .all
        query = ""
        selected = fresh.last?.id
        record("已添加 \(fresh.count) 项待办") { [weak self] in
            guard let self else { return }
            _ = self.commit(self.items.filter { !fresh.contains($0) })
        }
    }
    @discardableResult func addDraft() -> UUID? {
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let entry = TodoItem(title: title, starred: filter == .starred, cargo: draftCargo)
        guard commit(items + [entry]) else { return nil }
        draft = ""
        draftCargo = []
        query = ""
        if filter != .starred { filter = .all }
        selected = entry.id
        record("已添加待办") { [weak self] in
            guard let self, self.item(entry.id) == entry else { return }
            if self.commit(self.items.filter { $0.id != entry.id }) && self.draft.isEmpty && self.draftCargo.isEmpty {
                self.draft = entry.title
                self.draftCargo = entry.cargo
            }
        }
        return entry.id
    }
    @discardableResult func update(_ id: UUID, _ apply: (inout TodoItem) -> Void) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return false }
        var copy = items
        apply(&copy[i])
        return commit(copy)
    }
    func rename(_ id: UUID, _ value: String) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let t = item(id), text != t.title else { return }
        if var e = event(t) {
            guard e.noteID == nil, update(id, { $0.title = text }) else { return }
            e.title = text
            planner.save(e)
            planner.flush()
        } else { update(id) { $0.title = text } }
    }
    func toggle(_ id: UUID, now: Date = .now) {
        guard canModify, let task = item(id) else { return }
        let completed = !done(task, now: now)
        let occurrence = deadline(task, now: now)
        guard update(id, { $0.completed = completed }) else { return }
        if let e = event(task), let date = occurrence {
            planner.toggle(e.id, on: date)
            planner.flush()
        } else if completed { onComplete?() }
        record(completed ? "已完成" : "已恢复待办") { [weak self] in
            guard let self, let restored = self.item(id), restored.eventID == task.eventID else { return }
            if let e = self.event(restored), let occurrence,
               e.occurrence(on: occurrence) == occurrence, e.isDone(occurrence) == completed {
                self.planner.toggle(e.id, on: occurrence)
                self.planner.flush()
                self.syncCalendar()
            } else if occurrence == nil {
                self.update(id) { $0.completed = !completed }
            }
        }
    }
    func attach(_ ids: [UUID], to id: UUID) {
        update(id) { task in
            for newID in ids where !task.cargo.contains(newID) { task.cargo.append(newID) }
        }
    }
    func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let task = items[index], saved = event(task)
        guard commit(items.filter { $0.id != id }) else { return }
        if let saved { planner.removeEvent(saved.id); planner.flush() }
        if selected == id { selected = nil }
        record("已删除待办", cargo: task.cargo) { [weak self] in
            guard let self, self.item(id) == nil else { return }
            var copy = self.items, restored = task
            restored.eventID = nil
            copy.insert(restored, at: min(index, copy.count))
            if self.commit(copy), let saved { self.restore(saved, to: id) }
        }
    }
    // Reorder only visible slots so a filtered drag leaves hidden rows in place.
    func move(_ id: UUID, to target: UUID) {
        guard id != target, let source = item(id), let other = item(target),
              done(source) == done(other), visible(source), visible(other) else { return }
        let indices = items.indices.filter { visible(items[$0]) && done(items[$0]) == done(source) }
        var rows = indices.map { items[$0] }
        guard let i = rows.firstIndex(of: source), let j = rows.firstIndex(of: other) else { return }
        rows.insert(rows.remove(at: i), at: j)
        var next = items
        for (offset, index) in indices.enumerated() { next[index] = rows[offset] }
        let prior = items.map(\.id)
        guard commit(next) else { return }
        selected = id
        record("已调整顺序") { [weak self] in
            guard let self, self.items.map(\.id) == next.map(\.id) else { return }
            let byID = Dictionary(uniqueKeysWithValues: self.items.map { ($0.id, $0) })
            self.commit(prior.compactMap { byID[$0] })
        }
    }
    func nudge(_ id: UUID, by offset: Int) {
        guard let row = item(id) else { return }
        let group = items.filter { visible($0) && done($0) == done(row) }
        guard let index = group.firstIndex(of: row), group.indices.contains(index + offset) else { return }
        move(id, to: group[index + offset].id)
    }
    func addStep(_ title: String, to id: UUID) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty { update(id) { $0.steps.append(TodoStep(title: clean)) } }
    }
    // Only a plain task can be represented by a checklist line without loss.
    // Do not drop a schedule, star, child, attachment or conversation.
    @discardableResult func indent(_ id: UUID) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return false }
        let task = items[i]
        guard task.detail.isEmpty, task.cargo.isEmpty, task.steps.isEmpty, !task.starred,
              task.noteID == nil, task.eventID == nil, task.jobID == nil, !task.completed,
              let previous = items[..<i].lastIndex(where: { visible($0) && !done($0) }) else { return false }
        var copy = items
        let parent = copy[previous].id
        let step = TodoStep(id: task.id, title: task.title)
        copy[previous].steps.append(step)
        copy.remove(at: i)
        guard commit(copy) else { return false }
        selected = parent
        record("已缩进为子任务") { [weak self] in
            guard let self, let index = self.items.firstIndex(where: { $0.id == parent }),
                  self.items[index].steps.contains(step), self.item(id) == nil else { return }
            var restored = self.items
            restored[index].steps.removeAll { $0.id == id }
            restored.insert(task, at: min(i, restored.count))
            if self.commit(restored) { self.selected = id }
        }
        return true
    }
    func promote(_ step: TodoStep, from parent: UUID) {
        guard item(step.id) == nil, let i = items.firstIndex(where: { $0.id == parent }),
              items[i].steps.contains(step) else { return }
        var copy = items
        copy[i].steps.removeAll { $0.id == step.id }
        copy.insert(TodoItem(id: step.id, title: step.title, completed: step.done), at: i + 1)
        if commit(copy) { clearUndo() }
    }
}
