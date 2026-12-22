import AppKit
import SwiftUI

struct PlannerNote: Identifiable, Codable, Equatable {
    var id = UUID()
    var text = ""
    var edited = Date()
    var favorite = false
    var pinned = false
    var frame: CGRect?
    var motif = 0
    var link: URL?
    var title: String {
        let first = text.split(whereSeparator: \.isNewline).first?.trimmingCharacters(in: .whitespaces) ?? ""
        return first.isEmpty ? "新备忘" : String(first.prefix(90))
    }
}

struct PlannerEntry: Identifiable, Codable, Equatable {
    enum Cycle: String, Codable, CaseIterable { case once = "不重复", day = "每天", weekdays = "工作日", week = "每周", month = "每月" }
    var id = UUID()
    var title: String
    var date: Date
    var link: URL?
    var noteID: UUID?
    var allDay = false
    var task = false
    var category = 0
    var cycle = Cycle.once
    var offsets: Set<Int> = [0]
    var finished: Set<String> = []
    var delivered: Set<String> = []
    var deferred: Date?

    func occurrence(on day: Date, calendar: Calendar = .current) -> Date? {
        guard calendar.compare(day, to: date, toGranularity: .day) != .orderedAscending else { return nil }
        switch cycle {
        case .once: guard calendar.isDate(day, inSameDayAs: date) else { return nil }
        case .day: break
        case .weekdays: guard (2...6).contains(calendar.component(.weekday, from: day)) else { return nil }
        case .week: guard calendar.component(.weekday, from: date) == calendar.component(.weekday, from: day) else { return nil }
        case .month: guard calendar.component(.day, from: date) == calendar.component(.day, from: day) else { return nil }
        }
        if !allDay && calendar.isDate(day, inSameDayAs: date) { return date }
        return calendar.date(bySettingHour: allDay ? 9 : calendar.component(.hour, from: date),
                             minute: allDay ? 0 : calendar.component(.minute, from: date),
                             second: 0, of: day)
    }
    func key(_ occurrence: Date) -> String {
        cycle == .once ? "once" : String(Int(occurrence.timeIntervalSince1970))
    }
    func isDone(_ occurrence: Date) -> Bool { finished.contains(key(occurrence)) }
    mutating func reschedule() {
        delivered.removeAll()
        deferred = nil
        finished.removeAll()
    }
    // A short grace period handles wakes without replaying old reminders on every launch.
    mutating func collect(now: Date, calendar: Calendar = .current) -> Bool {
        let earliest = now.addingTimeInterval(-15 * 60)
        var notify = false
        if let deferred, deferred <= now {
            self.deferred = nil
            notify = deferred >= earliest
        }
        let day = calendar.startOfDay(for: earliest)
        for i in 0...2 {
            guard let d = calendar.date(byAdding: .day, value: i, to: day),
                  let event = occurrence(on: d, calendar: calendar), !isDone(event) else { continue }
            for offset in offsets {
                let trigger = event.addingTimeInterval(-Double(offset * 60))
                guard trigger >= earliest, trigger <= now else { continue }
                let token = "\(key(event))/\(offset)"
                if delivered.insert(token).inserted { notify = true }
            }
        }
        return notify
    }
}

private struct PlannerArchive: Codable {
    var version = 1
    var notes: [PlannerNote] = []
    var events: [PlannerEntry] = []
}

@MainActor
final class PlannerStore: ObservableObject {
    @Published private var archive = PlannerArchive()
    @Published var selectedNote: UUID?
    @Published var selectedDay = Date()
    @Published var calendarMode = 0
    @Published var weekExpanded = false
    @Published var message: String?
    @Published private(set) var storageError: String?
    private(set) var blocked = false
    private var dirty = false
    private let url: URL
    private var saveWork: DispatchWorkItem?
    private var timer: Timer?
    var onShowCalendar: (() -> Void)?
    var onShowNotes: (() -> Void)?
    var panels: [UUID: PlannerPinPanel] = [:]
    var reminder: NSPanel?
    var pending: [UUID] = []
    var hidden = false
    var notes: [PlannerNote] { archive.notes }
    var entries: [PlannerEntry] { archive.events }

    init(directory: URL) {
        url = directory.appendingPathComponent("planner-v1.json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: url.path) {
                let saved = try JSONDecoder().decode(PlannerArchive.self, from: Data(contentsOf: url))
                guard saved.version == 1,
                      Set(saved.notes.map(\.id)).count == saved.notes.count,
                      Set(saved.events.map(\.id)).count == saved.events.count else { throw CocoaError(.fileReadCorruptFile) }
                archive = saved
            }
        } catch {
            blocked = true
            storageError = "暂时无法读取本地记录，已保留原文件。\(url.path)"
        }
        selectedNote = notes.sorted { $0.edited > $1.edited }.first?.id
    }
    deinit { timer?.invalidate() }
    func restorePins() {
        guard !blocked else { return }
        for item in notes where item.pinned { showPin(item.id, focus: false) }
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.checkReminders() }
            }
            timer?.tolerance = 1
        }
        checkReminders()
    }
    private func changed() {
        dirty = true
        saveWork?.cancel()
        let job = DispatchWorkItem { [weak self] in self?.flush() }
        saveWork = job
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: job)
    }
    func flush() {
        guard !blocked, dirty else { return }
        do {
            let data = try JSONEncoder().encode(archive)
            try data.write(to: url, options: [.atomic])
            dirty = false
            storageError = nil
        } catch {
            storageError = "本地保存失败，请检查剩余空间或目录权限。\(error.localizedDescription)"
        }
    }
    func note(_ id: UUID?) -> PlannerNote? { notes.first { $0.id == id } }
    func event(_ id: UUID?) -> PlannerEntry? { entries.first { $0.id == id } }
    func linked(_ note: UUID) -> PlannerEntry? { entries.first { $0.noteID == note } }
    func quickNote() {
        guard !blocked else { return }
        let id = newNote()
        pin(id, true)
    }
    @discardableResult
    func newNote(_ item: PlannerNote = PlannerNote()) -> UUID {
        guard !blocked, note(item.id) == nil else { return item.id }
        archive.notes.insert(item, at: 0)
        selectedNote = item.id
        changed()
        return item.id
    }
    func update(_ id: UUID, _ operation: (inout PlannerNote) -> Void) {
        guard !blocked, let i = notes.firstIndex(where: { $0.id == id }) else { return }
        var n = notes[i]
        operation(&n)
        if n == notes[i] { return }
        if n.text != notes[i].text || n.link != notes[i].link {
            n.edited = .now
            if let j = entries.firstIndex(where: { $0.noteID == id }) {
                archive.events[j].title = n.title
                archive.events[j].link = n.link
            }
        }
        archive.notes[i] = n
        changed()
    }
    func removeNote(_ id: UUID) {
        guard !blocked else { return }
        pin(id, false)
        if let link = linked(id) { removeEvent(link.id) }
        archive.notes.removeAll { $0.id == id }
        if selectedNote == id { selectedNote = notes.first?.id }
        changed()
    }
    func addReminder(title: String, date: Date, link: URL?) {
        save(PlannerEntry(title: title, date: date, link: link))
    }
    func schedule(_ id: UUID, for date: Date) {
        guard let note = note(id) else { return }
        var e = linked(id) ?? PlannerEntry(title: note.title, date: date, link: note.link, noteID: id)
        if e.date != date { e.reschedule() }
        e.date = date
        e.allDay = false
        if e.offsets.isEmpty { e.offsets = [0] }
        save(e)
    }
    func save(_ event: PlannerEntry) {
        guard !blocked else { return }
        var entry = event
        if let id = event.noteID {
            guard let current = note(id) else { return }
            entry.title = current.title
            entry.link = current.link
        }
        if let i = entries.firstIndex(where: { $0.id == entry.id || (entry.noteID != nil && entry.noteID == $0.noteID) }) {
            let old = entries[i]
            entry.id = old.id
            if entry.date != old.date || entry.cycle != old.cycle || entry.allDay != old.allDay {
                entry.reschedule()
                discardReminder(entry.id)
            } else {
                entry.delivered.formUnion(old.delivered)
            }
            archive.events[i] = entry
        } else { archive.events.append(entry) }
        changed()
    }
    func removeEvent(_ id: UUID) {
        guard !blocked else { return }
        archive.events.removeAll { $0.id == id }
        discardReminder(id)
        changed()
    }
    func onDay(_ day: Date) -> [PlannerEntry] {
        entries.filter { $0.occurrence(on: day) != nil }.sorted {
            if $0.allDay != $1.allDay { return $0.allDay }
            return ($0.occurrence(on: day) ?? day) < ($1.occurrence(on: day) ?? day)
        }
    }
    func toggle(_ id: UUID, on day: Date) {
        guard var entry = event(id), let date = entry.occurrence(on: day) else { return }
        let token = entry.key(date)
        if entry.isDone(date) { entry.finished.remove(token) }
        else {
            entry.finished.insert(token)
            entry.deferred = nil
            discardReminder(id)
        }
        save(entry)
    }
    func move(_ id: UUID, to day: Date) -> Bool {
        guard var e = event(id), e.cycle == .once else { return false }
        let c = Calendar.current
        guard let target = c.date(bySettingHour: c.component(.hour, from: e.date), minute: c.component(.minute, from: e.date), second: 0, of: day) else { return false }
        if c.isDate(target, inSameDayAs: e.date) { return true }
        e.date = target
        save(e)
        selectedDay = target
        return true
    }
    func checkReminders(now: Date = .now) {
        guard !blocked, !hidden else { return }
        for (i, old) in entries.enumerated() {
            var e = old
            let show = e.collect(now: now)
            if e != old { archive.events[i] = e; changed() }
            if show && !pending.contains(e.id) { pending.append(e.id) }
        }
        showNextReminder()
    }
    func openLink(_ link: URL) {
        guard ["https","http","codex","file"].contains(link.scheme?.lowercased() ?? ""),
              (!link.isFileURL || FileManager.default.fileExists(atPath: link.path)) else {
            message = "文件已移动或链接不可用，请重新关联。"
            return
        }
        if link.isFileURL && (["app","command","sh","scpt","pkg","workflow"].contains(link.pathExtension.lowercased()) ||
                                FileManager.default.isExecutableFile(atPath: link.path)) {
            NSWorkspace.shared.activateFileViewerSelecting([link])
        } else if !NSWorkspace.shared.open(link) { message = "未能打开，请检查文件或链接。" }
    }
}
