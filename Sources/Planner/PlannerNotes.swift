import AppKit
import SwiftUI

struct PlannerStatus: View {
    @ObservedObject var store: PlannerStore
    var body: some View {
        if let text = store.storageError ?? store.message {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(text).font(.callout).textSelection(.enabled)
                Spacer()
                if store.storageError == nil {
                    Button("关闭") { store.message = nil }
                } else if !store.blocked {
                    Button("重试") { store.flush() }
                }
            }.padding(8).background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

enum NotesScope: String, CaseIterable { case all = "全部", favorites = "收藏", pinned = "已固定" }

private extension URL {
    var noteLabel: String {
        if self == AntigravityApp.link { return "Antigravity" }
        return isFileURL ? lastPathComponent : absoluteString.removingPercentEncoding ?? absoluteString
    }
}

private extension PlannerEntry {
    // A completed occurrence must not silence the rest of a recurring series.
    var finishedOnce: Bool { cycle == .once && isDone(date) }
    var reminderSymbol: String {
        if finishedOnce { return "checkmark.circle.fill" }
        return offsets.isEmpty ? "bell" : "bell.fill"
    }
    var reminderHint: String {
        if finishedOnce { return "已完成，不再提醒" }
        return offsets.isEmpty ? "已关联日历，不提醒" : "已设置提醒"
    }
}

struct NotesFilter: Equatable {
    var query = ""
    var scope: NotesScope = .all
    var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var active: Bool { scope != .all || !term.isEmpty }

    func matches(_ note: PlannerNote) -> Bool {
        if scope == .favorites && !note.favorite || scope == .pinned && !note.pinned { return false }
        guard !term.isEmpty else { return true }
        return note.text.localizedCaseInsensitiveContains(term) ||
            note.link?.noteLabel.localizedCaseInsensitiveContains(term) == true ||
            note.link?.absoluteString.localizedCaseInsensitiveContains(term) == true
    }

    func rows(in notes: [PlannerNote]) -> [PlannerNote] {
        notes.filter(matches).sorted { a, b in
            if a.favorite != b.favorite { return a.favorite }
            return a.edited > b.edited
        }
    }

    // Show a fragment around a match in the body or the link, including when
    // all search hits have the same first line.
    func preview(_ note: PlannerNote) -> String? {
        let link = note.link?.noteLabel
        if !term.isEmpty && !note.title.localizedCaseInsensitiveContains(term) {
            for source in [note.text, link ?? ""] {
                if let hit = source.range(of: term, options: [.caseInsensitive, .diacriticInsensitive], locale: .current) {
                    let start = source.index(hit.lowerBound, offsetBy: -5, limitedBy: source.startIndex) ?? source.startIndex
                    let prefix = start == source.startIndex ? "" : "…"
                    return prefix + source[start...].prefix(90).replacingOccurrences(of: "\n", with: " ")
                }
            }
        }
        if let next = note.contentLines.dropFirst().first {
            return String(next.prefix(90))
        }
        return link
    }
}

private struct PaperAnchor: NSViewRepresentable {
    let reference: PaperWindow
    var finish: (() -> Void)? = nil
    func makeNSView(context: Context) -> KeyView {
        let view = KeyView()
        reference.anchor = view
        return view
    }
    func updateNSView(_ view: KeyView, context: Context) { view.finish = finish }

    @MainActor final class KeyView: NSView {
        var finish: (() -> Void)?
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                let consumed = MainActor.assumeIsolated {
                    guard let self, let finish = self.finish, let window = self.window, e.window === window,
                          !self.isHiddenOrHasHiddenAncestor, window.attachedSheet == nil else { return false }
                    let flags = e.modifierFlags.intersection([.command, .control, .option, .shift])
                    let submit = [36, 76].contains(e.keyCode) && flags == .command
                    guard submit || (e.keyCode == 53 && flags.isEmpty) else { return false }
                    let pin = submit ? window as? PlannerPinPanel : nil
                    if let editor = window.firstResponder as? NSTextView {
                        guard !editor.isFieldEditor else { return false }
                        // Keep the IME candidate intact. Esc belongs to the IME
                        // while composing, and the sticky must not be closed.
                        if editor.hasMarkedText() { return pin != nil }
                    } else if pin == nil { return false }
                    if !e.isARepeat {
                        if let pin { pin.saveAndClose() } else { finish() }
                    }
                    return true
                }
                return consumed ? nil : e
            }
        }
    }
}

@MainActor
struct PlannerNotesView: View {
    @ObservedObject var store: PlannerStore
    private var filter: NotesFilter { store.notesFilter }
    // Keep every blank page out of the archive. Reuse its UUID on first
    // input so the native text view, selection and marked text stay in place.
    @State private var blank = PlannerNote()
    @StateObject private var parent = PaperWindow()
    @State private var focusNew: UUID?
    @State private var beforeDraft: UUID?
    @FocusState private var searching: Bool

    private func create(floating: Bool) {
        searching = false
        if floating {
            store.quickNote()
        } else {
            // ⌘N and the toolbar open a local draft. Cancelling it leaves
            // the current results alone, even when the library is not empty.
            if let current = store.selectedNote { beforeDraft = current }
            store.selectedNote = nil
            focusNew = blank.id
        }
    }

    private var searchBar: some View {
        HStack(spacing: 7) {
            Button {
                searching = true
            } label: {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            }.buttonStyle(.plain).keyboardShortcut("f", modifiers: .command)
                .accessibilityLabel("搜索备忘").help("搜索备忘（⌘F）")
            TextField("搜索内容或链接", text: $store.notesFilter.query).textFieldStyle(.plain)
                .focused($searching)
                .onSubmit {
                    if let id = store.selectedNote {
                        searching = false
                        focusNew = id
                    }
                }
                .onExitCommand {
                    if filter.query.isEmpty { searching = false } else { store.notesFilter.query = "" }
                }
                .onChange(of: searching) { _, value in if value { focusNew = nil } }
            if !filter.query.isEmpty {
                Button { store.notesFilter.query = ""; searching = true } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("清空搜索")
            }
        }
        .padding(9).background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(PlannerTheme.red.opacity(searching ? 0.65 : 0), lineWidth: 1))
    }

    private func row(_ note: PlannerNote, selected: Bool) -> some View {
        let style = PaperStyle(note.motif)
        return Button {
            store.selectedNote = note.id
            searching = false
            focusNew = nil
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    PlannerPinSymbol(type: style.index, size: 18)
                        .accessibilityLabel(style.name).help(style.name)
                    Text(note.title).fontWeight(.semibold).lineLimit(1)
                    Spacer(minLength: 0)
                    if note.favorite { Image(systemName: "bookmark.fill").foregroundStyle(style.accent).font(.caption) }
                }
                if let excerpt = filter.preview(note) {
                    Text(excerpt).font(.callout).lineLimit(1).foregroundStyle(.secondary)
                }
                HStack {
                    Text(note.edited, format: .dateTime.month().day().hour().minute().locale(Locale(identifier: "zh_CN")))
                        .lineLimit(1)
                    Spacer(minLength: 3)
                    if note.pinned { Image(systemName: "pin.fill").help("已固定").accessibilityLabel("已固定") }
                    if note.link != nil { Image(systemName: "paperclip") }
                    if let event = store.linked(note.id) {
                        Image(systemName: event.reminderSymbol)
                            .foregroundStyle(event.finishedOnce ? Color.green : Color.secondary)
                            .accessibilityLabel(event.reminderHint).help(event.reminderHint)
                    }
                }.font(.caption).foregroundStyle(.secondary)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? style.accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button(note.favorite ? "取消收藏" : "收藏", systemImage: note.favorite ? "bookmark.slash" : "bookmark") { store.update(note.id) { $0.favorite.toggle() } }
            Button(note.pinned ? "从桌面收回" : "钉到桌面", systemImage: note.pinned ? "pin.slash" : "pin") { store.pin(note.id, !note.pinned) }
            if let entry = store.linked(note.id), let show = store.onShowCalendar {
                Button("在日历中查看", systemImage: "calendar") {
                    store.selectedDay = entry.selection(afterEditing: entry, from: store.selectedDay)
                    show()
                }
            }
            Divider()
            Button("删除备忘…", systemImage: "trash", role: .destructive) { store.requestNoteDeletion(note.id, in: parent.window) }
        }
    }

    // Handle only the empty background. A gesture on the list itself would
    // also fire for a row click and interfere with scrolling and menus.
    private var sidebarSpace: some View {
        Button {
            searching = false
            focusNew = nil
            beforeDraft = nil
            blank = PlannerNote()
            store.selectedNote = nil
        } label: {
            Color.clear.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("收起当前备忘")
    }

    private func sidebar(_ rows: [PlannerNote], selected: UUID?) -> some View {
        let ids = rows.map(\.id)
        return VStack(spacing: 10) {
            searchBar
            Picker("显示备忘", selection: $store.notesFilter.scope) {
                ForEach(NotesScope.allCases, id: \.self) { scope in Text(scope.rawValue).tag(scope) }
            }.pickerStyle(.segmented).labelsHidden()
            ScrollViewReader { reader in
                GeometryReader { bounds in
                    ScrollView {
                        LazyVStack(spacing: 5) {
                            ForEach(rows) { note in row(note, selected: selected == note.id).id(note.id) }
                            if rows.isEmpty {
                                VStack(spacing: 10) {
                                    Image(systemName: filter.active ? "magnifyingglass" : "book.closed")
                                        .font(.system(size: 23))
                                    if !filter.active {
                                        Text("还没有备忘")
                                    } else {
                                        Text(!filter.term.isEmpty ? "没有匹配的备忘" : (filter.scope == .favorites ? "还没有收藏" : "桌面上还没有便签"))
                                        Button("查看全部备忘") { store.notesFilter = NotesFilter() }.buttonStyle(.link)
                                    }
                                }.foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 42)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: bounds.size.height, alignment: .top)
                        .background(sidebarSpace.accessibilityHidden(true))
                    }
                }
                .onChange(of: selected, initial: true) { _, value in
                    if let value { reader.scrollTo(value) }
                }
                .onChange(of: ids) { previous, current in
                    guard let selected else { return }
                    if previous.firstIndex(of: selected) != current.firstIndex(of: selected) {
                        reader.scrollTo(selected)
                    }
                }
            }
            // A fixed strip stays reachable even with a long, scrolled list.
            sidebarSpace.frame(height: 22)
        }.frame(width: 192)
        .background {
            sidebarSpace.padding(.leading, -24).padding(.bottom, -24).padding(.trailing, -8)
                .accessibilityHidden(true)
        }
    }

    var body: some View {
        let rows = filter.rows(in: store.notes)
        let ids = rows.map(\.id)
        let selected = rows.first(where: { $0.id == store.selectedNote })
        let page = selected ?? blank
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Text("备忘录").font(.title.bold())
                Text("\(rows.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                if store.previousSearch != nil {
                    Button("返回筛选", systemImage: "arrow.uturn.backward") {
                        searching = false
                        focusNew = nil
                        store.returnToSearch()
                    }.buttonStyle(.link).font(.callout)
                }
                if store.lastRemovedNote != nil {
                    Button { store.undoNoteRemoval() } label: {
                        Image(systemName: "arrow.uturn.backward.circle")
                    }.buttonStyle(.plain).help("撤销删除备忘（⌥⌘Z）")
                        .accessibilityLabel("撤销删除备忘")
                        .keyboardShortcut("z", modifiers: [.option, .command])
                }
                Spacer()
                Button { create(floating: true) } label: { Label("新建便签", systemImage: "pin") }
                    .help("新建一张桌面便签")
                Button { create(floating: false) } label: { Label("新建备忘", systemImage: "square.and.pencil") }
                    .buttonStyle(.borderedProminent).tint(PlannerTheme.red)
                    .keyboardShortcut("n", modifiers: [.command])
            }.controlSize(.large).disabled(store.blocked)
            PlannerStatus(store: store)
            HStack(spacing: 16) {
                sidebar(rows, selected: selected?.id)
                PlannerPaper(store: store, id: page.id, floating: false, autoFocus: focusNew == page.id,
                             draft: selected == nil ? $blank : nil,
                             remove: selected == nil ? nil : { store.requestNoteDeletion(page.id, in: parent.window) },
                             leaveDraft: {
                                 let prior = beforeDraft
                                 focusNew = nil
                                 beforeDraft = nil
                                 blank = PlannerNote()
                                 if let prior, ids.contains(prior) { store.selectedNote = prior }
                             },
                             willEdit: { edited in
                    // Keep the editor and caret if a draft or an edit no longer
                    // matches the search. Changing a bookmark or pin still
                    // selects the next result in its scope.
                    if selected == nil {
                        store.revealNote(edited, from: beforeDraft)
                    } else if !filter.term.isEmpty && !NotesFilter(query: filter.query).matches(edited) {
                        store.revealNote(edited, from: edited.id)
                    }
                }).id(page.id)
            }.disabled(store.blocked)
        }.padding(24)
        .onChange(of: filter) { _, _ in
            // Only a new search or scope picks the first hit automatically.
            // An explicit deselection survives re-rendering and page changes.
            if selected == nil { store.selectedNote = rows.first?.id }
        }
        .onChange(of: ids) { old, new in
            if let selection = store.selectedNote, old.contains(selection), !new.contains(selection) {
                store.selectedNote = new.first
            }
        }
        .onChange(of: store.selectedNote) { _, new in
            if new != nil {
                beforeDraft = nil
                blank = PlannerNote()
            }
        }
        .background(PaperAnchor(reference: parent))
    }
}

@MainActor
struct NoteReminderEditor: View {
    @ObservedObject var store: PlannerStore
    let id: UUID
    let close: () -> Void
    @State private var selected: Date
    @State private var editedOffsets: Set<Int>?
    @State private var rememberedOffsets: Set<Int> = [0]
    @State private var clock = Date.now
    @State private var timed = false
    @State private var valid = true
    @State private var confirmRemove = false
    private var linked: PlannerEntry? { store.linked(id) }
    private var needsTitle: Bool { linked == nil && store.note(id)?.hasTitle != true }

    init(store: PlannerStore, id: UUID, close: @escaping () -> Void) {
        self.store = store
        self.id = id
        self.close = close
        _selected = State(initialValue: store.linked(id)?.date ?? Date().addingTimeInterval(1800))
    }

    // No local edit yet: follow changes from the calendar or another note window.
    private var offsets: Set<Int> { editedOffsets ?? linked?.offsets ?? [0] }
    private var notify: Bool { !offsets.isEmpty }
    private func selectOffsets(_ next: Set<Int>) {
        if next.isEmpty && notify { rememberedOffsets = offsets }
        editedOffsets = next
    }
    private var allDay: Bool { linked?.allDay == true && !timed }
    private var appointment: Date {
        // An unchanged minute can represent a stored timestamp with seconds.
        // Preserve that exact occurrence and its completion/delivery history.
        let c = PlannerDates.calendar
        if let old = linked?.date, c.isDate(selected, equalTo: old, toGranularity: .minute) { return old }
        return c.dateInterval(of: .minute, for: selected)?.start ?? selected
    }
    private var draft: PlannerEntry {
        var event = linked ?? PlannerEntry(title: "", date: appointment, noteID: id)
        event.date = appointment
        event.allDay = allDay
        if !completed { event.offsets = offsets }
        return event
    }
    private var completed: Bool {
        guard let event = linked, event.finishedOnce else { return false }
        return Calendar.current.isDate(event.firstOccurrence(), inSameDayAs: appointment)
    }
    private var plan: CalendarDraft {
        CalendarDraft(draft, original: linked, now: clock)
    }
    private var pastAlert: Bool { notify && !completed && plan.entry.offsets.isEmpty }
    private var canSave: Bool { (valid || allDay) && !pastAlert && !needsTitle && !store.blocked }
    private func save() {
        guard canSave else { return }
        let old = linked
        let now = Date.now
        let fresh = CalendarDraft(draft, original: old, now: now)
        // A reminder may just have expired while the popover was open.
        guard fresh.entry.offsets == plan.entry.offsets else { clock = now; return }
        store.schedule(id, for: fresh.entry.date, offsets: completed ? nil : fresh.entry.offsets,
                       allDay: allDay, now: now)
        store.selectedDay = store.linked(id)?.selection(afterEditing: old, from: store.selectedDay) ?? selected
        close()
    }

    var body: some View {
        let plan = self.plan
        VStack(spacing: 7) {
            HStack {
                Label(linked == nil ? "关联日历" : "编辑日程", systemImage: "calendar").font(.headline)
                Spacer()
                if let event = linked, let show = store.onShowCalendar {
                    Button("在日历中查看") {
                        store.selectedDay = event.selection(afterEditing: event, from: store.selectedDay)
                        close()
                        show()
                    }.buttonStyle(.link)
                }
            }
            if needsTitle {
                Text("请先在备忘中写下标题。").font(.callout).foregroundStyle(PlannerTheme.red)
            }
            PlannerDateChooser(selection: $selected, compact: true)
            Divider()
            if linked?.allDay == true {
                Toggle("全天", isOn: Binding(get: { allDay }, set: { timed = !$0 }))
                    .toggleStyle(.switch).controlSize(.small)
            }
            if !allDay { PlannerTimeChooser(selection: $selected, valid: $valid) }
            HStack {
                if completed, let event = linked {
                    Label { Text(event.reminderHint) } icon: {
                        Image(systemName: event.reminderSymbol).foregroundStyle(.green)
                    }
                    Spacer()
                } else {
                    Label(notify ? "提前提醒" : "不提醒", systemImage: notify ? "bell.fill" : "bell")
                        .foregroundStyle(notify ? PlannerTheme.red : .secondary)
                    Text(allDay ? "按 09:00 计算" : offsets.count > 1 ? "已选 \(offsets.count) 项" : "可多选")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    PlannerCustomReminderButton(selection: Binding(get: { offsets }, set: { selectOffsets($0) })) {
                        plan.elapsed($0, at: clock)
                    }
                    Toggle("启用提醒", isOn: Binding(get: { notify }, set: { selectOffsets($0 ? rememberedOffsets : []) }))
                        .toggleStyle(.switch).controlSize(.small).labelsHidden()
                        .accessibilityIdentifier("note.reminder.enabled")
                }
            }.frame(height: 24)
            if !completed {
                PlannerReminderChoices(selection: Binding(get: { offsets }, set: { selectOffsets($0) })) {
                    plan.elapsed($0, at: clock)
                }
            }
            if (valid || allDay) && pastAlert {
                Text("提醒时间已过，请改选时间或关闭提醒。").font(.caption).foregroundStyle(.orange)
            } else if !completed && !plan.expired.isEmpty && !plan.preservesSchedule && draft.cycle == .once {
                Text("划线的提醒时间已过，只保存其余提醒。").font(.caption).foregroundStyle(.secondary)
            } else if !completed, linked?.finishedOnce == true {
                Text("改期后，这项日程将恢复为未完成。").font(.caption).foregroundStyle(.secondary)
            } else if let existing = linked, existing.cycle != .once {
                if !Calendar.current.isDate(selected, inSameDayAs: draft.firstOccurrence()) {
                    Text("从 \(PlannerDates.heading(draft.firstOccurrence())) 起，按工作日重复。").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("上方日期为起始日，修改会应用到整个系列。").font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                if let event = linked {
                    Button("移除…", role: .destructive) { confirmRemove = true }
                        .confirmationDialog("移除关联日程和提醒？", isPresented: $confirmRemove, titleVisibility: .visible) {
                            Button(event.cycle == .once ? "移除日程" : "移除整个系列", role: .destructive) {
                                store.removeEvent(event.id)
                                close()
                            }
                            Button("取消", role: .cancel) {}
                        } message: { Text("这条备忘仍会保留。") }
                }
                Spacer()
                Button("取消", action: close).keyboardShortcut(.cancelAction)
                Button("保存", action: save).buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction).disabled(!canSave)
            }
        }.buttonStyle(.bordered).tint(PlannerTheme.red).frame(width: 282).padding(14)
            .plannerReminderClock($clock)
    }
}

@MainActor
struct PlannerPaper: View {
    @ObservedObject var store: PlannerStore
    let id: UUID
    let floating: Bool
    let autoFocus: Bool
    var draft: Binding<PlannerNote>? = nil
    var remove: (() -> Void)? = nil
    var leaveDraft: (() -> Void)? = nil
    @StateObject private var parent = PaperWindow()
    @State private var beforeErasing: String?
    var willEdit: ((PlannerNote) -> Void)? = nil
    @Environment(\.colorScheme) private var scheme
    @State private var writing = false
    @State private var showAlertDate = false
    @State private var motifs = false
    @State private var attach = false
    @State private var linkText = ""
    @State private var feedback = ""
    @State private var dragTarget = false

    private var current: PlannerNote? {
        if let saved = store.note(id) { return saved }
        guard let draft, draft.wrappedValue.id == id else { return nil }
        return draft.wrappedValue
    }
    private var binding: Binding<String> {
        Binding(get: { store.pendingText(id) ?? current?.text ?? "" }, set: { value in
            if let saved = store.note(id), saved.hasTitle, saved.link == nil {
                if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    store.stageBlank(id, whitespace: value, restore: beforeErasing ?? saved.text, in: parent.window)
                    return
                }
                // A run of Backspaces should restore the whole sentence on
                // cancel, not just the final character.
                if saved.text.hasPrefix(value) && value.count < saved.text.count {
                    if beforeErasing == nil { beforeErasing = saved.text }
                } else { beforeErasing = nil }
            }
            store.resumeWriting(id)
            edit { $0.text = value }
        })
    }

    private func finishWriting() {
        parent.endEditing()
        beforeErasing = nil
        if store.requestClearIfNeeded(id) { return }
        guard store.note(id) == nil else { return }
        if floating { store.pin(id, false) }
        else { leaveDraft?() }
    }

    private func endIfEmpty() {
        // A second copy of this page can disappear while the user is
        // replacing text on the other one. Only the erasing window can ask.
        guard let window = parent.window, store.pendingClear(id, belongsTo: window) else { return }
        let target = id
        DispatchQueue.main.async {
            if store.pendingClear(target, belongsTo: window) { store.requestClearIfNeeded(target) }
        }
    }
    private func edit(_ action: (inout PlannerNote) -> Void) {
        if let draft, var note = current, store.note(id) == nil {
            action(&note)
            if !note.hasTitle && note.link == nil {
                draft.wrappedValue = note
                return
            }
            note.edited = Date()
            willEdit?(note)
            store.newNote(note)
        } else {
            store.update(id) { note in
                action(&note)
                willEdit?(note)
            }
        }
    }
    @discardableResult
    private func setLink(_ input: String) -> Bool {
        guard let link = PlannerLink.url(input) else {
            let reason = "请使用完整的网页地址、Codex 链接或本地文件。"
            if attach { feedback = reason } else { store.message = reason }
            return false
        }
        edit { $0.link = link }
        feedback = ""
        attach = false
        return true
    }
    private func chooseFile() {
        let pick = NSOpenPanel()
        pick.canChooseDirectories = true
        pick.allowsMultipleSelection = false
        pick.prompt = "关联"
        if pick.runModal() == .OK, let link = pick.url { setLink(link.absoluteString) }
    }

    private var commands: some View {
        let finish: (() -> Void)? = (motifs || attach || showAlertDate) ? nil : { finishWriting() }
        return PaperAnchor(reference: parent, finish: finish)
    }
    private func wordCount(_ item: PlannerNote) -> String {
        if store.pendingText(id) != nil {
            return store.askBeforeDeletingNotes ? "已清空 · Esc 确认" : "已清空 · Esc 删除"
        }
        if writing && !item.hasTitle { return "Esc 取消" }
        return "\(item.text.count) 字"
    }

    var body: some View {
        if let item = current {
            let style = PaperStyle(item.motif)
            let accent = style.ink(scheme)
            VStack(spacing: floating ? 6 : 9) {
                HStack(spacing: 12) {
                    Button { motifs = true } label: {
                        HStack(spacing: 5) {
                            PlannerPinSymbol(type: style.index, size: 21)
                            Text(style.name).font(.callout.weight(.semibold)).lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                        }.foregroundStyle(accent).fixedSize().padding(.horizontal, 9).padding(.vertical, 3)
                            .background(style.accent.opacity(0.12), in: Capsule()).contentShape(Capsule())
                    }
                    .help("切换备忘和便签的图标与纸色").accessibilityLabel("纸张样式").accessibilityValue(style.name)
                    .popover(isPresented: $motifs) {
                        PaperStyleChooser(selection: style.index) { value in
                            edit { $0.motif = value }
                            motifs = false
                        }
                    }
                    if !floating {
                        if store.note(id) != nil {
                            Text(item.edited, format: .dateTime.month().day().hour().minute().locale(Locale(identifier:"zh_CN")))
                                .foregroundStyle(.secondary).font(.caption).lineLimit(1)
                        } else {
                            Text("新备忘").foregroundStyle(.secondary).font(.caption)
                        }
                    }
                    Spacer(minLength: 4)
                    Button { edit { $0.favorite.toggle() } } label: {
                        Image(systemName: item.favorite ? "bookmark.fill" : "bookmark")
                            .foregroundStyle(item.favorite ? accent : Color.primary)
                    }.help(item.favorite ? "取消收藏" : "收藏").accessibilityLabel(item.favorite ? "取消收藏" : "收藏")
                    Button {
                        if !floating && store.note(id) == nil {
                            store.quickNote(item)
                        } else { store.pin(id, !item.pinned) }
                    } label: {
                        Image(systemName: item.pinned ? "pin.slash" : "pin")
                    }.help(item.pinned ? "收回便签，保留备忘" : "钉到桌面")
                        .accessibilityLabel(item.pinned ? "收回桌面便签" : "钉到桌面")
                    if let remove {
                        Button(action: remove) { Image(systemName: "trash") }.help("删除备忘")
                    }
                }.buttonStyle(.plain)
                Divider()
                ZStack(alignment: .topLeading) {
                    if item.text.isEmpty && !writing {
                        Text(store.note(id) != nil ? "写点什么…" : "点击这里，写下你的想法…")
                            .foregroundStyle(.secondary).padding(.horizontal, 5).padding(.top, 2).allowsHitTesting(false)
                    }
                    NoteTextEditor(text: binding, paper: parent, fontSize: floating ? 15 : 16,
                                   writing: $writing, spellCheck: $store.notesSpellCheck)
                }.font(.system(size: floating ? 15 : 16))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(alignment: .bottomTrailing) {
                        // Keep the watermark inside the text area, away from the
                        // attachment label and toolbar on compact desktop notes.
                        GeometryReader { size in
                            let side = min(floating ? 61 : 104, size.size.height * 0.48)
                            PlannerPinSymbol(type: style.index, size: side)
                                .rotationEffect(.degrees(-11)).opacity(scheme == .dark ? 0.12 : 0.09)
                                .position(x: size.size.width - side * 0.56, y: size.size.height - side * 0.6)
                        }.allowsHitTesting(false).accessibilityHidden(true)
                    }
                if floating {
                    // Keep the last line readable even when an attachment,
                    // reminder and a failed save share the smallest panel.
                    HStack(spacing: 5) {
                        if let error = store.storageError {
                            Button { store.flush() } label: {
                                Label(store.blocked ? "无法保存" : "保存失败 · 重试",
                                      systemImage: "exclamationmark.triangle.fill")
                            }.foregroundStyle(accent).help(error).disabled(store.blocked)
                        } else if let message = store.message {
                            Button { store.message = nil } label: {
                                Label(message, systemImage: "xmark.circle")
                            }.help(message)
                        }
                        Spacer(minLength: 0)
                        Text("⌘ Return 保存并关闭")
                            .foregroundStyle(.secondary.opacity(0.82)).fixedSize()
                            .accessibilityIdentifier("sticky.saveAndCloseHint")
                            .allowsHitTesting(false)
                    }.buttonStyle(.plain).font(.system(size: 11)).lineLimit(1)
                }
                if let link = item.link {
                    HStack {
                        Button {
                            store.openLink(link)
                        } label: {
                            Label(link.noteLabel, systemImage: link.isFileURL ? "doc" : "link")
                            .lineLimit(1).truncationMode(.middle)
                        }.buttonStyle(.link).help(link.absoluteString)
                        Spacer()
                        Button {
                            if item.hasTitle { edit { $0.link = nil } }
                            else { store.requestNoteDeletion(id, in: parent.window) }
                        } label: { Image(systemName: "xmark.circle") }
                            .buttonStyle(.plain).help(item.hasTitle ? "移除关联" : "删除仅含附件的备忘，保留原文件")
                    }
                }
                Divider()
                HStack(spacing: 13) {
                    Button {
                        linkText = item.link?.absoluteString ?? ""
                        feedback = ""
                        attach = true
                    } label: { Image(systemName: "paperclip") }
                        .help("关联文件或链接，也可拖到纸页边缘")
                        .popover(isPresented: $attach) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("关联资料").font(.headline)
                                TextField("https://", text: $linkText).onSubmit { setLink(linkText) }
                                    .onChange(of: linkText) { _, _ in feedback = "" }
                                if !feedback.isEmpty { Text(feedback).foregroundStyle(.secondary) }
                                HStack {
                                    Button("选取文件…") { chooseFile() }
                                    Spacer()
                                    Button("保存链接") { setLink(linkText) }.buttonStyle(.borderedProminent)
                                        .tint(PlannerTheme.red).disabled(linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                }
                            }.buttonStyle(.bordered).frame(width: 270).padding()
                        }
                    let existing = store.linked(id)
                    let needsTitle = existing == nil && !item.hasTitle
                    Button { showAlertDate = true } label: {
                        HStack(spacing: 4) {
                            if let e = existing {
                                let date = e.selection(afterEditing: e, from: store.selectedDay)
                                Image(systemName: e.reminderSymbol)
                                    .foregroundStyle(e.finishedOnce ? Color.green : (e.offsets.isEmpty ? Color.secondary : accent))
                                Text(date, format: .dateTime.month().day().locale(Locale(identifier: "zh_CN")))
                                Text(e.allDay ? "全天" : PlannerDates.time(date)).monospacedDigit()
                                if e.finishedOnce { Text("已完成").foregroundStyle(.secondary) }
                                else if e.offsets.isEmpty { Text("不提醒").foregroundStyle(.secondary) }
                            } else {
                                Label(needsTitle ? "写下标题后可提醒" : "提醒", systemImage: "bell")
                            }
                        }.lineLimit(1).minimumScaleFactor(0.85)
                    }
                    .disabled(needsTitle)
                    .help(needsTitle ? "首个非空行是标题，写下后可设置提醒" : (existing == nil ? "设置日历提醒" : "调整提醒时间或转到日历"))
                    .popover(isPresented: $showAlertDate) {
                        NoteReminderEditor(store: store, id: id) { showAlertDate = false }
                    }
                    Spacer(minLength: 0)
                    if floating, let show = store.onShowNotes {
                        Button { store.selectedNote = id; show() } label: { Image(systemName: "arrow.up.right.square") }
                            .disabled(store.note(id) == nil).help("打开备忘录")
                    } else if !floating {
                        Text(wordCount(item))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
            }
            .padding(.vertical, floating ? 9 : 17)
            .padding(.horizontal, floating ? 13 : 17)
            .padding(.leading, floating ? 2 : 7)
            .background {
                // Extend the writing target through the blank paper margins
                // while letting the text view own insertion and text selection.
                Button { parent.focusEditor() } label: {
                    style.paper(scheme).contentShape(Rectangle())
                }.buttonStyle(.plain).focusable(false).accessibilityHidden(true)
            }
            .overlay(alignment: .leading) { Rectangle().fill(style.accent).frame(width: floating ? 4 : 7).allowsHitTesting(false) }
            .clipShape(RoundedRectangle(cornerRadius: floating ? 0 : 13))
            .overlay(RoundedRectangle(cornerRadius: floating ? 0 : 13).stroke(style.accent.opacity(dragTarget ? 1 : 0.21), lineWidth: dragTarget ? 2 : 1).allowsHitTesting(false))
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                return setLink(url.absoluteString)
            } isTargeted: { dragTarget = $0 }
            .background(commands)
            .onChange(of: writing) { _, active in
                if !active { beforeErasing = nil; endIfEmpty() }
            }
            .onDisappear { endIfEmpty() }
            .onChange(of: autoFocus, initial: true) { _, start in
                if start { DispatchQueue.main.async { parent.focusEditor() } }
            }
        }
    }
}

/// The persisted motif number is shared by the list, the editor and the desktop
/// panel. Older notes need no migration, and unknown indices render as horns.
private struct PaperStyle {
    let index: Int
    private let light: Color, dark: Color, lightInk: Color, darkInk: Color
    let accent: Color
    var name: String { PlannerTheme.pins[index] }

    init(_ value: Int) {
        index = PlannerTheme.pins.indices.contains(value) ? value : 0
        func color(_ rgb: Int) -> Color {
            Color(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
        }
        let colors: (Int, Int, Int, Int, Int)
        switch index {
        case 1: colors = (0xEDF7FF, 0x1D2A38, 0x185A8B, 0x8BCFFF, 0x3285BC)
        case 2: colors = (0xEBFAF3, 0x1B302D, 0x136450, 0x86E1C3, 0x26836D)
        case 3: colors = (0xFFF3D9, 0x35291F, 0x904009, 0xFFC480, 0xC97425)
        default: colors = (0xFFF2ED, 0x35232A, 0x922A41, 0xFFA5AC, 0xBC3D55)
        }
        light = color(colors.0)
        dark = color(colors.1)
        lightInk = color(colors.2)
        darkInk = color(colors.3)
        accent = color(colors.4)
    }
    func paper(_ scheme: ColorScheme) -> Color { scheme == .dark ? dark : light }
    func ink(_ scheme: ColorScheme) -> Color { scheme == .dark ? darkInk : lightInk }
}

struct PaperStyleChooser: View {
    let selection: Int
    let select: (Int) -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 8) {
            ForEach(PlannerTheme.pins.indices, id: \.self) { i in
                let style = PaperStyle(i)
                let selected = selection == i
                Button { select(i) } label: {
                    VStack(spacing: 4) {
                        PlannerPinSymbol(type: i, size: 35)
                        Text(style.name).font(.callout.weight(.medium))
                    }.frame(width: 62, height: 76)
                        .foregroundStyle(style.ink(scheme))
                        .background(style.paper(scheme), in: RoundedRectangle(cornerRadius: 11))
                        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(style.accent.opacity(selected ? 1 : 0.2), lineWidth: selected ? 2 : 1))
                        .overlay(alignment: .topTrailing) {
                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .symbolRenderingMode(.palette).foregroundStyle(.white, style.accent)
                                    .background(.white, in: Circle()).offset(x: 3, y: -3)
                            }
                        }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(13)
    }
}

/// Reuse the existing fourth paper motif in calendar links, including its
/// optical adjustments for small sizes. Existing notes keep their saved ID.
struct StreliziaMark: View {
    let size: CGFloat
    var body: some View { PlannerPinSymbol(type: 3, size: size) }
}

/// The same enamel motif is used at list, chooser and watermark sizes.
/// Draw in a 100-unit square. Keep the seams broad at 18 pt and omit hairlines.
private struct PlannerPinSymbol: View {
    let type: Int
    let size: CGFloat
    var body: some View {
        Canvas { context, bounds in
            context.scaleBy(x: bounds.width / 100, y: bounds.height / 100)
            let small = bounds.width < 25
            func rgb(_ c: Int) -> Color {
                Color(red: Double(c >> 16) / 255, green: Double(c >> 8 & 255) / 255, blue: Double(c & 255) / 255)
            }
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { .init(x: x, y: y) }
            func polygon(_ coordinates: CGFloat...) -> Path {
                var p = Path()
                p.move(to: point(coordinates[0],coordinates[1]))
                for i in stride(from: 2, to: coordinates.count, by: 2) {
                    p.addLine(to: point(coordinates[i],coordinates[i+1]))
                }
                p.closeSubpath()
                return p
            }
            func paint(_ p: Path, _ color: Int, _ outline: Int? = nil, _ width: CGFloat = 3) {
                context.fill(p, with: .color(rgb(color)))
                if let outline {
                    context.stroke(p, with: .color(rgb(outline)), style: .init(lineWidth: width, lineJoin: .round))
                }
            }
            func paired(_ draw: () -> Void) {
                let flip = CGAffineTransform(translationX: 100, y: 0).scaledBy(x: -1, y: 1)
                draw()
                context.concatenate(flip)
                draw()
                context.concatenate(flip)
            }
            let plum = 0x562435, ruby = 0xE52239
            switch type {
            case 1:
                // Sea-glass candy, with the thin equator and glint of the original.
                paint(polygon(51,47, 60,54, 23,95, 16,89), 0xFEF6EC, 0x54536A, 3.8)
                let candy = Path(ellipseIn: CGRect(x: 25, y: 6, width: 67, height: 67))
                context.fill(candy, with: .linearGradient(Gradient(colors: [rgb(0x73FFF0),rgb(0x00B7BA),rgb(0x146699),rgb(0x243765)]),
                    startPoint: point(48,8), endPoint: point(67,72)))
                var seam = Path()
                seam.move(to: point(26,35))
                seam.addQuadCurve(to: point(91,45), control: point(50,61))
                context.stroke(seam, with: .color(rgb(0x96F7ED).opacity(0.84)), lineWidth: small ? 4 : 2)
                context.stroke(candy, with: .color(rgb(0x163D5B)), lineWidth: 3.5)
                paint(Path(ellipseIn: .init(x: 40,y: 17,width: 21,height: 13)), 0xF6FFFF)
                if !small { paint(Path(ellipseIn: .init(x: 34,y: 32,width: 6,height: 6)), 0xFFFFFF) }
            case 2:
                var vane = Path()
                vane.move(to: point(24,75))
                vane.addQuadCurve(to: point(29,41), control: point(20,59))
                vane.addLine(to: point(34,49))
                vane.addQuadCurve(to: point(90,6), control: point(39,15))
                vane.addQuadCurve(to: point(75,49), control: point(92,31))
                vane.addLine(to: point(62,52))
                vane.addLine(to: point(70,57))
                vane.addQuadCurve(to: point(24,75), control: point(52,77))
                paint(vane,0xD8FFF6,0x20645C,3.5)
                paint(polygon(26,74, 86,12, 72,43, 53,54, 63,57, 47,67),0x47BBA9)
                paint(polygon(9,90, 43,51, 75,24, 51,53, 14,95),0x1B6A6A)
                paint(polygon(29,64, 37,68, 31,76, 23,71),0xF5B147,0x704029,2)
            case 3:
                // A single rising diagonal from the swept armour to the star.
                // At list size keep a broad visor and omit the plate seams.
                let edge: CGFloat = small ? 3.8 : 2.3
                let ink = 0x401934, pearl = 0xFFFDF9, shadow = 0xD6D4E7
                let red = 0xF32240, garnet = 0xB10836, amber = 0xFFB916
                func sweep(_ x: CGFloat, _ y: CGFloat, _ lines: (inout Path) -> Void) -> Path {
                    var p = Path()
                    p.move(to: point(x, y))
                    lines(&p)
                    p.closeSubpath()
                    return p
                }
                paint(sweep(2, 52) {
                    $0.addQuadCurve(to: point(79, 8), control: point(29, 17))
                    $0.addQuadCurve(to: point(2, 52), control: point(38, small ? 24 : 21))
                }, 0x0ABAC5)
                if !small {
                    paint(sweep(16, 46) {
                        $0.addQuadCurve(to: point(77, 10), control: point(51, 16))
                        $0.addQuadCurve(to: point(16, 46), control: point(44, 23))
                    }, 0x44D7D1)
                }

                // Helmet, visor and forward-tilted faceplate.
                paint(polygon(32,51, 60,29, 77,29, 84,36, 81,40, 87,43, 84,47,
                              85,54, 68,60, 57,68, 36,66), ink, ink, edge)
                paint(polygon(59,42, 79,40, 86,43, 83,46, 84,53, 71,57, 62,55), pearl)
                paint(polygon(54,36, 70,37, 81,39, 77,45, 60,48), ink)
                paint(polygon(small ? 59 : 62,39, 79,37, 75,43, 70,44), amber)
                if !small {
                    paint(polygon(68,40, 76,38, 73,41), 0xFFFFBC)
                    paint(polygon(77,49, 82,47.7, 82,49), garnet)
                    paint(polygon(64,50, 73,55, 83,53, 71,57, 63,55), shadow)
                }
                paint(sweep(6, 63) {
                    $0.addQuadCurve(to: point(37, 37), control: point(16, 47))
                    $0.addLine(to: point(19, 39))
                    $0.addQuadCurve(to: point(66, 22), control: point(42, 20))
                    $0.addQuadCurve(to: point(84, 34), control: point(79, 23))
                    $0.addLine(to: point(80, 38))
                    $0.addQuadCurve(to: point(50, 46), control: point(68, 32))
                    $0.addLine(to: point(42, 54))
                    $0.addQuadCurve(to: point(6, 63), control: point(26, 54))
                }, red, ink, edge)
                paint(polygon(3,53, 24,37, 46,33, 27,44), pearl, ink, edge * 0.84)
                if !small {
                    paint(polygon(33,33, 54,24, 65,24, 48,29), 0xFF8886)
                    paint(polygon(16,57, 33,49, 48,46, 41,53, 26,54), garnet)
                    paint(polygon(76,27, 80,36, 82,34), pearl)
                }

                // The long lance and the gold antenna share one point.
                paint(polygon(47,35, 65,24, 90,10, 70,35, 55,41, 60,33), amber, ink, edge * 0.87)
                if !small {
                    paint(polygon(58,31, 87,12, 69,29, 65,28), 0xFFED7D)
                    paint(polygon(71,21, 89,10, 74,24), pearl, ink, 1.2)
                }
                paint(polygon(90,1, 92,8, 99,10, 92,12, 90,19, 88,12, 81,10, 88,8), 0xFFC32E, 0xBD550C, small ? 1.9 : 1.1)
                paint(polygon(47,46, 56,40, 61,40, 70,59, 61,66, 57,55), pearl, ink, edge * 0.8)
                if !small {
                    paint(polygon(57,47, 63,50, 68,59, 62,64), shadow)
                    paint(polygon(53,44, 61,45, 64,50), red)
                }

                // Two wide, interleaved vanes read as a moving shoulder at 18 pt.
                paint(sweep(4, 93) {
                    $0.addLine(to: point(17, 75))
                    $0.addLine(to: point(4, 78))
                    $0.addQuadCurve(to: point(51, 51), control: point(24, 56))
                    $0.addQuadCurve(to: point(63, 65), control: point(60, 53))
                    $0.addQuadCurve(to: point(33, 94), control: point(53, 78))
                    $0.addLine(to: point(39, 78))
                }, pearl, ink, edge)
                paint(sweep(8, 75) {
                    $0.addQuadCurve(to: point(44, 57), control: point(21, 63))
                    $0.addLine(to: point(26, 71))
                }, red)
                paint(polygon(8,89, 35,64, 52,58, 56,66, 47,65, 39,76), red)
                if !small {
                    paint(polygon(35,90, 49,70, 59,62, 61,65), shadow)
                    paint(polygon(15,85, 35,64, 48,60, 33,70), 0xFF7377)
                    paint(polygon(5,96, 32,84, 26,90), 0x1EBEC4)
                }
            default:
                // White diadem with the two notches below the roots of the horns.
                var band = Path()
                band.move(to: point(4,71))
                band.addQuadCurve(to: point(96,71), control: point(50,20))
                for p in [point(97,88), point(82,76), point(72,87), point(64,67)] { band.addLine(to: p) }
                band.addQuadCurve(to: point(36,67), control: point(50,62))
                for p in [point(28,87), point(18,76), point(3,88)] { band.addLine(to: p) }
                band.closeSubpath()
                paint(band,0xFFFDFC,0x492635,small ? 5 : 3.8)
                paired {
                    paint(polygon(6,78, 21,67, 28,80, 18,73, 5,84),0xBEC4CF)
                    var horn = Path()
                    horn.move(to: point(11,9))
                    horn.addQuadCurve(to: point(37,53), control: point(32,31))
                    horn.addLine(to: point(27,71))
                    horn.addLine(to: point(15,59))
                    horn.addQuadCurve(to: point(11,9), control: point(9,45))
                    paint(horn,ruby,plum,small ? 4 : 3.3)
                    paint(polygon(15,18, 35,53, 27,67, 26,52),0xA3092A)
                    paint(polygon(14,20, 20,48, 16,53),0xFF9987)
                    if !small { paint(polygon(9,66, 12,63, 15,68, 12,70),0xCC923C) }
                }
            }
        }.frame(width: size, height: size)
    }
}
