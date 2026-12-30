import AppKit
import SwiftUI

/// Notes and the calendar accept the same resource links, including local files
/// that may not be mounted until the user opens them.
enum PlannerLink {
    static func url(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let link = URL(string: text) else { return nil }
        if text == AntigravityApp.link.absoluteString { return AntigravityApp.link }
        if link.isFileURL { return link.path.hasPrefix("/") ? link : nil }
        let invalid = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        guard ["https", "http", "codex"].contains(link.scheme?.lowercased() ?? ""),
              let host = link.host, host.contains(where: { $0 != "." }),
              host.rangeOfCharacter(from: invalid) == nil else { return nil }
        return link
    }
}

struct PlannerNote: Identifiable, Codable, Equatable {
    var id = UUID()
    var text = ""
    var edited = Date()
    var favorite = false
    var pinned = false
    var frame: CGRect?
    var motif = 0
    var link: URL?
    // Derive labels without normalizing the text the user is editing.
    var contentLines: some Collection<String> {
        text.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
    var hasTitle: Bool { !contentLines.isEmpty }
    var title: String { contentLines.first.map { String($0.prefix(90)) } ?? "新备忘" }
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
    var deferred: Date? // Read snoozes written before build 18.
    var reminderFrom: Date?
    var notices: [PlannerNotice]?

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
        notices = nil
        reminderFrom = nil
        finished.removeAll()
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
    // The dashboard recreates the notes view on each tab switch. Search and
    // navigation belong to this window session, never to the on-disk archive.
    @Published var notesFilter = NotesFilter() {
        didSet { if notesFilter.active { previousSearch = nil } }
    }
    private(set) var previousSearch: (filter: NotesFilter, selection: UUID?)?
    @Published var selectedNote: UUID? {
        didSet {
            // Opening a specific note from the calendar, an alert or a sticky
            // takes priority over the current search, even when the tab is away.
            if notesFilter.active, let target = note(selectedNote) {
                revealNote(target, from: oldValue)
            }
        }
    }
    func revealNote(_ target: PlannerNote, from selection: UUID?) {
        guard notesFilter.active, !notesFilter.matches(target) else { return }
        previousSearch = (notesFilter, selection)
        notesFilter = NotesFilter()
    }
    func returnToSearch() {
        guard let previousSearch else { return }
        notesFilter = previousSearch.filter
        let rows = notesFilter.rows(in: notes)
        selectedNote = rows.first(where: { $0.id == previousSearch.selection })?.id ?? rows.first?.id
    }
    @Published var selectedDay = Date() { didSet { preferredMonthDay = nil } }
    private var preferredMonthDay: Int?

    /// A drag may be reversed. Preview its exact destination without moving
    /// the selection or changing the preferred day in a short month.
    func pageDestination(_ count: Int, calendar: Calendar = PlannerDates.calendar) -> Date {
        let unit: Calendar.Component = calendarMode == 0 ? .month : calendarMode == 1 ? .weekOfYear : .day
        guard let next = calendar.date(byAdding: unit, value: count, to: selectedDay) else { return selectedDay }
        guard unit == .month else { return next }
        let wanted = preferredMonthDay ?? calendar.component(.day, from: selectedDay)
        let length = calendar.range(of: .day, in: .month, for: next)?.count ?? wanted
        let delta = min(length, wanted) - calendar.component(.day, from: next)
        return calendar.date(byAdding: .day, value: delta, to: next) ?? next
    }

    func pageCalendar(_ count: Int, calendar: Calendar = PlannerDates.calendar) {
        let wanted = preferredMonthDay ?? calendar.component(.day, from: selectedDay)
        selectedDay = pageDestination(count, calendar: calendar)
        if calendarMode == 0 { preferredMonthDay = wanted }
    }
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
    var onCompletion: ((PlannerEntry, Date) -> Void)?
    var afterReminderCheck: ((Date, Bool) -> Void)?
    var onShowNotes: (() -> Void)?
    var panels: [UUID: PlannerPinPanel] = [:]
    // At most one empty sticky. Window moves, styling and uncommitted IME
    // input must never create a row, touch the archive or change selection.
    @Published var pinDraft: PlannerNote?
    var reminder: NSPanel?
    private var lastPass: Date?
    private var observers: [NSObjectProtocol] = []
    private var suspended = Set<Notification.Name>()
    private var restored = Set<PlannerNotice>()
    private(set) var reminderDay = Date.distantPast
    private(set) var pending: [PlannerNotice] = []
    var mayPresent: Bool { !hidden && suspended.isEmpty && !blocked }
    // Preview and interaction checks use the real panel in an isolated window.
    var testingPanel = false
    var hidden = false
    var notes: [PlannerNote] { archive.notes }
    var entries: [PlannerEntry] { archive.events }

    // While a user replaces all the text, the empty string belongs to the
    // editor only. Keep the last real version on disk and in the calendar.
    private struct PendingClear {
        var whitespace: String
        weak var window: NSWindow?
    }
    @Published private var cleared: [UUID: PendingClear] = [:]
    private struct RemovedNote {
        let item: PlannerNote
        let index: Int
        let event: PlannerEntry?
    }
    @Published private var removed: [RemovedNote] = []
    var lastRemovedNote: PlannerNote? { removed.last?.item }
    func canUndoRemoval(ofEvent id: UUID) -> Bool {
        removed.contains { $0.event?.id == id && $0.event?.task == true }
    }
    private let preferences: UserDefaults
    @Published var notesSpellCheck: Bool {
        didSet { preferences.set(notesSpellCheck, forKey: "notes.spellCheck") }
    }
    @Published var askBeforeDeletingNotes: Bool {
        didSet { preferences.set(!askBeforeDeletingNotes, forKey: "notes.skipDeleteConfirmation") }
    }
    private(set) var noteAlert: NSAlert?
    private var confirming: UUID?

    func pendingText(_ id: UUID) -> String? { cleared[id]?.whitespace }

    func pendingClear(_ id: UUID, belongsTo window: NSWindow) -> Bool {
        cleared[id]?.window === window
    }

    func stageBlank(_ id: UUID, whitespace: String, restore: String, in window: NSWindow?) {
        guard !blocked, let item = note(id), item.hasTitle, item.link == nil else { return }
        // After repeated Backspaces, keep the pre-erase title in the
        // confirmation, linked calendar and on disk, not the last letter.
        if cleared[id] == nil && restore != item.text && restore.hasPrefix(item.text) {
            update(id) { $0.text = restore }
        }
        cleared[id] = PendingClear(whitespace: whitespace, window: window)
    }

    func resumeWriting(_ id: UUID) {
        if cleared[id] != nil { cleared[id] = nil }
    }

    @discardableResult
    func requestClearIfNeeded(_ id: UUID) -> Bool {
        guard let empty = cleared[id] else { return false }
        requestNoteDeletion(id, in: empty.window, afterClearing: true)
        return true
    }

    func requestClearOnClose(_ window: NSWindow) -> Bool {
        guard let id = cleared.first(where: { $0.value.window === window })?.key else { return false }
        requestNoteDeletion(id, in: window, afterClearing: true, closeAfterDeleting: true)
        return confirming == id
    }

    func requestNoteDeletion(_ id: UUID, in window: NSWindow?, afterClearing: Bool = false,
                             closeAfterDeleting: Bool = false) {
        guard !blocked, let item = note(id) else { return }
        guard confirming == nil else {
            if confirming != id { resumeWriting(id) }
            return
        }
        guard askBeforeDeletingNotes else {
            deleteWithUndo(id)
            return
        }
        guard let window, window.isVisible, window.attachedSheet == nil else {
            resumeWriting(id)
            return
        }
        let alert = NSAlert()
        let preview = String(item.title.prefix(28))
        alert.messageText = afterClearing ? "内容已清空，要删除这条备忘吗？" : "删除这条备忘？"
        var detail = "「\(preview)」将被删除。"
        if item.pinned { detail += "桌面便签会一并收回。" }
        if linked(id) != nil { detail += "关联日程和提醒也会删除。" }
        if item.link != nil { detail += "原始附件会保留。" }
        if afterClearing { detail += "取消可恢复文字。" }
        alert.informativeText = detail
        alert.alertStyle = .informational
        let cancel = alert.addButton(withTitle: "取消")
        cancel.keyEquivalent = "\u{1b}"
        let delete = alert.addButton(withTitle: "删除")
        delete.hasDestructiveAction = true
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "删除或清空备忘时不再提醒"
        if testingPanel {
            alert.window.alphaValue = 0
            alert.window.ignoresMouseEvents = true
        }
        confirming = id
        noteAlert = alert
        alert.beginSheetModal(for: window) { [weak self, weak alert, weak window] result in
            guard let self else { return }
            self.confirming = nil
            self.noteAlert = nil
            // Another editor (the pinned copy, for instance) may have
            // replaced the text while this sheet was open.
            guard result == .alertSecondButtonReturn,
                  let current = self.note(id), current.text == item.text, current.link == item.link,
                  !afterClearing || self.cleared[id] != nil else {
                self.resumeWriting(id)
                return
            }
            if alert?.suppressionButton?.state == .on { self.askBeforeDeletingNotes = false }
            self.deleteWithUndo(id)
            if closeAfterDeleting {
                // AppKit still owns the close button inside the sheet callback.
                DispatchQueue.main.async { [weak window] in window?.performClose(nil) }
            }
        }
    }

    private func deleteWithUndo(_ id: UUID) {
        guard let item = note(id), let index = notes.firstIndex(where: { $0.id == id }) else { return }
        removed.append(RemovedNote(item: item, index: index, event: linked(id)))
        if removed.count > 10 { removed.removeFirst() }
        let rows = notesFilter.rows(in: notes)
        let neighbors = rows.filter { $0.id != id }
        let old = rows.firstIndex { $0.id == id } ?? 0
        let changeSelection = selectedNote == id
        removeNote(id)
        if changeSelection { selectedNote = neighbors.indices.contains(old) ? neighbors[old].id : neighbors.last?.id }
        flush()
    }

    func undoNoteRemoval() {
        guard !blocked, let undo = removed.last, note(undo.item.id) == nil else { return }
        removed.removeLast()
        archive.notes.insert(undo.item, at: min(undo.index, notes.count))
        if let event = undo.event, self.event(event.id) == nil {
            archive.events.append(event)
            refreshCards(at: .now, force: true)
        }
        selectedNote = undo.item.id
        if undo.item.pinned { showPin(undo.item.id, focus: false) }
        changed()
        flush()
    }


    init(directory: URL, preferences: UserDefaults = .standard) {
        self.preferences = preferences
        notesSpellCheck = preferences.bool(forKey: "notes.spellCheck")
        askBeforeDeletingNotes = !preferences.bool(forKey: "notes.skipDeleteConfirmation")
        url = directory.appendingPathComponent("planner-v1.json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: url.path) {
                var saved = try JSONDecoder().decode(PlannerArchive.self, from: Data(contentsOf: url))
                guard saved.version == 1,
                      Set(saved.notes.map(\.id)).count == saved.notes.count,
                      Set(saved.events.map(\.id)).count == saved.events.count else { throw CocoaError(.fileReadCorruptFile) }
                // A previous version used the placeholder when the first line
                // was whitespace. Repair only these linked labels in memory.
                let byID = Dictionary(uniqueKeysWithValues: saved.notes.map { ($0.id, $0) })
                for i in saved.events.indices where saved.events[i].title == "新备忘" {
                    if let id = saved.events[i].noteID, let source = byID[id] {
                        saved.events[i].title = source.title
                    }
                }
                archive = saved
                restored = Set(saved.events.flatMap { ($0.notices ?? []).filter { $0.snooze == nil } })
            }
        } catch {
            blocked = true
            storageError = "暂时无法读取本地记录，已保留原文件。\(url.path)"
        }
        selectedNote = notes.sorted { $0.edited > $1.edited }.first?.id
    }
    deinit {
        timer?.invalidate()
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }

    func restorePins() {
        guard !blocked else { return }
        for item in notes where item.pinned { showPin(item.id, focus: false) }
        if observers.isEmpty {
            let nc = NSWorkspace.shared.notificationCenter
            for (sleep, wake) in Self.transitions {
                for name in [sleep, wake] {
                    observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] event in
                        MainActor.assumeIsolated { self?.workspaceChanged(event.name) }
                    })
                }
            }
        }
        startTimer()
        checkReminders(resuming: true)
    }

    private static let transitions = [
        (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification),
        (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification),
        (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification)
    ]

    func workspaceChanged(_ name: Notification.Name, now: Date = .now) {
        guard let pair = Self.transitions.first(where: { $0.0 == name || $0.1 == name }) else { return }
        if name == pair.0 {
            suspended.insert(name)
            timer?.invalidate()
            timer = nil
            reminder?.orderOut(nil)
            flush()
        } else {
            suspended.remove(pair.0)
            guard suspended.isEmpty else { return }
            if !observers.isEmpty { startTimer() }
            checkReminders(now: now, resuming: true)
        }
    }
    private func startTimer() {
        guard timer == nil, suspended.isEmpty else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkReminders() }
        }
        timer?.tolerance = 1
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
        _ = write(archive)
    }

    // Save the body and the new pin state together. A failed write must
    // leave the previous pin visible, editable and eligible for retry.
    func saveClosedPin(_ id: UUID, frame: CGRect) -> Bool {
        guard !blocked else { return false }
        if pinDraft?.id == id { return true }
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return false }
        var snapshot = archive
        snapshot.notes[i].pinned = false
        snapshot.notes[i].frame = frame
        guard write(snapshot) else { return false }
        archive = snapshot
        return true
    }

    private func write(_ snapshot: PlannerArchive) -> Bool {
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: url, options: [.atomic])
            dirty = false
            if storageError != nil { storageError = nil }
            return true
        } catch {
            // A close can fail even after the body was already autosaved.
            // Retrying should still write the current, open note.
            dirty = true
            storageError = "本地保存失败，请检查剩余空间或目录权限。\(error.localizedDescription)"
            return false
        }
    }
    func note(_ id: UUID?) -> PlannerNote? { notes.first { $0.id == id } }
    func event(_ id: UUID?) -> PlannerEntry? { entries.first { $0.id == id } }
    func linked(_ note: UUID) -> PlannerEntry? { entries.first { $0.noteID == note } }
    func quickNote(_ seed: PlannerNote? = nil) {
        guard !blocked else { return }
        var draft = pinDraft ?? seed ?? PlannerNote()
        if let seed {
            draft.motif = seed.motif
            draft.favorite = seed.favorite
        }
        draft.pinned = true
        if draft != pinDraft { pinDraft = draft }
        showPin(draft.id, focus: true)
    }
    @discardableResult
    func newNote(_ item: PlannerNote = PlannerNote()) -> UUID {
        guard !blocked, note(item.id) == nil else { return item.id }
        var entry = item
        if let draft = pinDraft, item.id == draft.id {
            // Content may first be typed on the main page while its blank
            // sticky is already open. Preserve that window in either case.
            entry.pinned = true
            entry.frame = draft.frame
            if !entry.hasTitle && entry.link == nil {
                pinDraft = entry
                return item.id
            }
        }
        archive.notes.insert(entry, at: 0)
        if item.id == pinDraft?.id { pinDraft = nil }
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
            resumeWriting(id)
            n.edited = .now
            if let j = entries.firstIndex(where: { $0.noteID == id }) {
                archive.events[j].title = n.title
                archive.events[j].link = n.link
            }
        }
        archive.notes[i] = n
        changed()
        if !pending.isEmpty && linked(id) != nil { renderReminders() }
    }
    func removeNote(_ id: UUID) {
        guard !blocked else { return }
        resumeWriting(id)
        pin(id, false)
        if let link = linked(id) { removeEvent(link.id) }
        archive.notes.removeAll { $0.id == id }
        if selectedNote == id { selectedNote = notesFilter.rows(in: notes).first?.id }
        changed()
    }
    func addReminder(title: String, date: Date, link: URL?, offsets: Set<Int> = [0]) {
        save(PlannerEntry(title: title, date: date, link: link, offsets: offsets))
    }
    func schedule(_ id: UUID, for date: Date, offsets: Set<Int>? = nil, allDay: Bool? = nil, now: Date = .now) {
        guard let note = note(id) else { return }
        var e = linked(id) ?? PlannerEntry(title: note.title, date: date, link: note.link, noteID: id)
        e.date = date
        if let allDay { e.allDay = allDay }
        // nil keeps the calendar's selection, an empty set explicitly mutes it.
        if let offsets { e.offsets = offsets }
        save(e, now: now)
    }
    func save(_ event: PlannerEntry, now: Date = .now) {
        guard !blocked else { return }
        var entry = event
        if let id = event.noteID {
            // Keep existing links editable, but never turn a blank sticky or
            // an attachment without a title into a new calendar entry.
            guard let current = note(id), current.hasTitle || linked(id) != nil else { return }
            entry.title = current.title
            entry.link = current.link
        }
        if let i = entries.firstIndex(where: { $0.id == entry.id || (entry.noteID != nil && entry.noteID == $0.noteID) }) {
            let old = entries[i]
            entry.id = old.id
            if entry.date != old.date || entry.cycle != old.cycle || entry.allDay != old.allDay {
                entry.reschedule()
                // Completion belongs to a local day. Moving only the time of
                // an existing series must not erase its checked-off days.
                if entry.cycle == old.cycle, Calendar.current.isDate(entry.firstOccurrence(), inSameDayAs: old.firstOccurrence()) {
                    if entry.cycle == .once { entry.finished = old.finished }
                    else {
                        let updated = entry
                        entry.finished = Set(old.finished.compactMap { key -> String? in
                            guard let seconds = Int(key),
                                  let time = updated.occurrence(on: Date(timeIntervalSince1970: Double(seconds))) else { return nil }
                            return updated.key(time)
                        })
                    }
                }
                entry.reminderFrom = now
            } else {
                // The editor may have been open during an alert. Never reinstate
                // a stale copy of its delivery, snooze or completion state.
                entry.delivered = old.delivered
                entry.finished = old.finished
                entry.reminderFrom = old.reminderFrom
                entry.deferred = old.deferred
                entry.notices = old.notices
                if entry.offsets != old.offsets {
                    entry.reminderFrom = now
                    entry.notices?.removeAll { notice in
                        entry.offsets.isEmpty || (notice.offset.map { !entry.offsets.contains($0) } ?? false)
                    }
                    if entry.offsets.isEmpty { entry.deferred = nil }
                }
            }
            archive.events[i] = entry
        } else {
            entry.reminderFrom = now
            archive.events.append(entry)
        }
        changed()
        refreshCards(at: now, force: !pending.isEmpty)
    }
    func removeEvent(_ id: UUID) {
        guard !blocked else { return }
        archive.events.removeAll { $0.id == id }
        changed()
        refreshCards(at: .now)
    }
    func onDay(_ day: Date) -> [PlannerEntry] {
        entries.filter { $0.occurrence(on: day) != nil }.sorted {
            if $0.allDay != $1.allDay { return $0.allDay }
            return ($0.occurrence(on: day) ?? day) < ($1.occurrence(on: day) ?? day)
        }
    }
    func toggle(_ id: UUID, on day: Date, now: Date = .now) {
        guard !blocked, let i = entries.firstIndex(where: { $0.id == id }),
              let date = entries[i].occurrence(on: day) else { return }
        if entries[i].isDone(date) { archive.events[i].reopen(date, now: now) }
        else {
            let token = entries[i].key(date)
            archive.events[i].finished.insert(token)
            archive.events[i].notices?.removeAll { $0.occurrence == date }
            if entries[i].cycle == .once { archive.events[i].deferred = nil }
        }
        changed()
        refreshCards(at: now)
        onCompletion?(entries[i], date)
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
    func checkReminders(now: Date = .now, resuming: Bool = false) {
        guard mayPresent else { return }
        var announce = false
        for (i, old) in entries.enumerated() where !old.offsets.isEmpty {
            var entry = old
            if entry.collect(now: now, since: lastPass, resuming: resuming) { announce = true }
            if entry != old {
                archive.events[i] = entry
                dirty = true
            }
        }
        lastPass = now
        // Save the receipt and the pending card atomically, before showing it.
        if dirty { flush() }
        refreshCards(at: now, announce: announce)
        afterReminderCheck?(now, resuming)
    }

    private func refreshCards(at now: Date, force: Bool = false, announce: Bool = false) {
        let cards = entries.flatMap { $0.notices ?? [] }.filter { $0.snooze == nil }.sorted {
            if $0.trigger != $1.trigger { return $0.trigger > $1.trigger }
            if $0.occurrence != $1.occurrence { return $0.occurrence < $1.occurrence }
            return $0.event.uuidString < $1.event.uuidString
        }
        let day = Calendar.current.startOfDay(for: now)
        let redraw = force || cards != pending || day != reminderDay || (reminder == nil && !cards.isEmpty)
        pending = cards
        reminderDay = day
        if redraw || (mayPresent && reminder?.isVisible == false) { renderReminders(announce: announce) }
    }

    func isRestored(_ item: PlannerNotice) -> Bool { restored.contains(item) }

    func respond(to items: [PlannerNotice], minutes: Int? = nil, now: Date = .now) {
        guard !blocked, !items.isEmpty else { return }
        let current = Set(items)
        for i in archive.events.indices {
            guard var notices = entries[i].notices else { continue }
            // Ignore callbacks from a replaced card. This includes “all” if
            // another occurrence arrives while the click is in flight.
            let matching = notices.indices.filter { current.contains(notices[$0]) }
            for j in matching.reversed() {
                restored.remove(notices[j])
                if let minutes {
                    notices[j].snooze = now.addingTimeInterval(Double(minutes) * 60)
                } else { notices.remove(at: j) }
            }
            if !matching.isEmpty {
                archive.events[i].notices = notices.isEmpty ? nil : notices
                dirty = true
            }
        }
        flush()
        refreshCards(at: now)
    }

    func openCalendar(_ item: PlannerNotice) {
        selectedDay = item.occurrence
        respond(to: [item])
        onShowCalendar?()
    }
    func openLink(_ link: URL) {
        if link.absoluteString == AntigravityApp.link.absoluteString {
            AntigravityApp.open { [weak self] in self?.message = "无法打开 Antigravity，请确认应用已安装。" }
            return
        }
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
