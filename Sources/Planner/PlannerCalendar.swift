import AppKit
import SwiftUI

@MainActor
struct PlannerCalendarView: View {
    @ObservedObject var store: PlannerStore
    @State private var editing: PlannerEntry?
    @State private var deleting: PlannerEntry?
    @State private var lastPick: Date?
    @State private var lastPickAt: TimeInterval = 0
    private var day: Date { store.selectedDay }
    private var mode: Int { store.calendarMode }
    private var c: Calendar { PlannerDates.calendar }
    private var period: String { ["月", "周", "天"][mode] }
    private func shift(_ count: Int) {
        let target: Calendar.Component = mode == 0 ? .month : (mode == 1 ? .weekOfYear : .day)
        if let next = c.date(byAdding: target, value: count, to: day) { store.selectedDay = next }
    }
    private func create(on date: Date, task: Bool = false, exact: Bool = false) {
        guard !store.blocked else { return }
        editing = PlannerEntry(title: "", date: exact ? date : PlannerDates.defaultTime(date), task: task)
    }
    private func pick(_ date: Date) {
        let now = ProcessInfo.processInfo.systemUptime
        // The first click can move an adjacent month or expand a row. A
        // second click at the same point still belongs to the original day.
        let twice = NSApp.currentEvent.map {
            ($0.type == .leftMouseUp || $0.type == .leftMouseDown) && $0.clickCount == 2
        } ?? false
        if let lastPick, (twice || lastPick == date), now - lastPickAt < NSEvent.doubleClickInterval,
           c.isDate(day, inSameDayAs: lastPick) {
            self.lastPick = nil
            create(on: lastPick)
            return
        }
        lastPickAt = now
        lastPick = date
        store.selectedDay = date
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text("日历").font(.title.bold())
                Spacer()
                Picker("视图", selection: $store.calendarMode) {
                    Text("月").tag(0)
                    Text("周").tag(1)
                    Text("日").tag(2)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 138).accessibilityIdentifier("calendar.view")
            }.controlSize(.large)
            PlannerStatus(store: store)
            HStack(spacing: 8) {
                PlannerMonthMenu(selection: $store.selectedDay).frame(minWidth: 126, alignment: .leading)
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    .help("上一" + period).accessibilityIdentifier("calendar.prev")
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    .help("下一" + period).accessibilityIdentifier("calendar.next")
                Button("今天") { store.selectedDay = .now }
                    .keyboardShortcut("t", modifiers: .command).accessibilityIdentifier("calendar.today")
                Spacer()
                if mode == 0 {
                    Button { store.weekExpanded.toggle() } label: {
                        Label(store.weekExpanded ? "收起选中周" : "展开选中周", systemImage: store.weekExpanded ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                } else if mode == 1 {
                    let week = PlannerDates.days(day, monthly: false)
                    if let first = week.first, let last = week.last {
                        Text("\(first.formatted(.dateTime.month(.twoDigits).day(.twoDigits))) – \(last.formatted(.dateTime.month(.twoDigits).day(.twoDigits)))")
                            .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            if mode == 0 {
                GeometryReader { geometry in
                    HStack(alignment: .top, spacing: 18) {
                        monthGrid
                        agenda.frame(width: min(318, max(218, (geometry.size.width - 18) * 0.395)))
                    }
                }
            } else {
                weekRow
                agenda
            }
        }
        .padding(24)
        .sheet(item: $editing) { e in
            PlannerEventEditor(store: store, draft: e)
        }
        .alert("删除这项日程？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { event in
            Button("取消", role: .cancel) { }
            Button("删除", role: .destructive) { store.removeEvent(event.id) }
        } message: { event in
            Text(event.cycle == .once ? "相关提醒将同时取消，保留关联的备忘录。" : "整个重复系列及其提醒都会移除。")
        }
    }
    private var monthGrid: some View {
        let dates = PlannerDates.days(day, monthly: true)
        let rows = dates.count/7
        return VStack(spacing: 8) {
            VStack(spacing: 0) {
                weekdays
                Divider().padding(.vertical, 6)
                GeometryReader { size in
                    let standard = size.size.height / CGFloat(rows)
                    let tallHeight = max(standard, min(112, size.size.height - CGFloat(rows-1)*34))
                    let plainHeight = (size.size.height-tallHeight)/CGFloat(rows-1)
                    VStack(spacing: 0) {
                        ForEach(0..<rows, id: \.self) { i in
                            let start = i * 7
                            let tall = store.weekExpanded && c.isDate(PlannerDates.week(day), inSameDayAs: dates[start])
                            HStack(spacing: 0) {
                                ForEach(0..<7, id: \.self) { j in
                                    cell(dates[start + j], tall: tall)
                                }
                            }.frame(height: store.weekExpanded ? (tall ? tallHeight : plainHeight) : standard)
                        }
                    }
                }
            }.padding(9)
                .background(.quaternary.opacity(0.29), in: RoundedRectangle(cornerRadius: 15))
            Text("双击日期添加日程，拖动单次日程可改期。")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var weekdays: some View {
        HStack(spacing: 0) {
            ForEach(PlannerDates.weekdays, id: \.self) { label in
                Text(label).font(.caption.weight(.medium))
                    .foregroundStyle(["六","日"].contains(label) ? PlannerTheme.red : Color.secondary)
                    .frame(maxWidth: .infinity)
            }
        }.frame(height: 22)
    }
    private var weekRow: some View {
        let days = PlannerDates.days(day, monthly: false)
        return VStack(spacing: 3) {
            weekdays
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { date in cell(date, tall: mode == 1) }
            }
        }.padding(8).frame(height: mode == 1 ? 132 : 83)
            .background(.quaternary.opacity(0.29), in: RoundedRectangle(cornerRadius: 14))
    }
    private func cell(_ date: Date, tall: Bool) -> some View {
        let selected = c.isDate(date, inSameDayAs: day)
        let active = mode != 0 || c.isDate(date, equalTo: day, toGranularity: .month)
        return PlannerDayCell(date: date, selected: selected, active: active, tall: tall, items: store.onDay(date)) {
            pick(date)
        } move: { id in
            store.move(id, to: date)
        }.contextMenu {
            Button("在这一天添加日程") { create(on: date) }.disabled(store.blocked)
            Button("在这一天添加待办") { create(on: date, task: true) }.disabled(store.blocked)
            Divider()
            Button("查看当天时间轴") { store.selectedDay = date; store.calendarMode = 2 }
        }
    }
    private var agenda: some View {
        let items = store.onDay(day)
        let empty = items.isEmpty && mode != 2
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                Text(PlannerDates.heading(day)).font(.headline).lineLimit(1)
                    .accessibilityIdentifier("calendar.agenda.date")
                Spacer(minLength: 0)
                Text("\(items.count) 项").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            Divider()
            if mode == 2 {
                timeline(items)
            } else if empty {
                Spacer(minLength: 0)
                HStack {
                    Spacer()
                    VStack(spacing: 12) {
                        CalendarPage(day: c.component(.day, from: day))
                        Text("这一天还没有安排").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 9) {
                        ForEach(items) { row($0) }
                    }
                }.id(c.startOfDay(for: day))
            }
            Button { create(on: day) } label: {
                Label("添加日程", systemImage: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: empty ? 132 : 176, height: 34)
                    .contentShape(Capsule())
            }
            .buttonStyle(ScheduleButtonStyle())
            .disabled(store.blocked)
            .help("在选中日期添加日程（⌘N）")
            .accessibilityIdentifier("calendar.add")
            .keyboardShortcut("n", modifiers: [.command])
            .frame(maxWidth: .infinity)
            if empty { Spacer(minLength: 0) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func timeline(_ items: [PlannerEntry]) -> some View {
        let timed = Dictionary(grouping: items.filter { !$0.allDay }) { c.component(.hour, from: $0.occurrence(on: day) ?? $0.date) }
        let allDay = items.filter(\.allDay)
        let firstHour = timed.keys.min() ?? (c.isDateInToday(day) ? c.component(.hour, from: .now) : 8)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(allDay) { row($0) }
                    ForEach(0..<24, id: \.self) { hour in
                        HStack(alignment: .top, spacing: 12) {
                            Text(String(format: "%02d:00", hour)).monospacedDigit()
                                .font(.callout).foregroundStyle(.secondary).padding(.top, 8)
                            VStack(spacing: 5) {
                                ForEach(timed[hour] ?? []) { row($0) }
                                Button {
                                    if let date = c.date(bySettingHour: hour, minute: 0, second: 0, of: day) {
                                        create(on: date, exact: true)
                                    }
                                } label: {
                                    HStack {
                                        Rectangle().fill(.quaternary).frame(height: 1)
                                        Image(systemName: "plus.circle").foregroundStyle(.secondary)
                                    }.frame(height: 28).contentShape(Rectangle())
                                }.buttonStyle(.plain).disabled(store.blocked)
                                    .help(String(format: "在 %02d:00 添加日程", hour))
                            }
                        }.id(hour)
                    }
                }
            }
            .onChange(of: c.startOfDay(for: day), initial: true) { _, _ in
                if allDay.isEmpty { proxy.scrollTo(max(0, firstHour - 1), anchor: .top) }
                else { proxy.scrollTo(0, anchor: .bottom) }
            }
        }
    }
    @ViewBuilder private func row(_ event: PlannerEntry) -> some View {
        if event.cycle == .once {
            eventCard(event).draggable("02-plan-" + event.id.uuidString)
        } else {
            eventCard(event)
        }
    }
    private func eventCard(_ e: PlannerEntry) -> some View {
        let when = e.occurrence(on: day) ?? e.date
        let color = PlannerTheme.color(e.category)
        let done = e.isDone(when)
        return HStack(alignment: .top, spacing: 8) {
            Button { store.toggle(e.id, on: day) } label: {
                Image(systemName: done ? "checkmark.circle.fill" : e.task ? "square" : "circle")
                    .font(.system(size: 15)).foregroundStyle(color).frame(width: 20, height: 20).contentShape(Rectangle())
            }.help(done ? "恢复" : "标为完成").buttonStyle(.plain)
            Button { editing = e } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(e.allDay ? "全天" : (e.task ? "截止 " : "") + PlannerDates.time(when)).font(.caption.monospacedDigit())
                        if !e.offsets.isEmpty { Image(systemName: "bell").font(.caption) }
                        if e.cycle != .once { Image(systemName: "repeat").font(.caption) }
                    }.foregroundStyle(.secondary)
                    Text(e.title).lineLimit(3).strikethrough(done).multilineTextAlignment(.leading)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help("编辑日程")
            Menu {
                Button("编辑") { editing = e }
                if e.cycle == .once {
                    Menu("改期到") {
                        Button("今天") { _ = store.move(e.id, to: .now) }
                        Button("明天") { if let d = c.date(byAdding: .day, value: 1, to: .now) { _ = store.move(e.id, to: d) } }
                        Button("推迟一周") { if let d = c.date(byAdding: .day, value: 7, to: when) { _ = store.move(e.id, to: d) } }
                    }
                }
                if let id = e.noteID, let show = store.onShowNotes {
                    Button("查看原备忘") { store.selectedNote = id; show() }
                }
                if let link = e.link { Button("打开资料") { store.openLink(link) } }
                Divider()
                Button("删除", role: .destructive) { deleting = e }
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多操作")
        }.padding(11).opacity(done ? 0.68 : 1).background(color.opacity(0.085), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct ScheduleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(.white)
            .background(
                LinearGradient(colors: [Color(red: 0.86, green: 0.30, blue: 0.37), PlannerTheme.red],
                               startPoint: .top, endPoint: .bottom), in: Capsule()
            )
            .shadow(color: PlannerTheme.red.opacity(configuration.isPressed ? 0.05 : 0.18), radius: 4, y: 2)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

private struct CalendarPage: View {
    let day: Int
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(PlannerTheme.red.opacity(0.15))
                .frame(width: 48, height: 46).rotationEffect(.degrees(-11)).offset(x: -3, y: 1)
            VStack(spacing: 0) {
                Rectangle().fill(PlannerTheme.red).frame(height: 12)
                Text(String(day)).font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(PlannerTheme.red).frame(maxHeight: .infinity)
            }
            .frame(width: 47, height: 46)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(PlannerTheme.red.opacity(0.26)))
            .overlay(alignment: .top) {
                HStack(spacing: 17) {
                    ForEach(0..<2, id: \.self) { _ in
                        Capsule().fill(Color(nsColor: .windowBackgroundColor)).frame(width: 4, height: 10)
                            .overlay(Capsule().strokeBorder(PlannerTheme.red.opacity(0.24)))
                    }
                }.offset(y: -3)
            }
            Image(systemName: "sparkle").font(.system(size: 15)).foregroundStyle(.orange).offset(x: 32, y: -13)
            Image(systemName: "sparkle").font(.system(size: 10)).foregroundStyle(PlannerTheme.red.opacity(0.7)).offset(x: -35, y: 9)
        }.frame(width: 86, height: 55).accessibilityHidden(true)
    }
}

private struct PlannerDayCell: View {
    let date: Date
    let selected: Bool
    let active: Bool
    let tall: Bool
    let items: [PlannerEntry]
    let pick: () -> Void
    let move: (UUID) -> Bool
    @State private var hovered = false
    @State private var targeted = false
    var body: some View {
        let today = PlannerDates.calendar.isDateInToday(date)
        let day = PlannerDates.calendar.component(.day, from: date)
        let fill = selected || targeted ? PlannerTheme.red.opacity(0.11) : hovered ? Color.primary.opacity(0.065) : .clear
        Button(action: pick) {
            VStack(spacing: 3) {
                Text(String(day)).font(.system(size: 15, weight: selected || today ? .bold : .regular, design: .rounded))
                    .foregroundStyle(selected ? Color.white : today ? PlannerTheme.red : Color.primary)
                    .frame(width: 26, height: 26)
                    .background(selected ? PlannerTheme.red : .clear, in: Circle())
                    .overlay(Circle().stroke(today && !selected ? PlannerTheme.red : .clear))
                HStack(spacing: 2) {
                    ForEach(items.prefix(3)) { e in
                        Circle().fill(PlannerTheme.color(e.category)).frame(width: 4, height: 4)
                    }
                }.frame(height: 4)
                if tall {
                    VStack(spacing: 2) {
                        ForEach(items.prefix(2)) { e in
                            Text(e.title).lineLimit(1).font(.system(size: 10)).frame(maxWidth: .infinity)
                                .padding(.vertical, 2).background(PlannerTheme.color(e.category).opacity(0.16), in: RoundedRectangle(cornerRadius: 3))
                        }
                    }.frame(height: 36, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(active ? 1 : 0.43)
            .background(fill, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(targeted ? PlannerTheme.red : .clear))
            .padding(1.5).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .onHover { hovered = $0 }
            .accessibilityLabel(PlannerDates.heading(date) + "，\(items.count) 项")
            .accessibilityIdentifier("calendar.day." + PlannerDates.dayID(date))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help("\(PlannerDates.heading(date)) · \(items.count) 项")
            .dropDestination(for: String.self) { strings, _ in
                guard let token = strings.first, token.hasPrefix("02-plan-"),
                      let id = UUID(uuidString: String(token.dropFirst(8))) else { return false }
                return move(id)
            } isTargeted: { targeted = $0 }
    }
}

@MainActor struct PlannerEventEditor: View {
    @ObservedObject var store: PlannerStore
    @State var draft: PlannerEntry
    @Environment(\.dismiss) var dismiss
    @FocusState private var editingTitle: Bool
    @State private var link = ""
    @State private var timeValid = true
    private var cleanTitle: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanLink: String { link.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var linkAllowed: Bool {
        if cleanLink.isEmpty { return true }
        guard let url = URL(string: cleanLink) else { return false }
        return ["https","http","file","codex"].contains(url.scheme?.lowercased() ?? "")
    }
    private var canSave: Bool {
        !cleanTitle.isEmpty && linkAllowed && !store.blocked && (draft.allDay || timeValid)
    }
    private var summary: String {
        let date = PlannerDates.heading(draft.date)
        let clock = draft.allDay ? "全天" : timeValid ? PlannerDates.time(draft.date) : "时间有误"
        return date + "   " + clock
    }
    private func save() {
        guard canSave else { return }
        let old = store.event(draft.id)
        draft.title = cleanTitle
        if draft.noteID == nil { draft.link = cleanLink.isEmpty ? nil : URL(string: cleanLink) }
        if old?.date != draft.date, let minute = Calendar.current.dateInterval(of: .minute, for: draft.date) { draft.date = minute.start }
        store.save(draft)
        // Opening a recurring item on a later day to edit its label should
        // not drop the user back at the original start of the series.
        if old?.date != draft.date || draft.occurrence(on: store.selectedDay) == nil {
            store.selectedDay = draft.date
        }
        dismiss()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(store.event(draft.id) == nil ? "添加日程" : "编辑日程").font(.title2.bold())
                Spacer()
                Picker("类型", selection: $draft.task) {
                    Text("日程").tag(false)
                    Text("待办").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 126)
            }
            TextField(draft.task ? "待办内容" : "日程标题", text: $draft.title)
                .focused($editingTitle).textFieldStyle(.roundedBorder).controlSize(.large)
                .disabled(draft.noteID != nil).accessibilityIdentifier("calendar.editor.title")
            HStack(alignment: .top, spacing: 18) {
                PlannerDateChooser(selection: $draft.date)
                    .padding(12).background(.quaternary.opacity(0.36), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(draft.task ? "截止时间" : "时间").font(.headline)
                        Spacer()
                        Toggle("全天", isOn: $draft.allDay).toggleStyle(.switch).controlSize(.small)
                            .onChange(of: draft.allDay) { _, _ in timeValid = true }
                    }
                    if draft.allDay {
                        Text("全天日程在当天上午 9 点提醒。").foregroundStyle(.secondary).font(.callout)
                            .frame(height: 46, alignment: .leading)
                    } else { PlannerTimeChooser(selection: $draft.date, valid: $timeValid) }
                    HStack(spacing: 12) {
                        Picker("重复", selection: $draft.cycle) {
                            ForEach(PlannerEntry.Cycle.allCases, id: \.self) { cycle in Text(cycle.rawValue).tag(cycle) }
                        }
                        Picker("分类", selection: $draft.category) {
                            ForEach(0..<4, id: \.self) { index in Text(PlannerTheme.names[index]).tag(index) }
                        }
                    }
                    if draft.cycle != .once {
                        Text("编辑或删除将应用于整个系列。").font(.caption).foregroundStyle(.secondary)
                    }
                    Divider().padding(.vertical, 3)
                    HStack {
                        Text("提前提醒").font(.headline)
                        Spacer()
                        Button("不提醒") { draft.offsets = [] }.buttonStyle(.link).disabled(draft.offsets.isEmpty)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 6) {
                        ForEach([0,5,10,15,30,60,120,1440], id: \.self) { minutes in
                            reminder(minutes)
                        }
                    }
                    Text("可多选。桌宠运行时在本机提醒。").font(.caption).foregroundStyle(.secondary)
                }.frame(width: 252)
            }
            if draft.noteID == nil {
                HStack {
                    TextField("关联网址或文件（可选）", text: $link)
                    Button("选取文件…") {
                        let picker = NSOpenPanel()
                        picker.canChooseDirectories = true
                        if picker.runModal() == .OK, let url = picker.url { link = url.absoluteString }
                    }
                }
                if !linkAllowed { Text("请使用完整的网址或选择本地文件。").font(.caption).foregroundStyle(.red) }
            } else { Text("标题与资料跟随原备忘更新。").font(.caption).foregroundStyle(.secondary) }
            Divider()
            HStack {
                Label(summary, systemImage: "calendar").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction).accessibilityIdentifier("calendar.editor.cancel")
                Button("保存", action: save).buttonStyle(.borderedProminent).tint(PlannerTheme.red)
                    .keyboardShortcut(.defaultAction).disabled(!canSave).accessibilityIdentifier("calendar.editor.save")
            }.controlSize(.large)
        }.padding(22).frame(width: 620).tint(PlannerTheme.red).environment(\.locale, Locale(identifier: "zh_CN"))
            .onAppear { link = draft.link?.absoluteString ?? ""; editingTitle = draft.noteID == nil }
    }
    private func reminder(_ m: Int) -> some View {
        let label = m == 0 ? "准时" : m == 1440 ? "前一天" : m >= 60 ? "\(m / 60) 小时" : "\(m) 分"
        let selected = draft.offsets.contains(m)
        return Button {
            if selected { draft.offsets.remove(m) } else { draft.offsets.insert(m) }
        } label: {
            Text(label).font(.system(size: 12)).frame(maxWidth: .infinity).frame(height: 26)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? PlannerTheme.red : Color.secondary.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
