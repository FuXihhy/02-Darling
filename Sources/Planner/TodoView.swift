import SwiftUI
import AppKit
import UniformTypeIdentifiers

// The monitor belongs to this tab and window only. Never take Escape/Return
// from the input method, another window, an open sheet or a native text undo.
struct TodoKeys: NSViewRepresentable {
    let key: (NSEvent, Bool) -> Bool
    func makeNSView(context: Context) -> Keys { Keys() }
    func updateNSView(_ view: Keys, context: Context) { view.handler = key }
    @MainActor final class Keys: NSView {
        var handler: ((NSEvent, Bool) -> Bool)?
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let consumed = MainActor.assumeIsolated {
                    guard let self, let window = self.window, event.window === window, window.attachedSheet == nil,
                          !self.isHiddenOrHasHiddenAncestor else { return false }
                    let editor = window.firstResponder as? NSTextView
                    guard editor?.hasMarkedText() != true else { return false }
                    return self.handler?(event, editor != nil) == true
                }
                return consumed ? nil : event
            }
        }
    }
}

struct TodoDragGrip: View {
    var hover = false
    var body: some View {
        Canvas { ctx, _ in
            for x in [6, 11] {
                for y in [9, 14, 19] {
                    ctx.fill(Path(ellipseIn: CGRect(x: CGFloat(x), y: CGFloat(y), width: 2.6, height: 2.6)),
                             with: .color(.secondary.opacity(hover ? 1 : 0.54)))
                }
            }
        }.frame(width: 19, height: 31).contentShape(Rectangle())
    }
}

struct TodoWings: View {
    var body: some View {
        Canvas { context, size in
            let s = min(size.width/74, size.height/36)
            context.translateBy(x: size.width/2, y: size.height/2)
            context.scaleBy(x: s, y: s)
            for direction in [-1.0, 1.0] {
                var side = context
                side.scaleBy(x: direction, y: 1)
                var wing = Path()
                wing.move(to: CGPoint(x: 3, y: -4))
                wing.addLine(to: CGPoint(x: 35, y: -15))
                wing.addQuadCurve(to: CGPoint(x: 12, y: 3), control: CGPoint(x: 31, y: -2))
                wing.closeSubpath()
                side.fill(wing, with: .color(PlannerTheme.red))
                var tip = Path()
                tip.move(to: CGPoint(x: 5, y: 3))
                tip.addLine(to: CGPoint(x: 23, y: 1))
                tip.addQuadCurve(to: CGPoint(x: 12, y: 10), control: CGPoint(x: 19, y: 8))
                tip.closeSubpath()
                side.fill(tip, with: .color(PlannerTheme.red.opacity(0.6)))
            }
            var accent = Path()
            accent.move(to: CGPoint(x: -5, y: 2))
            accent.addLine(to: CGPoint(x: 0, y: 8))
            accent.addLine(to: CGPoint(x: 6, y: -7))
            context.stroke(accent, with: .color(PlannerTheme.red), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }.accessibilityHidden(true)
    }
}

private struct TodoSchedule: Identifiable {
    var id: UUID
    var entry: PlannerEntry
}
private enum TodoField: Hashable { case draft, search, title(UUID) }

@MainActor struct TodoView: View {
    @ObservedObject var store: TodoStore
    @ObservedObject var cargo: CargoStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focus: TodoField?
    @State private var editing: UUID?
    @State private var title = ""
    @State private var details: TodoItem?
    @State private var scheduled: TodoSchedule?
    @State private var deleting: TodoItem?
    @State private var addingStep = false
    @State private var clock = Date.now
    @State private var settling = [UUID: Bool]()
    @State private var pendingScroll: UUID?
    @State private var dropDraft = false

    private var animation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.22) }
    private var writable: Bool { !store.blocked && !store.planner.blocked }
    private var rows: [TodoItem] { store.items.filter { store.visible($0, now: clock) } }
    private var totals: (Int, Int) {
        let all = store.items
        return (all.filter { store.done($0, now: clock) }.count, all.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            sections
            switch store.section {
            case .tasks:
                filters
                if let error = store.error ?? store.planner.storageError {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(PlannerTheme.red)
                }
                compose
                list
                footer
            case .agenda:
                TodoAgendaView(planner: store.planner, query: store.agendaQuery, now: clock,
                               onCalendar: { store.onCalendar?($0) })
            case .wishes:
                WishListView(store: store.wishes, query: $store.wishQuery)
            }
        }
        .padding(24)
        .tint(PlannerTheme.red)
        .background(TodoKeys(key: handleKey))
        .onAppear {
            store.syncCalendar()
            if store.section == .tasks {
                if !store.draftCargo.isEmpty { focus = .draft }
                else if let selected = store.selected { pendingScroll = selected }
            }
        }
        .onChange(of: store.focusRequest) { _,_ in
            DispatchQueue.main.async { if store.section == .tasks { focus = .draft } }
        }
        .onChange(of: focus) { _, now in
            if let editing, now != .title(editing) { finishRename() }
        }
        .onDisappear { finishRename() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            clock = .now
            store.syncCalendar()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            clock = .now
            store.syncCalendar()
        }
        .sheet(item: $details, onDismiss: { addingStep = false }) { item in
            TodoDetail(store: store, cargo: cargo, id: item.id, addStep: addingStep)
        }
        .sheet(item: $scheduled) { schedule in
            PlannerEventEditor(store: store.planner, draft: schedule.entry,
                               onTaskSaved: { store.attachEvent($0, to: schedule.id) })
        }
        .alert("删除这条待办？", isPresented: Binding(get: { deleting != nil },
                    set: { if !$0 { deleting = nil } }), presenting: deleting) { task in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { withAnimation(animation) { store.remove(task.id) } }
        } message: { task in
            Text(task.eventID == nil ? "保留关联的备忘和暂存资料。" : "同步移除日历中的安排和全部重复提醒，保留关联的备忘和暂存资料。")
        }
    }
    private var header: some View {
        let (done, all) = totals
        return HStack(spacing: 10) {
            Text("待办清单").font(.title.bold())
            if store.section == .tasks, all > 0 {
                HStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(PlannerTheme.red.opacity(0.16), lineWidth: 2.5)
                        Circle().trim(from: 0, to: CGFloat(done) / CGFloat(all))
                            .stroke(PlannerTheme.red, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90)).animation(animation, value: done)
                    }.frame(width: 13, height: 13)
                    Text("\(done) / \(all)").font(.callout.weight(.semibold).monospacedDigit())
                }.foregroundStyle(PlannerTheme.red).padding(.horizontal, 9).padding(.vertical, 5)
                    .background(PlannerTheme.red.opacity(0.09), in: Capsule()).help("已完成 \(done) 项，共 \(all) 项")
            }
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(store.section.searchHint, text: $store.searchText)
                    .textFieldStyle(.plain).focused($focus, equals: .search)
                    .accessibilityIdentifier("todo.search")
                if !store.searchText.isEmpty {
                    Button { store.searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("清空搜索")
                }
            }
            .padding(.horizontal, 10).frame(width: 166, height: 29)
            .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
        }
    }
    private var sections: some View {
        HStack(spacing: 23) {
            ForEach(TodoSection.allCases) { item in
                let active = store.section == item
                Button {
                    guard !active else {return}
                    finishRename()
                    focus = nil
                    store.section = item
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: active && item == .wishes ? "heart.fill" : item.symbol)
                        Text(item.rawValue)
                    }.font(.system(size: 14, weight: active ? .semibold : .regular))
                        .padding(.horizontal, 3).padding(.bottom, 10)
                        .foregroundStyle(active ? PlannerTheme.red : Color.secondary)
                        .overlay(alignment: .bottom) {
                            Capsule().fill(active ? PlannerTheme.red : .clear).frame(height: 2)
                        }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityIdentifier("todo.section." + item.rawValue)
                    .accessibilityAddTraits(active ? .isSelected : [])
            }
            Spacer()
        }.background(alignment: .bottom) { Divider() }
    }
    private var filters: some View {
        HStack(spacing: 3) {
            ForEach(TodoFilter.allCases) { option in
                let active = store.filter == option
                Button {
                    finishRename()
                    store.filter = option
                } label: {
                    Text(option.rawValue)
                        .font(.body.weight(active ? .semibold : .regular))
                        .foregroundStyle(active ? PlannerTheme.red : Color.secondary)
                        .padding(.horizontal, 13).frame(height: 29)
                        .background(active ? PlannerTheme.red.opacity(0.105) : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            Spacer()
            if !store.items.isEmpty {
                Text("拖动左侧手柄排序").font(.caption).foregroundStyle(.tertiary)
            }
        }.buttonStyle(.plain)
    }
    private var compose: some View {
        let enabled = !store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(spacing: 11) {
            Image(systemName: "plus").font(.system(size: 16, weight: .medium)).foregroundStyle(PlannerTheme.red)
            TextField(dropDraft ? "松开鼠标关联资料" : "添加待办，按回车继续", text: $store.draft)
                .font(.system(size: 14)).textFieldStyle(.plain).focused($focus, equals: .draft)
                .onSubmit { add() }.accessibilityIdentifier("todo.new")
            if !store.draftCargo.isEmpty {
                Button { store.draftCargo.removeAll() } label: {
                    Label("\(store.draftCargo.count) 项 ×", systemImage: "paperclip").font(.caption.weight(.medium))
                }.buttonStyle(.plain).foregroundStyle(PlannerTheme.red).help("取消关联资料")
            }
            Button { add() } label: {
                Image(systemName: "return").frame(width: 26, height: 22)
                    .foregroundStyle(enabled ? .white : PlannerTheme.red)
                    .background(enabled ? PlannerTheme.red : PlannerTheme.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
            }.buttonStyle(.plain).disabled(!enabled).help("添加待办").accessibilityIdentifier("todo.add")
        }
        .padding(.horizontal, 15).frame(height: 46)
        .background(PlannerTheme.red.opacity(dropDraft ? 0.16 : 0.064), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(PlannerTheme.red.opacity(dropDraft || focus == .draft ? 0.54 : 0.12), lineWidth: 1))
        .contentShape(Rectangle()).onTapGesture { focus = .draft }
        .onDrop(of: [TodoDrop.cargoType], isTargeted: $dropDraft) { providers in
            TodoDrop.accept(providers, cargo: cargo) { ids in store.create(from: ids) }
        }
        .disabled(!writable)
    }
    private var list: some View {
        let tasks = rows
        let ready = tasks.filter { !(settling[$0.id] ?? store.done($0, now: clock)) }
        let done = tasks.filter { settling[$0.id] ?? store.done($0, now: clock) }
        let alwaysDone = store.filter == .completed
        return ScrollViewReader { proxy in
            ScrollView {
                if tasks.isEmpty {
                    placeholder.frame(maxWidth: .infinity, minHeight: 238)
                } else {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(ready) { task in row(task) }
                        if !done.isEmpty && !alwaysDone {
                            Button {
                                withAnimation(animation) { store.expandDone.toggle() }
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: store.expandDone ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 10, weight: .semibold)).frame(width: 11)
                                    Text("已完成  \(done.count)").font(.callout.weight(.semibold))
                                    Rectangle().fill(.quaternary).frame(height: 1)
                                }
                                .foregroundStyle(.secondary).padding(.horizontal, 8).padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).padding(.top, 7)
                        }
                        if store.expandDone || alwaysDone {
                            ForEach(done) { task in row(task) }
                        }
                        Color.clear.frame(height: 34)
                    }
                    .padding(.trailing, 4).disabled(!writable)
                }
            }
            .onChange(of: pendingScroll, initial: true) { _, value in
                guard let value else { return }
                DispatchQueue.main.async {
                    withAnimation(animation) { proxy.scrollTo(value, anchor: .center) }
                    pendingScroll = nil
                }
            }
        }
    }
    private var placeholder: some View {
        let empty = store.items.isEmpty
        return VStack(spacing: 10) {
            TodoWings().frame(width: 76, height: 38)
            Text(empty ? "先写下第一件事吧" : "这里还没有待办").font(.headline)
            Text(empty ? "可以只写标题，时间和资料以后再加。" : "试试其他筛选条件，或添加一条新待办。")
                .font(.callout).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
    @ViewBuilder private func row(_ task: TodoItem) -> some View {
        TodoRow(store: store, cargo: cargo, item: task, done: store.done(task, now: clock),
                edit: { rename(task) }, toggle: { toggle(task.id) },
                schedule: { schedule(task.id) }, detail: { showDetails(task.id) },
                remove: { deleting = task }) {
            if editing == task.id {
                TextField("待办内容", text: $title).textFieldStyle(.plain)
                    .focused($focus, equals: .title(task.id))
                    .onSubmit { finishRename() }
            } else {
                Text(task.title).lineLimit(1)
            }
        }.id(task.id).transition(.opacity.combined(with: .move(edge: .top)))
    }
    private var footer: some View {
        HStack(spacing: 8) {
            TodoWings().frame(width: 29, height: 17)
            if let notice = store.notice {
                Text(notice)
                Button("撤销") { store.undo() }.buttonStyle(.plain).foregroundStyle(PlannerTheme.red)
                    .help("撤销上一步")
            } else {
                Text("CODE · 002").font(.system(size: 10, weight: .semibold, design: .rounded)).tracking(1.2)
            }
            Spacer()
            Text("⌘ N  新建     ⌘ ↩  完成     ⌘ ↑ ↓  排序")
        }.font(.caption).foregroundStyle(.secondary).frame(height: 19)
    }
    private func toggle(_ id: UUID) {
        guard let t = store.item(id), settling[id] == nil else { return }
        finishRename()
        if !reduceMotion { settling[id] = store.done(t) }
        store.toggle(id)
        guard !reduceMotion else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            withAnimation(animation) { _ = settling.removeValue(forKey: id) }
        }
    }
    private func add() {
        if let id = store.addDraft() { pendingScroll = id }
        focus = .draft
    }
    private func showDetails(_ id: UUID, addStep: Bool = false) {
        finishRename()
        store.selected = id
        addingStep = addStep
        details = store.item(id)
    }
    private func schedule(_ id: UUID) {
        finishRename()
        if let entry = store.schedule(id) { scheduled = TodoSchedule(id: id, entry: entry) }
    }
    private func rename(_ task: TodoItem) {
        guard editing != task.id else { return }
        finishRename()
        if let noteID = store.event(task)?.noteID { store.onNote?(noteID); return }
        title = task.title
        store.selected = task.id
        editing = task.id
        DispatchQueue.main.async { if editing == task.id { focus = .title(task.id) } }
    }
    private func finishRename(cancel: Bool = false) {
        guard let id = editing else { return }
        editing = nil
        if !cancel { store.rename(id, title) }
    }
    private func handleKey(_ event: NSEvent, _ isEditor: Bool) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .shift, .option])
        if flags == .command && event.charactersIgnoringModifiers == "f" {
            finishRename()
            focus = .search
            return true
        }
        if flags.isEmpty, event.keyCode == 53, focus == .search {
            store.searchText = ""
            focus = nil
            return true
        }
        guard store.section == .tasks else {return false}
        if flags.isEmpty {
            switch event.keyCode {
            case 53:
                if editing != nil { finishRename(cancel: true) }
                else if focus == .draft { store.draft = ""; store.draftCargo.removeAll() }
                else { return false }
                focus = nil
                return true
            case 48:
                guard let id = editing else { return false }
                finishRename()
                if !store.indent(id) { showDetails(id, addStep: true) }
                return true
            default: return false
            }
        }
        guard flags == .command else { return false }
        if event.charactersIgnoringModifiers == "n" { finishRename(); focus = .draft; return true }
        if event.charactersIgnoringModifiers == "z", !isEditor, store.notice != nil {
            store.undo()
            return true
        }
        guard focus != .search, !(focus == .draft && !store.draft.isEmpty),
              let id = editing ?? store.selected, let t = store.item(id), store.visible(t),
              !store.done(t) || store.expandDone || store.filter == .completed else { return false }
        switch event.keyCode {
        case 36,76:
            if !event.isARepeat { toggle(id) }
        case 125,126:
            finishRename()
            withAnimation(animation) { store.nudge(id, by: event.keyCode == 126 ? -1 : 1) }
            pendingScroll = id
        default: return false
        }
        return true
    }
}
@MainActor enum TodoDrop {
    static let cargoType = "local.darling.cargo-ids"
    static let todoType = "local.darling.todo-id"
    static func provider(_ id: UUID) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: todoType, visibility: .ownProcess) { callback in
            callback(Data(id.uuidString.utf8), nil)
            return nil
        }
        return provider
    }
    static func accept(_ providers: [NSItemProvider], cargo: CargoStore,
                       attach: @escaping @MainActor ([UUID]) -> Void) -> Bool {
        guard let item = providers.first(where: { $0.hasItemConformingToTypeIdentifier(cargoType) }) else { return false }
        item.loadDataRepresentation(forTypeIdentifier: cargoType) { data, _ in
            guard let data, let string = String(data: data, encoding: .utf8) else { return }
            let ids = string.split(separator: ",").compactMap { UUID(uuidString: String($0)) }
            DispatchQueue.main.async {
                let known = Set(cargo.items.map(\.id))
                let selected = ids.filter { known.contains($0) }
                if !selected.isEmpty { attach(selected) }
            }
        }
        return true
    }
    static func move(_ providers: [NSItemProvider], store: TodoStore, to target: UUID) -> Bool {
        guard let item = providers.first(where: { $0.hasItemConformingToTypeIdentifier(todoType) }) else { return false }
        item.loadDataRepresentation(forTypeIdentifier: todoType) { data, _ in
            guard let data, let text = String(data: data, encoding: .utf8), let id = UUID(uuidString: text) else { return }
            DispatchQueue.main.async { store.move(id, to: target) }
        }
        return true
    }
}

@MainActor private struct TodoRow<Title: View>: View {
    @ObservedObject var store: TodoStore
    let cargo: CargoStore
    let item: TodoItem
    let done: Bool
    let edit: () -> Void
    let toggle: () -> Void
    let schedule: () -> Void
    let detail: () -> Void
    let remove: () -> Void
    @ViewBuilder var title: () -> Title
    @State private var hover = false
    @State private var target = false
    @State private var unschedule = false
    private var selected: Bool { store.selected == item.id }
    private var due: Date? { store.deadline(item) }
    private var hasMetadata: Bool {
        due != nil || !item.steps.isEmpty || !item.cargo.isEmpty || item.noteID != nil ||
        item.jobID != nil || !item.detail.isEmpty
    }
    private var marker: some View {
        Button(action: toggle) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 18, weight: .medium)).foregroundStyle(done ? Color.green : PlannerTheme.red)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 22, height: 28).contentShape(Rectangle())
        }.help(done ? "恢复待办" : "标记完成")
            .accessibilityLabel(done ? "恢复 \(item.title)" : "完成 \(item.title)")
    }
    private var handle: some View {
        TodoDragGrip(hover: hover)
            .onDrag { TodoDrop.provider(item.id) }
            .help("拖动排序").accessibilityLabel("拖动排序")
    }
    private var more: some View {
        Menu {
            Button("待办详情", action: detail)
            Button(due == nil ? "安排到日历…" : "编辑时间与提醒…", action: schedule)
            if let due {
                Button("在日历中查看") { store.onCalendar?(due) }
                Button("取消日历安排…") { unschedule = true }
            }
            Divider()
            Button("上移") { store.nudge(item.id, by: -1) }
            Button("下移") { store.nudge(item.id, by: 1) }
            Divider()
            Button("交给 Codex") { store.onHandoff?(item.cargo, item.title, item.id) }
                .disabled(store.onHandoff == nil)
            Button("删除…", role: .destructive, action: remove)
        } label: {
            Image(systemName: "ellipsis").frame(width: 22, height: 27).contentShape(Rectangle())
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 24).fixedSize()
            .help("更多操作")
            .alert("取消日历安排？", isPresented: $unschedule) {
                Button("保留", role: .cancel) {}
                Button("移除安排", role: .destructive) { store.unschedule(item.id) }
            } message: { Text("取消整组日程与提醒，待办和资料会继续保留。") }
    }
    private var metadata: some View {
        HStack(spacing: 12) {
            if let date = due, let e = store.event(item) {
                Button(action: { store.onCalendar?(date) }) {
                    Label(todoDate(date, entry: e), systemImage: e.cycle == .once ? "calendar" : "repeat")
                        .foregroundStyle(!done && todoLate(date, entry: e) ? PlannerTheme.red : Color.secondary)
                }.help("在日历中查看")
            }
            if !item.steps.isEmpty {
                Button(action: detail) {
                    Label("\(item.steps.filter(\.done).count)/\(item.steps.count)", systemImage: "checklist")
                }.help("查看子任务")
            }
            if !item.cargo.isEmpty {
                Button { store.onCargo?(item.cargo) } label: {
                    Label("\(item.cargo.count) 项", systemImage: "paperclip")
                }.help("在暂存舱中查看")
            }
            if let note = item.noteID, store.planner.note(note) != nil {
                Button { store.onNote?(note) } label: { Image(systemName: "note.text") }.help("打开关联备忘")
            }
            if let job = item.jobID {
                Button { store.onJob?(job) } label: {
                    Label(store.linkedJob?(job) ?? "Codex", systemImage: "waveform.path.ecg")
                }.help("查看关联工作")
            }
            if !item.detail.isEmpty {
                Button(action: detail) { Text(item.detail).frame(maxWidth: .infinity, alignment: .leading) }
                    .layoutPriority(-1)
            }
        }.font(.caption).lineLimit(1).foregroundStyle(.secondary)
    }
    var body: some View {
        HStack(spacing: 10) {
            handle
            marker
            VStack(alignment: .leading, spacing: 4) {
                title().font(.system(size: 14, weight: .medium))
                    .foregroundStyle(done ? Color.secondary : Color.primary)
                    .strikethrough(done).frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle()).onTapGesture(perform: edit)
                if hasMetadata { metadata }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if hover || selected || item.eventID != nil {
                Button(action: schedule) {
                    Image(systemName: item.eventID != nil ? "calendar" : "calendar.badge.plus")
                        .frame(width: 22, height: 28)
                }.foregroundStyle(.secondary).help("设置时间与提醒")
            }
            Button {
                store.update(item.id) { $0.starred.toggle() }
            } label: {
                Image(systemName: item.starred ? "star.fill" : "star")
                    .foregroundStyle(item.starred ? Color.orange : Color.secondary.opacity(0.65))
                    .frame(width: 22, height: 28)
            }.help(item.starred ? "取消重要" : "标为重要")
            Button(action: detail) { Image(systemName: "info.circle").frame(width: 22, height: 28) }
                .foregroundStyle(.secondary).help("打开详情与资料")
            more
        }.buttonStyle(.plain)
        .padding(.leading, 7).padding(.trailing, 12).padding(.vertical, hasMetadata ? 10 : 8)
        .frame(minHeight: 48)
        .background(PlannerTheme.red.opacity(target ? 0.15 : selected ? 0.075 : hover ? 0.04 : 0),
                    in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(PlannerTheme.red.opacity(target ? 0.75 : 0)))
        .overlay(alignment: .bottom) {
            if !selected && !target && !hover { Divider().opacity(0.45).padding(.leading, 68) }
        }
        .contentShape(Rectangle()).onHover { hover = $0 }
        .onTapGesture { store.selected = item.id }
        .onDrop(of: [TodoDrop.cargoType, TodoDrop.todoType], isTargeted: $target) { providers in
            if TodoDrop.move(providers, store: store, to: item.id) { return true }
            return TodoDrop.accept(providers, cargo: cargo) { ids in store.attach(ids, to: item.id) }
        }
    }
}

private func todoDate(_ due: Date, entry: PlannerEntry) -> String {
    let calendar = Calendar.current
    let date = calendar.isDateInToday(due) ? "今天" : calendar.isDateInTomorrow(due) ? "明天" :
        (calendar.isDate(due, equalTo: .now, toGranularity: .year) ? "" : "\(calendar.component(.year, from: due))/") +
        "\(calendar.component(.month, from: due))/\(calendar.component(.day, from: due))"
    return date + (entry.allDay ? " 全天" : " " + PlannerDates.time(due))
}

private func todoLate(_ date: Date, entry: PlannerEntry) -> Bool {
    entry.allDay ? date < Calendar.current.startOfDay(for: .now) : date < .now
}

@MainActor private struct TodoDetail: View {
    @ObservedObject var store: TodoStore
    @ObservedObject var cargo: CargoStore
    let id: UUID
    let addStep: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var step = ""
    @State private var schedule: PlannerEntry?
    @State private var picking = false
    @State private var search = ""
    @State private var dragOver = false
    @State private var title = ""
    @FocusState private var stepFocused: Bool
    @FocusState private var stepEdit: UUID?

    private func open(_ perform: @escaping () -> Void) {
        saveTitle()
        dismiss()
        DispatchQueue.main.async { perform() }
    }
    private func saveTitle() { store.rename(id, title) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let t = store.item(id) {
                HStack(spacing: 8) {
                    TodoWings().frame(width: 34, height: 18)
                    Text("待办详情").font(.headline)
                    Spacer()
                    Button("完成编辑") {
                        if !step.isEmpty { store.addStep(step, to: id) }
                        saveTitle()
                        dismiss()
                    }
                        .keyboardShortcut(.cancelAction)
                }
                TextField("待办标题", text: $title).textFieldStyle(.plain).font(.title2.bold())
                    .disabled(store.event(t)?.noteID != nil).onSubmit { saveTitle() }
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        TextField("写下备注…", text: Binding(get: { t.detail }, set: { value in
                            store.update(id) { $0.detail = value }
                        }), axis: .vertical)
                            .textFieldStyle(.plain).lineLimit(2...5).padding(10)
                            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
                        connections(t)
                        Divider()
                        steps(t)
                        Divider()
                        attachments(t)
                    }.padding(.trailing, 5)
                }
                Divider()
                HStack(spacing: 10) {
                    if let job = t.jobID {
                        Button { open { store.onJob?(job) } } label: {
                            Label(store.linkedJob?(job) ?? "查看 Codex 对话", systemImage: "waveform.path.ecg")
                        }.buttonStyle(.plain)
                    }
                    Spacer()
                    Button {
                        saveTitle()
                        let prompt = [store.item(id)?.title ?? t.title, t.detail].filter { !$0.isEmpty }.joined(separator: "\n")
                        open { store.onHandoff?(t.cargo, prompt, t.id) }
                    } label: { Label("交给 Codex", systemImage: "arrow.up.forward") }
                        .buttonStyle(.borderedProminent).tint(PlannerTheme.red)
                        .disabled(store.onHandoff == nil)
                }
            }
        }
        .padding(22).frame(width: 475, height: 490)
        .onAppear {
            title = store.item(id)?.title ?? ""
            if addStep { stepFocused = true }
        }
        .onDisappear { saveTitle() }
        .sheet(item: $schedule) { event in
            PlannerEventEditor(store: store.planner, draft: event, onTaskSaved: { saved in
                store.attachEvent(saved, to: id)
                title = saved.title
            })
        }
        .background(TodoKeys { event, _ in
            guard let editing = stepEdit, event.keyCode == 48,
                  event.modifierFlags.intersection([.option,.command,.control,.shift]) == .shift,
                  let current = store.item(id)?.steps.first(where: { $0.id == editing }) else { return false }
            stepEdit = nil
            store.promote(current, from: id)
            return true
        })
    }
    private func connections(_ item: TodoItem) -> some View {
        VStack(spacing: 12) {
            HStack {
                Label("时间与提醒", systemImage: "calendar")
                Spacer()
                if let due = store.deadline(item), let event = store.event(item) {
                    Button { open { store.onCalendar?(due) } } label: {
                        Label(todoDate(due, entry: event), systemImage: "arrow.up.right")
                    }.buttonStyle(.plain).foregroundStyle(PlannerTheme.red)
                }
                Button(item.eventID == nil ? "安排到日历…" : "编辑…") {
                    saveTitle()
                    schedule = store.schedule(id)
                }
            }
            HStack {
                Label("关联备忘", systemImage: "note.text")
                Spacer()
                if let note = store.planner.note(item.noteID) {
                    Button { open { store.onNote?(note.id) } } label: {
                        Label(note.title, systemImage: "arrow.up.right").lineLimit(1)
                    }.buttonStyle(.plain).foregroundStyle(PlannerTheme.red)
                }
                Menu {
                    if item.noteID != nil {
                        Button("取消关联") { store.update(id) { $0.noteID = nil } }
                        Divider()
                    }
                    if store.planner.notes.isEmpty { Text("暂无备忘") }
                    ForEach(store.planner.notes.sorted { $0.edited > $1.edited }) { note in
                        Button(String(note.title.prefix(40))) { store.update(id) { $0.noteID = note.id } }
                    }
                } label: { Text(item.noteID == nil ? "选择备忘" : "更换") }.fixedSize()
            }
        }
    }
    private func steps(_ t: TodoItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("子任务", systemImage: "checklist").font(.headline)
                if !t.steps.isEmpty { Text("\(t.steps.filter(\.done).count) / \(t.steps.count)").foregroundStyle(.secondary) }
            }
            ForEach(t.steps) { current in
                HStack(spacing: 8) {
                    Button {
                        store.update(id) { item in
                            if let i = item.steps.firstIndex(where: { $0.id == current.id }) { item.steps[i].done.toggle() }
                        }
                    } label: {
                        Image(systemName: current.done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(current.done ? Color.green : PlannerTheme.red)
                    }
                    TextField("子任务", text: Binding(get: { current.title }, set: { text in
                        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                        store.update(id) { item in
                            if let i = item.steps.firstIndex(where: { $0.id == current.id }) { item.steps[i].title = text }
                        }
                    })).textFieldStyle(.plain).strikethrough(current.done)
                        .focused($stepEdit, equals: current.id)
                    Button { store.promote(current, from: id) } label: { Image(systemName: "decrease.indent") }
                        .help("提升为独立待办 ⇧ Tab")
                    Button { store.update(id) { $0.steps.removeAll { $0.id == current.id } } }
                        label: { Image(systemName: "xmark") }.help("删除子任务")
                }.buttonStyle(.plain)
            }
            HStack(spacing: 7) {
                Image(systemName: "plus").foregroundStyle(PlannerTheme.red)
                TextField("添加子任务", text: $step).textFieldStyle(.plain).focused($stepFocused)
                    .onSubmit { insertStep() }
                if !step.isEmpty { Button("添加") { insertStep() } }
            }.frame(minHeight: 23)
        }
    }
    private func insertStep() {
        store.addStep(step, to: id)
        step = ""
        stepFocused = true
    }
    private func attachments(_ item: TodoItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("暂存资料", systemImage: "paperclip").font(.headline)
                Spacer()
                if !item.cargo.isEmpty { Button("在舱内查看") { open { store.onCargo?(item.cargo) } } }
                Button("选择资料") { picking = true }
                    .popover(isPresented: $picking) { picker }
            }
            if item.cargo.isEmpty {
                Text("拖入暂存舱里的资料，或点「选择资料」关联。").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(item.cargo, id: \.self) { cid in
                HStack {
                    if let entry = cargo.items.first(where: { $0.id == cid }) {
                        Button { open { store.onCargo?([cid]) } } label: {
                            Label(entry.name, systemImage: "doc").lineLimit(1)
                        }.buttonStyle(.plain)
                    } else { Text("资料已移除").foregroundStyle(.secondary) }
                    Spacer()
                    Button { store.update(id) { $0.cargo.removeAll { $0 == cid } } }
                        label: { Image(systemName: "xmark") }.buttonStyle(.plain).help("取消关联，保留资料")
                }
            }
        }.padding(9)
            .background(PlannerTheme.red.opacity(dragOver ? 0.14 : 0.045), in: RoundedRectangle(cornerRadius: 10))
            .onDrop(of: [TodoDrop.cargoType], isTargeted: $dragOver) { providers in
                TodoDrop.accept(providers, cargo: cargo) { ids in store.attach(ids, to: id) }
            }
    }
    private var picker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("搜索暂存资料", text: $search)
                Button("完成") { picking = false; search = "" }
            }
            if cargo.items.isEmpty { Text("暂存舱还是空的").foregroundStyle(.secondary) }
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(cargo.items.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { entry in
                        let chosen = store.item(id)?.cargo.contains(entry.id) == true
                        Button {
                            store.update(id) { task in
                                if chosen { task.cargo.removeAll { $0 == entry.id } }
                                else { task.cargo.append(entry.id) }
                            }
                        } label: {
                            HStack {
                                Image(systemName: chosen ? "checkmark.circle.fill" : "circle").foregroundStyle(PlannerTheme.red)
                                Text(entry.name).lineLimit(1).truncationMode(.middle)
                                Spacer()
                            }.padding(.vertical, 5).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }.padding(14).frame(width: 310, height: 238)
    }
}
