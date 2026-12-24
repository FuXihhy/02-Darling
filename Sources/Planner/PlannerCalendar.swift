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
    @StateObject private var slide = CalendarSlide()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragging = false
    @State private var dragAxis: Bool?
    @State private var draggedMouseUp: TimeInterval?
    private func shift(_ pan: CalendarPan) {
        guard editing == nil, deleting == nil else { return }
        lastPick = nil
        slide.receive(pan, store: store, reduceMotion: reduceMotion)
    }
    private func drag(_ translation: CGSize, ending: Bool) {
        let dx = translation.width, dy = translation.height
        if dragAxis == nil && max(abs(dx), abs(dy)) > min(abs(dx), abs(dy)) * 1.15 {
            dragAxis = abs(dy) > abs(dx)
        }
        guard let vertical = dragAxis else { return }
        shift(CalendarPan(vertical: vertical, distance: vertical ? dy : dx, released: ending))
        if ending {
            dragAxis = nil
            draggedMouseUp = NSApp.currentEvent?.timestamp
        }
    }
    private func dateSurface<V: View>(_ content: V) -> some View {
        content
            .contentShape(Rectangle())
            .background(CalendarPagingArea(vertical: true, mode: mode, page: shift))
            .simultaneousGesture(DragGesture(minimumDistance: 10)
                .updating($dragging) { _, moving, _ in moving = true }
                .onChanged { drag($0.translation, ending: false) }
                .onEnded { drag($0.translation, ending: true) })
            .onChange(of: dragging) { _, active in
                if !active, dragAxis != nil {
                    dragAxis = nil
                    shift(CalendarPan(vertical: false, distance: 0, released: true, cancelled: true))
                }
            }
    }
    private func create(on date: Date, task: Bool = false, exact: Bool = false) {
        guard !store.blocked else { return }
        editing = PlannerEntry(title: "", date: exact ? date : PlannerDates.defaultTime(date), task: task)
    }
    private func pick(_ date: Date) {
        // A date button can stay beneath the pointer as the grid moves.
        // Exclude just the release that ended this drag, never the next tap.
        if dragging || dragAxis != nil { return }
        if let up = NSApp.currentEvent, up.type == .leftMouseUp, up.timestamp == draggedMouseUp { return }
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
                Button { shift(.page(-1)) } label: { Image(systemName: "chevron.left") }
                    .help("上一" + period).accessibilityIdentifier("calendar.prev")
                Button { shift(.page(1)) } label: { Image(systemName: "chevron.right") }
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
                        dateSurface(monthGrid)
                        agenda.frame(width: min(318, max(218, (geometry.size.width - 18) * 0.395)))
                    }
                }
            } else {
                dateSurface(weekRow)
                agenda
            }
        }
        .padding(24)
        .onChange(of: mode) { _,_ in slide.clear(); dragAxis = nil; lastPick = nil }
        .onChange(of: day) { _, new in
            if let pair = slide.pair, new != pair.to || !slide.settling { slide.clear() }
        }
        .onChange(of: editing?.id) { _,_ in slide.clear() }
        .onChange(of: reduceMotion) { _,_ in slide.clear() }
        .onDisappear { slide.clear() }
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
    private func monthRow(_ monday: Date, selected: Date) -> some View {
        let tall = store.weekExpanded && PlannerDates.week(selected) == monday
        return HStack(spacing: 0) {
            ForEach(PlannerDates.days(monday, monthly: false), id: \.self) { date in
                cell(date, selectedDay: selected, tall: tall)
            }
        }
    }

    private func monthRows(_ page: Date, joining pair: CalendarSlide.Pair?) -> some View {
        GeometryReader { size in
            let rows = CalendarWeekFrame.rows(page, pair: pair, expanded: store.weekExpanded, size: size.size)
            ZStack(alignment: .topLeading) {
                ForEach(rows) { row in
                    CalendarWeekOffset(position: slide.position, row: row,
                        content: monthRow(row.monday, selected: row.displayedMonth),
                        alternate: row.alternate.map { monthRow(row.monday, selected: $0) })
                        .allowsHitTesting(row.displayedMonth == day)
                        .accessibilityHidden(row.displayedMonth != day)
                        .transition(.identity)
                }
            }
        }.clipped().contentShape(Rectangle())
    }

    private var monthGrid: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                weekdayHeader
                Divider().padding(.vertical, 6)
                // Move the whole month in one pass. Only vertical travel
                // needs individual row offsets for a shared boundary week.
                if slide.pair?.vertical == false {
                    CalendarLane(day: day, slide: slide, gap: 10) { page in
                        monthRows(page, joining: nil)
                    }
                } else {
                    monthRows(day, joining: slide.pair?.mode == 0 ? slide.pair : nil)
                }
            }.padding(9)
                .background(.quaternary.opacity(0.29), in: RoundedRectangle(cornerRadius: 15))
            Text("滑动翻月 · 双击添加 · 拖动改期 · ✓ 已完成")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    // Pin the weekday header on vertical travel and keep it over the
    // corresponding dates when the columns move sideways.
    @ViewBuilder private var weekdayHeader: some View {
        if slide.pair?.vertical == false {
            CalendarLane(day: day, slide: slide, gap: mode == 0 ? 10 : 8) { _ in weekdays }
                .frame(height: 22)
        } else { weekdays }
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
        VStack(spacing: 3) {
            weekdayHeader
            CalendarLane(day: day, slide: slide, gap: 8) { date in
                HStack(spacing: 0) {
                    ForEach(PlannerDates.days(date, monthly: false), id: \.self) {
                        cell($0, selectedDay: date, tall: mode == 1)
                    }
                }
            }
        }.padding(8).frame(height: mode == 1 ? 132 : 83)
            .background(.quaternary.opacity(0.29), in: RoundedRectangle(cornerRadius: 14))
    }
    private func cell(_ date: Date, selectedDay day: Date, tall: Bool) -> some View {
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
    // Never build the neighbouring agenda during a preview. A cancelled
    // gesture therefore keeps the same scroll view and the same scroll offset.
    private func agendaContent<ID: Hashable, Content: View>(_ key: ID, @ViewBuilder _ content: () -> Content) -> some View {
        let paging = slide.settling && slide.pair?.to == day && !reduceMotion
        return ZStack(alignment: .topLeading) {
            content()
                .id(key)
                .transition(.modifier(active: AgendaFade(level: 0), identity: AgendaFade(level: 1)))
        }
        .animation(paging ? .linear(duration: 0.20) : nil, value: key)
    }

    private var agenda: some View {
        let selected = c.startOfDay(for: day)
        let items = store.onDay(selected)
        let empty = items.isEmpty && mode != 2
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                agendaContent(selected) {
                    Text(PlannerDates.heading(selected)).font(.headline).lineLimit(1)
                        .accessibilityIdentifier("calendar.agenda.date")
                }
                Spacer(minLength: 0)
                agendaContent(items.count) {
                    Text("\(items.count) 项").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Divider()
            // Keep the add button still unless switching between an empty
            // day and a list, when the two layouts need to fade as a unit.
            agendaContent(empty) {
                VStack(spacing: 11) {
                    if empty { Spacer(minLength: 0) }
                    agendaContent(selected) {
                        if mode == 2 {
                            timeline(items, on: selected)
                        } else if empty {
                            VStack(spacing: 12) {
                                CalendarPage(day: c.component(.day, from: selected))
                                Text("这一天还没有安排").font(.callout).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity)
                        } else {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 9) {
                                    ForEach(items) { row($0, on: selected) }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: empty ? nil : .infinity, alignment: .topLeading)
                    .clipped()
                    Button { create(on: store.selectedDay) } label: {
                        Label("添加日程", systemImage: "plus")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: empty ? 132 : 176, height: 34)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(ScheduleButtonStyle())
                    .disabled(store.blocked)
                    .help("在选中日期添加日程（⌘N）")
                    .accessibilityIdentifier("calendar.add")
                    .keyboardShortcut("n", modifiers: .command)
                    .frame(maxWidth: .infinity)
                    if empty { Spacer(minLength: 0) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .background(CalendarPagingArea(vertical: false, mode: mode, page: shift))
    }
    private func timeline(_ items: [PlannerEntry], on day: Date) -> some View {
        let timed = Dictionary(grouping: items.filter { !$0.allDay }) { c.component(.hour, from: $0.occurrence(on: day) ?? $0.date) }
        let allDay = items.filter(\.allDay)
        let firstHour = timed.keys.min() ?? (c.isDateInToday(day) ? c.component(.hour, from: .now) : 8)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(allDay) { row($0, on: day) }
                    ForEach(0..<24, id: \.self) { hour in
                        HStack(alignment: .top, spacing: 12) {
                            Text(String(format: "%02d:00", hour)).monospacedDigit()
                                .font(.callout).foregroundStyle(.secondary).padding(.top, 8)
                            VStack(spacing: 5) {
                                ForEach(timed[hour] ?? []) { row($0, on: day) }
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
    @ViewBuilder private func row(_ event: PlannerEntry, on day: Date) -> some View {
        if event.cycle == .once {
            eventCard(event, on: day).draggable("02-plan-" + event.id.uuidString)
        } else {
            eventCard(event, on: day)
        }
    }
    private func eventCard(_ e: PlannerEntry, on day: Date) -> some View {
        let when = e.occurrence(on: day) ?? e.date
        let color = PlannerTheme.color(e.category)
        let done = e.isDone(when)
        let clock = e.allDay ? "全天" : (e.task ? "截止 " : "") + PlannerDates.time(when)
        let time = clock + (e.cycle == .once ? "" : "，" + e.cycle.rawValue) + (e.offsets.isEmpty ? "" : "，有提醒")
        return HStack(alignment: .top, spacing: 8) {
            Button { store.toggle(e.id, on: day) } label: {
                Image(systemName: done ? "checkmark.circle.fill" : e.task ? "square" : "circle")
                    .font(.system(size: 15)).foregroundStyle(color).frame(width: 20, height: 24).contentShape(Rectangle())
            }.help(done ? "恢复" : "标为完成").buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 0) {
                // Keep the actions beside the time. The title gets the full
                // line below them, with no edit target behind either action.
                HStack(spacing: 6) {
                    Button { editing = e } label: {
                        HStack(spacing: 6) {
                            Text(clock).font(.caption.monospacedDigit()).lineLimit(1)
                            if !e.offsets.isEmpty { Image(systemName: "bell").font(.caption) }
                            if e.cycle != .once { Image(systemName: "repeat").font(.caption) }
                        }.foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).help("编辑日程").focusable(false).accessibilityHidden(true)
                    if let link = e.link {
                        ResourceButton { store.openLink(link) }
                            .accessibilityHint(e.title)
                    }
                    eventMenu(e, when: when)
                }
                Button { editing = e } label: {
                    Text(e.title).lineLimit(3).strikethrough(done).multilineTextAlignment(.leading)
                        .padding(.top, 3).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).help("编辑日程").accessibilityValue(time)
            }
        }.padding(.horizontal, 11).padding(.top, 8).padding(.bottom, 10)
            .opacity(done ? 0.68 : 1).background(color.opacity(0.085), in: RoundedRectangle(cornerRadius: 10))
    }

    private func eventMenu(_ e: PlannerEntry, when: Date) -> some View {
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
    }
}

private struct ResourceButton: View {
    let open: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false

    var body: some View {
        let dark = scheme == .dark
        let shape = RoundedRectangle(cornerRadius: 7.5)
        let ink = dark ? Color(red: 1, green: 0.76, blue: 0.79) : Color(red: 0.65, green: 0.15, blue: 0.24)
        let fill = dark ? (hovered ? 0.20 : 0.10) : (hovered ? 1 : 0.86)
        return Button(action: open) {
            HStack(spacing: 1) {
                StreliziaMark(size: 21)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(ink).frame(width: 10, height: 10).offset(y: -1)
            }
            .frame(width: 40, height: 24)
            .background(.white.opacity(fill), in: shape)
            .overlay(shape.strokeBorder(ink.opacity(hovered ? 0.55 : 0.20), lineWidth: hovered ? 1 : 0.65))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help("打开资料")
        .accessibilityLabel("打开资料")
        .accessibilityIdentifier("calendar.openResource")
    }
}

/// Fade out in the first half, then fade in. Text from different dates
/// never shares a readable frame, even in a fast reversal.
private struct AgendaFade: AnimatableModifier {
    var level: Double
    var animatableData: Double {
        get { level }
        set { level = newValue }
    }
    func body(content: Content) -> some View {
        let t = min(1, max(0, 2 * level - 1))
        return content.opacity(t * t * (3 - 2 * t))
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
    @Environment(\.colorScheme) private var scheme
    private func done(_ e: PlannerEntry) -> Bool {
        guard let occurrence = e.occurrence(on: date) else { return false }
        return e.isDone(occurrence)
    }
    @ViewBuilder private func markers(_ complete: Int) -> some View {
        let visible = items.count > 3 ? 2 : items.count
        let open = min(items.count - complete, complete > 0 ? visible - 1 : visible)
        HStack(spacing: 2) {
            ForEach(items.filter { !done($0) }.prefix(open)) { e in
                Circle().fill(PlannerTheme.color(e.category)).frame(width: 4, height: 4)
            }
            ForEach(0..<(visible - open), id: \.self) { _ in
                Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(scheme == .dark
                        ? Color(red: 0.39, green: 0.85, blue: 0.69)
                        : Color(red: 0.086, green: 0.463, blue: 0.341))
                    .frame(width: 9, height: 8)
            }
            if items.count > visible {
                Text("+\(items.count - visible)").font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
        }.frame(height: 8)
    }
    var body: some View {
        let complete = items.filter(done).count
        let summary = "\(PlannerDates.heading(date)) · \(items.count) 项" + (complete == 0 ? "" : " · 已完成 \(complete) 项")
        let today = PlannerDates.calendar.isDateInToday(date)
        let day = PlannerDates.calendar.component(.day, from: date)
        let fill = selected || targeted ? PlannerTheme.red.opacity(0.11) : hovered ? Color.primary.opacity(0.065) : .clear
        Button(action: pick) {
            VStack(spacing: 1) {
                Text(String(day)).font(.system(size: 15, weight: selected || today ? .bold : .regular, design: .rounded))
                    .foregroundStyle(selected ? Color.white : today ? PlannerTheme.red : Color.primary)
                    .frame(width: 26, height: 26)
                    .background(selected ? PlannerTheme.red : .clear, in: Circle())
                    .overlay(Circle().stroke(today && !selected ? PlannerTheme.red : .clear))
                markers(complete)
                if tall {
                    VStack(spacing: 2) {
                        ForEach(items.prefix(2)) { e in
                            Text(e.title).strikethrough(done(e)).lineLimit(1).font(.system(size: 10)).frame(maxWidth: .infinity)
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
            .accessibilityLabel(summary)
            .accessibilityIdentifier("calendar.day." + PlannerDates.dayID(date))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(summary)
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
    @State private var clock = Date.now
    private var cleanTitle: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanLink: String { link.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var linkAllowed: Bool { draft.noteID != nil || cleanLink.isEmpty || PlannerLink.url(cleanLink) != nil }
    private var plan: CalendarDraft {
        CalendarDraft(draft, original: store.event(draft.id), now: clock)
    }
    private var canSave: Bool {
        !cleanTitle.isEmpty && linkAllowed && !store.blocked && (draft.allDay || timeValid)
    }
    private var allDayHint: String {
        if draft.offsets.isEmpty { return "全天日程 · 不提醒" }
        if plan.past { return "全天日程 · 当天 09:00 已过" }
        if draft.cycle == .once && !plan.expired.isEmpty { return "全天日程 · 按当天 09:00 计算提醒" }
        if draft.offsets == [1440] { return "前一天 09:00 提醒" }
        if draft.offsets == [0] { return "当天 09:00 提醒" }
        if draft.offsets == [0, 1440] { return "前一天和当天 09:00 提醒" }
        return "提前量从当天 09:00 倒推。"
    }
    private var summary: String {
        let first = plan.first
        let date = PlannerDates.heading(first)
        let time = draft.allDay ? "全天" : timeValid ? PlannerDates.time(first) : "时间有误"
        let prefix = draft.cycle == .once ? "" : "首次  "
        let year = Calendar.current.isDate(first, equalTo: clock, toGranularity: .year) ? "" :
            "\(Calendar.current.component(.year, from: first)) 年 "
        return prefix + year + date + "   " + time
    }
    private func save() {
        guard canSave else { return }
        let old = store.event(draft.id)
        let now = Date()
        let fresh = CalendarDraft(draft, original: old, now: now)
        // A deadline may have passed during a sleep or while the editor was
        // open. Show the revised action before accepting a record-only save.
        guard fresh.entry.offsets == plan.entry.offsets, fresh.recordOnly == plan.recordOnly else {
            clock = now
            return
        }
        var entry = fresh.entry
        entry.title = cleanTitle
        if entry.noteID == nil { entry.link = PlannerLink.url(cleanLink) }
        store.save(entry, now: now)
        store.selectedDay = entry.selection(afterEditing: old, from: store.selectedDay)
        dismiss()
    }
    private var pastNotice: some View {
        let next = CalendarDraft.suggestedDate(after: clock, allDay: draft.allDay)
        let day = Calendar.current.isDate(clock, inSameDayAs: next) ? "今天" : "明天"
        let keep = plan.preservesSchedule && !draft.offsets.isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            Label("提醒时间已过", systemImage: "clock.badge.exclamationmark")
                .font(.callout.weight(.semibold))
            Text(keep ? "原有提醒状态将保留。" : "仅作记录，不会补发提醒。")
                .font(.caption).foregroundStyle(.secondary)
            Button(draft.allDay ? "移到明天" : "移到\(day) \(PlannerDates.time(next))") {
                draft.date = next
            }.buttonStyle(.link).accessibilityIdentifier("calendar.editor.future")
        }
        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
        .background(PlannerTheme.red.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
    }
    @ViewBuilder private var reminderHint: some View {
        if draft.cycle != .once && !plan.expired.isEmpty {
            Text("已过的提醒不补发，后续照常提醒。")
        } else if draft.cycle == .once && !plan.expired.isEmpty {
            if plan.recordOnly {
                HStack {
                    Text("所选提醒时间已过。")
                    Button("改为准时") { draft.offsets = [0] }.buttonStyle(.link)
                        .foregroundStyle(Color(nsColor: .linkColor))
                        .accessibilityIdentifier("calendar.editor.ontime")
                }
            } else {
                Text(plan.preservesSchedule ? "原有提醒状态将保留。" : "仅保留还未到时的提醒。")
            }
        } else {
            Text("可多选。错过的提醒会在打开或唤醒时汇总。")
        }
    }
    var body: some View {
        let plan = self.plan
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
                        Text(allDayHint).foregroundStyle(.secondary).font(.callout)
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
                        let skipsWeekend = !Calendar.current.isDate(plan.first, inSameDayAs: draft.date)
                        Text(skipsWeekend ? "跳过周末，从 \(PlannerDates.heading(plan.first)) 开始。" : "编辑或删除将应用于整个系列。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Divider().padding(.vertical, 3)
                    HStack {
                        Text("提前提醒").font(.headline)
                        Spacer()
                        if !plan.past || (plan.preservesSchedule && !draft.offsets.isEmpty) {
                            Button("不提醒") { draft.offsets = [] }.buttonStyle(.link).disabled(draft.offsets.isEmpty)
                        }
                    }
                    if plan.past && (draft.allDay || timeValid) {
                        pastNotice
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 6) {
                            ForEach([0,5,10,15,30,60,120,1440], id: \.self) { minutes in
                                reminder(minutes, first: plan.first)
                            }
                        }
                        reminderHint.font(.caption).foregroundStyle(.secondary)
                    }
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
            } else { Text("标题与资料跟随原备忘更新。").font(.caption).foregroundStyle(.secondary) }
            Divider()
            HStack {
                if linkAllowed {
                    Label(summary, systemImage: "calendar").foregroundStyle(.secondary).monospacedDigit()
                } else {
                    Label("请填写含域名的完整网址，或选择本地文件。", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red).font(.callout)
                }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction).accessibilityIdentifier("calendar.editor.cancel")
                Button(plan.recordOnly && (draft.allDay || timeValid) ? "仅作记录" : "保存", action: save).buttonStyle(.borderedProminent).tint(PlannerTheme.red)
                    .keyboardShortcut(.defaultAction).disabled(!canSave).accessibilityIdentifier("calendar.editor.save")
            }.controlSize(.large)
        }.padding(22).frame(width: 620).tint(PlannerTheme.red).environment(\.locale, Locale(identifier: "zh_CN"))
            .onAppear { link = draft.link?.absoluteString ?? ""; editingTitle = draft.noteID == nil }
            .task {
                while !Task.isCancelled {
                    let now = Date.now
                    clock = now
                    let boundary = Calendar.current.dateInterval(of: .minute, for: now)?.end
                    do { try await Task.sleep(for: .seconds(boundary?.timeIntervalSince(now) ?? 60)) }
                    catch { return }
                }
            }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
                clock = .now
            }
    }
    private func reminder(_ m: Int, first: Date) -> some View {
        let label = m == 0 ? "准时" : m == 1440 ? "前一天" : m >= 60 ? "\(m / 60) 小时" : "\(m) 分"
        let selected = draft.offsets.contains(m)
        let elapsed = draft.cycle == .once && draft.trigger(for: first, offset: m, calendar: .current) <= clock
        return Button {
            if selected { draft.offsets.remove(m) } else { draft.offsets.insert(m) }
        } label: {
            Text(label).strikethrough(elapsed && selected).font(.system(size: 12)).frame(maxWidth: .infinity).frame(height: 26)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? PlannerTheme.red : Color.secondary.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            .disabled(elapsed && !selected).opacity(elapsed ? 0.55 : 1)
            .help(elapsed ? "这个提醒时间已过" : label)
    }
}
