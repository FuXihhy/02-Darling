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
        isFileURL ? lastPathComponent : absoluteString.removingPercentEncoding ?? absoluteString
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
        if let next = note.text.split(whereSeparator: \.isNewline).dropFirst().first {
            return String(next.prefix(90))
        }
        return link
    }
}

@MainActor
struct PlannerNotesView: View {
    @ObservedObject var store: PlannerStore
    @State private var filter = NotesFilter()
    // Keep the first blank page out of the archive. Reuse its UUID on first
    // input so the native text view, selection and marked text stay in place.
    @State private var blank = PlannerNote()
    @State private var deleting: PlannerNote?
    @State private var focusNew: UUID?
    @FocusState private var searching: Bool

    private func create(floating: Bool) {
        filter = NotesFilter()
        searching = false
        if floating {
            store.quickNote()
        } else if store.notes.isEmpty {
            focusNew = blank.id
        } else if let active = store.note(store.selectedNote),
                  active.text.isEmpty, active.link == nil, !active.pinned, !active.favorite,
                  store.linked(active.id) == nil {
            // Repeated ⌘N on an unedited page never creates duplicate empty rows.
            focusNew = active.id
        } else {
            focusNew = store.newNote()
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
            TextField("搜索内容或链接", text: $filter.query).textFieldStyle(.plain)
                .focused($searching)
                .onSubmit {
                    if let id = store.selectedNote {
                        searching = false
                        focusNew = id
                    }
                }
                .onExitCommand {
                    if filter.query.isEmpty { searching = false } else { filter.query = "" }
                }
                .onChange(of: searching) { _, value in if value { focusNew = nil } }
            if !filter.query.isEmpty {
                Button { filter.query = ""; searching = true } label: { Image(systemName: "xmark.circle.fill") }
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
                    if store.linked(note.id) != nil { Image(systemName: "bell.fill") }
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
                Button("在日历中查看", systemImage: "calendar") { store.selectedDay = entry.date; show() }
            }
            Divider()
            Button("删除备忘…", systemImage: "trash", role: .destructive) { deleting = note }
        }
    }

    // Handle only the empty background. A gesture on the list itself would
    // also fire for a row click and interfere with scrolling and menus.
    private var sidebarSpace: some View {
        Button {
            searching = false
            focusNew = nil
            store.selectedNote = nil
        } label: {
            Color.clear.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("收起当前备忘")
    }

    private func sidebar(_ rows: [PlannerNote], selected: UUID?) -> some View {
        let ids = rows.map(\.id)
        return VStack(spacing: 10) {
            searchBar
            Picker("显示备忘", selection: $filter.scope) {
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
                                        Button("查看全部备忘") { filter = NotesFilter() }.buttonStyle(.link)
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
                             remove: selected == nil ? nil : { deleting = page },
                             willEdit: { edited in
                    // A blank page during an empty search is always a fresh
                    // note. Clear the filter only when the user writes to it.
                    if selected == nil { filter = NotesFilter() }
                    else if !filter.term.isEmpty && !filter.matches(edited) { filter.query = "" }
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
            if new == blank.id { blank = PlannerNote() }
            // A jump from a desktop note or reminder takes priority over a stale filter.
            if let new, !ids.contains(new) { filter = NotesFilter() }
        }
        .alert("删除这条备忘？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { item in
            Button("取消", role: .cancel) { }
            Button("删除", role: .destructive) {
                let neighbors = ids.filter { $0 != item.id }
                let index = ids.firstIndex(of: item.id) ?? 0
                let next = neighbors.indices.contains(index) ? neighbors[index] : neighbors.last
                let replaced = selected?.id == item.id
                store.removeNote(item.id)
                if replaced { store.selectedNote = next }
            }
        } message: { item in Text("「\(String(item.title.prefix(40)))」会随桌面便签和关联提醒一起移除，原始附件会保留。") }
    }
}

@MainActor
struct NoteReminderEditor: View {
    @ObservedObject var store: PlannerStore
    let id: UUID
    let close: () -> Void
    @State private var selected: Date
    @State private var valid = true
    @State private var confirmRemove = false
    private var linked: PlannerEntry? { store.linked(id) }

    init(store: PlannerStore, id: UUID, close: @escaping () -> Void) {
        self.store = store
        self.id = id
        self.close = close
        _selected = State(initialValue: store.linked(id)?.date ?? Date().addingTimeInterval(1800))
    }

    private var minute: Date { PlannerDates.calendar.dateInterval(of: .minute, for: selected)?.start ?? selected }
    private var inPast: Bool { minute <= Date() }

    var body: some View {
        VStack(spacing: 9) {
            HStack {
                Label(linked == nil ? "添加提醒" : "编辑提醒", systemImage: "bell").font(.headline)
                Spacer()
                if let event = linked, let show = store.onShowCalendar {
                    Button("在日历中查看") {
                        store.selectedDay = event.date
                        close()
                        show()
                    }.buttonStyle(.link)
                }
            }
            PlannerDateChooser(selection: $selected)
            Divider()
            PlannerTimeChooser(selection: $selected, valid: $valid)
            if valid && inPast {
                Text("这个时间已经过去，请选择以后的时间。").font(.caption).foregroundStyle(.orange)
            } else if let existing = linked, existing.cycle != .once || existing.allDay {
                Text(existing.cycle != .once ? "更改时间会调整整个重复系列。" : "保存时会改为定时提醒。").font(.caption).foregroundStyle(.secondary)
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
                Button("保存") {
                    guard valid, !inPast else { return }
                    store.schedule(id, for: minute)
                    store.selectedDay = minute
                    close()
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(!valid || inPast)
            }
        }.buttonStyle(.bordered).tint(PlannerTheme.red).frame(width: 282).padding(14)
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
    var willEdit: ((PlannerNote) -> Void)? = nil
    @Environment(\.colorScheme) private var scheme
    @FocusState private var writing: Bool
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
        Binding(get: { current?.text ?? "" }, set: { value in edit { $0.text = value } })
    }
    private func edit(_ action: (inout PlannerNote) -> Void) {
        if let draft, var note = current, store.note(id) == nil {
            action(&note)
            if note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && note.link == nil && !note.pinned {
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
    private func setLink(_ link: URL) -> Bool {
        guard link.isFileURL || (
            ["https", "http", "codex"].contains(link.scheme?.lowercased() ?? "") && link.host?.isEmpty == false
        ) else {
            let reason = "请使用完整的网页地址、Codex 链接或本地文件。"
            if attach { feedback = reason } else { store.message = reason }
            return false
        }
        edit { $0.link = link }
        feedback = ""
        attach = false
        return true
    }
    private func attachURL() {
        guard let url = URL(string: linkText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            feedback = "请填写完整网址或选取文件。"
            return
        }
        setLink(url)
    }
    private func chooseFile() {
        let pick = NSOpenPanel()
        pick.canChooseDirectories = true
        pick.allowsMultipleSelection = false
        pick.prompt = "关联"
        if pick.runModal() == .OK, let link = pick.url { setLink(link) }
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
                        if draft == nil {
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
                        if draft != nil { edit { $0.pinned = true } }
                        store.pin(id, !item.pinned)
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
                        Text(draft == nil ? "写点什么…" : "点击这里，写下你的想法…")
                            .foregroundStyle(.secondary).padding(.horizontal, 5).padding(.top, 2).allowsHitTesting(false)
                    }
                    TextEditor(text: binding)
                        .scrollContentBackground(.hidden)
                        .focused($writing)
                        .accessibilityLabel("备忘内容")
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
                if floating { PlannerStatus(store: store) }
                if let link = item.link {
                    HStack {
                        Button {
                            store.openLink(link)
                        } label: {
                            Label(link.noteLabel, systemImage: link.isFileURL ? "doc" : "link")
                            .lineLimit(1).truncationMode(.middle)
                        }.buttonStyle(.link).help(link.absoluteString)
                        Spacer()
                        Button { edit { $0.link = nil } } label: { Image(systemName: "xmark.circle") }
                            .buttonStyle(.plain).help("移除关联")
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
                                TextField("https://", text: $linkText).onSubmit { attachURL() }
                                if !feedback.isEmpty { Text(feedback).foregroundStyle(.secondary) }
                                HStack {
                                    Button("选取文件…") { chooseFile() }
                                    Spacer()
                                    Button("保存链接") { attachURL() }.buttonStyle(.borderedProminent)
                                        .tint(PlannerTheme.red).disabled(linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                }
                            }.buttonStyle(.bordered).frame(width: 270).padding()
                        }
                    let existing = store.linked(id)
                    Button { showAlertDate = true } label: {
                        HStack(spacing: 4) {
                            Image(systemName: existing == nil ? "bell" : "bell.fill")
                                .foregroundStyle(existing == nil ? Color.primary : accent)
                            if let e = existing {
                                Text(e.date, format: .dateTime.month().day().locale(Locale(identifier: "zh_CN")))
                                Text(e.allDay ? "全天" : PlannerDates.time(e.date)).monospacedDigit()
                            } else { Text("提醒") }
                        }.lineLimit(1).minimumScaleFactor(0.85)
                    }
                    .disabled(draft != nil)
                    .help(draft != nil ? "写下备忘后可添加提醒" : (existing == nil ? "设置日历提醒" : "调整提醒时间或转到日历"))
                    .popover(isPresented: $showAlertDate) {
                        NoteReminderEditor(store: store, id: id) { showAlertDate = false }
                    }
                    Spacer(minLength: 0)
                    if floating, let show = store.onShowNotes {
                        Button { store.selectedNote = id; show() } label: { Image(systemName: "arrow.up.right.square") }.help("打开备忘录")
                    } else if !floating {
                        Text("\(item.text.count) 字").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
            }
            .padding(.vertical, floating ? 9 : 17)
            .padding(.horizontal, floating ? 13 : 17)
            .padding(.leading, floating ? 2 : 7)
            .background {
                // Extend the writing target through the blank paper margins
                // while letting the text view own insertion and text selection.
                Button { writing = true } label: {
                    style.paper(scheme).contentShape(Rectangle())
                }.buttonStyle(.plain).focusable(false).accessibilityHidden(true)
            }
            .overlay(alignment: .leading) { Rectangle().fill(style.accent).frame(width: floating ? 4 : 7).allowsHitTesting(false) }
            .clipShape(RoundedRectangle(cornerRadius: floating ? 0 : 13))
            .overlay(RoundedRectangle(cornerRadius: floating ? 0 : 13).stroke(style.accent.opacity(dragTarget ? 1 : 0.21), lineWidth: dragTarget ? 2 : 1).allowsHitTesting(false))
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                return setLink(url)
            } isTargeted: { dragTarget = $0 }
            .onChange(of: autoFocus, initial: true) { _, start in
                if start { DispatchQueue.main.async { writing = true } }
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
                // Strelizia crest. One continuous white mask, scarlet fins and a gold V.
                paint(polygon(50,12, 80,32, 78,65, 62,84, 50,94, 38,84, 22,65, 20,32),0xFFFEF7,0x452038,4)
                paired {
                    paint(polygon(49,15, 18,29, 8,64, 11,84, 30,66, 28,44, 50,32), ruby,plum,3)
                    paint(polygon(28,43, 19,65, 12,79, 29,63),0xA51037)
                    paint(polygon(28,48, 50,61, 50,72, 39,72, 30,64),0x321D34)
                    paint(polygon(32,55, 46,63, 43,68, 36,65),0xFFAE18)
                    paint(polygon(2,10, 42,36, 48,52, 25,39),0xFFB418,0x7D311C,2.8)
                    if !small { paint(polygon(8,16, 38,36, 30,35),0xFFF88E) }
                }
                paint(polygon(50,3, 63,35, 50,61, 37,35),ruby,plum,3)
                paint(polygon(50,9, 50,53, 40,35),0xFF6A4C)
                paint(polygon(44,80, 56,80, 50,85),0xB11B3A)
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
