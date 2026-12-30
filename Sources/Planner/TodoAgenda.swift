import SwiftUI

/// A read-through view of the calendar. A recurring series contributes one row,
/// identified by its original event ID. Only its displayed occurrence is checked.
struct TodoAgendaDay: Identifiable {
    struct Row: Identifiable {
        let entry: PlannerEntry
        let occurrence: Date
        var id: UUID { entry.id }
        var done: Bool { entry.isDone(occurrence) }

        @MainActor func toggle(in planner: PlannerStore) {
            planner.toggle(id, on: occurrence)
            planner.flush()
        }
    }

    let id: Date
    let rows: [Row]

    @MainActor static func days(_ events: [PlannerEntry], matching query: String, now: Date) -> [Self] {
        let calendar = PlannerDates.calendar
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var grouped = [Date: [Row]]()
        for event in events {
            let when = TodoStore.occurrence(event, at: now, calendar: calendar)
            let day = calendar.startOfDay(for: when)
            if !term.isEmpty && !event.title.localizedCaseInsensitiveContains(term)
                && !PlannerDates.dayID(day).contains(term)
                && !dayLabel(day, now: now).localizedCaseInsensitiveContains(term) { continue }
            grouped[day, default: []].append(Row(entry: event, occurrence: when))
        }
        return grouped.keys.sorted().map { day in
            let sorted = (grouped[day] ?? []).sorted {
                if $0.entry.allDay != $1.entry.allDay { return $0.entry.allDay }
                return $0.occurrence < $1.occurrence
            }
            return Self(id: day, rows: sorted)
        }
    }

    static func dayLabel(_ date: Date, now: Date) -> String {
        let cal = PlannerDates.calendar
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day
        let prefix: String
        switch days {
        case 0: prefix = "今天  "
        case 1: prefix = "明天  "
        case -1: prefix = "昨天  "
        default: prefix = ""
        }
        let year = cal.isDate(now, equalTo: date, toGranularity: .year) ? "" : "\(cal.component(.year, from: date)) 年 "
        return prefix + year + PlannerDates.heading(date)
    }
}

@MainActor struct TodoAgendaView: View {
    @ObservedObject var planner: PlannerStore
    let query: String
    let now: Date
    let onCalendar: (Date) -> Void
    @State private var showPast = false
    private var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let days = TodoAgendaDay.days(planner.entries, matching: query, now: now)
        let today = PlannerDates.calendar.startOfDay(for: now)
        let past = days.prefix { $0.id < today }
        let current = days.dropFirst(past.count)
        return VStack(spacing: 10) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if days.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: searching ? "magnifyingglass" : "calendar")
                                .font(.system(size: 28)).foregroundStyle(PlannerTheme.red)
                            Text(searching ? "没有找到匹配的日程" : "日历里还没有安排").font(.headline)
                            if !searching {
                                Button("打开今日日历") { onCalendar(now) }.buttonStyle(.link)
                            }
                        }.frame(maxWidth: .infinity, minHeight: 206)
                    }
                    ForEach(current) { day in group(day) }
                    if !past.isEmpty {
                        if !searching {
                            Button { showPast.toggle() } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: showPast ? "chevron.down" : "chevron.right")
                                        .font(.caption.weight(.semibold)).frame(width: 12)
                                    Text("过去的日程  \(past.reduce(0) { $0 + $1.rows.count })")
                                        .font(.callout.weight(.medium))
                                    Rectangle().fill(.quaternary).frame(height: 1)
                                }.foregroundStyle(.secondary).padding(.vertical, 9).contentShape(Rectangle())
                            }.accessibilityIdentifier("todo.agenda.past")
                        }
                        if searching || showPast {
                            ForEach(past.reversed()) { day in group(day) }
                        }
                    }
                    Color.clear.frame(height: 16)
                }.padding(.trailing, 5)
            }
            HStack {
                Text("与日历同步，重复日程只显示今天或下一次。")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { onCalendar(now) } label: {
                    Label("打开日历", systemImage: "calendar").foregroundStyle(PlannerTheme.red)
                }.accessibilityIdentifier("todo.agenda.today")
            }
        }.buttonStyle(.plain)
    }

    private func group(_ day: TodoAgendaDay) -> some View {
        let isToday = PlannerDates.calendar.isDate(day.id, inSameDayAs: now)
        return Section {
            ForEach(day.rows) { row in event(row) }
        } header: {
            HStack(spacing: 10) {
                Text(TodoAgendaDay.dayLabel(day.id, now: now))
                    .font(.callout.weight(.semibold)).foregroundStyle(isToday ? PlannerTheme.red : Color.secondary)
                Rectangle().fill(.quaternary).frame(height: 1)
            }.padding(.top, 6).padding(.bottom, 2)
        }
    }

    private func event(_ row: TodoAgendaDay.Row) -> some View {
        let entry = row.entry
        let color = PlannerTheme.color(entry.category)
        let clock = entry.allDay ? "全天" : PlannerDates.time(row.occurrence)
        return HStack(spacing: 10) {
            Button { row.toggle(in: planner) } label: {
                Image(systemName: row.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17, weight: .medium)).foregroundStyle(row.done ? Color.green : color)
                    .frame(width: 24, height: 30).contentShape(Rectangle())
            }
            .disabled(planner.blocked)
            .help(row.done ? "恢复本次日程" : "标记本次完成")
            .accessibilityLabel((row.done ? "恢复 " : "完成 ") + entry.title)
            Button { onCalendar(row.occurrence) } label: {
                HStack(spacing: 11) {
                    Text(clock).monospacedDigit().font(.callout.weight(.medium))
                        .foregroundStyle(.secondary).frame(width: 47, alignment: .leading)
                    Text(entry.title).font(.system(size: 14, weight: .medium))
                        .strikethrough(row.done).foregroundStyle(row.done ? Color.secondary : Color.primary)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 3)
                    if entry.task {
                        Text("待办").font(.caption.weight(.medium)).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(color.opacity(0.10), in: Capsule())
                    }
                    if entry.cycle != .once { Label(entry.cycle.rawValue, systemImage: "repeat").font(.caption) }
                    if !entry.offsets.isEmpty { Image(systemName: "bell").font(.caption).help("已设提醒") }
                }.foregroundStyle(.secondary).contentShape(Rectangle())
            }.help("在日历中查看「\(entry.title)」")
            if let id = entry.noteID, let show = planner.onShowNotes {
                Button { planner.selectedNote = id; show() } label: {
                    Image(systemName: "note.text").frame(width: 22, height: 28)
                }.help("打开关联备忘")
            }
            if let link = entry.link {
                Button { planner.openLink(link) } label: {
                    HStack(spacing: 0) {
                        StreliziaMark(size: 21)
                        Image(systemName: "arrow.up.right").font(.caption.bold())
                    }
                }.help("打开资料").accessibilityLabel("打开资料")
            }
            Button { onCalendar(row.occurrence) } label: {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .frame(width: 16, height: 28).foregroundStyle(.secondary)
            }.help("前往对应日期").accessibilityLabel("在日历中查看日程")
        }.padding(.horizontal, 10).padding(.vertical, 6)
            .background(color.opacity(row.done ? 0.035 : 0.072), in: RoundedRectangle(cornerRadius: 10))
    }
}
