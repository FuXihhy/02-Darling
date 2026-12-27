import AppKit
import SwiftUI

enum PlannerTheme {
    static let red = Color(red: 0.784, green: 0.247, blue: 0.314)
    static let ink = Color(red: 0.43, green: 0.15, blue: 0.18)
    static let pins = ["角", "糖", "羽毛", "鹤望兰"]
    static let colors = [red, Color.orange, Color.teal, Color.indigo]
    static let names = ["日常", "计划", "工作", "纪念"]
    static func color(_ i: Int) -> Color { colors.indices.contains(i) ? colors[i] : red }
}

/// All day selection paths share the same local calendar and keep the wall clock
/// time of an existing appointment, including when the UTC offset changes.
enum PlannerDates {
    // Whole days mean the same local wall time, including across DST.
    static func reminderDate(for occurrence: Date, offset: Int, calendar: Calendar = .current) -> Date {
        if offset > 0 && offset.isMultiple(of: 1440),
           let day = calendar.date(byAdding: .day, value: -(offset / 1440), to: occurrence) {
            return day
        }
        return occurrence.addingTimeInterval(-Double(offset) * 60)
    }
    static func offsetLabel(_ minutes: Int, short: Bool = false) -> String {
        if minutes == 0 { return short ? "准时" : "准时提醒" }
        if minutes == 1440 { return short ? "前一天" : "提前一天" }
        let duration: String
        if minutes.isMultiple(of: 1440) { duration = "\(minutes / 1440) 天" }
        else if minutes.isMultiple(of: 60) { duration = "\(minutes / 60) 小时" }
        else { duration = "\(minutes) " + (short ? "分" : "分钟") }
        return short ? duration : "提前 " + duration
    }
    static var calendar: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2
        return c
    }
    static let weekdays = ["一","二","三","四","五","六","日"]
    static func week(_ day: Date) -> Date {
        let c = calendar
        let offset = (c.component(.weekday, from: day) + 5) % 7
        return c.date(byAdding: .day, value: -offset, to: c.startOfDay(for: day)) ?? day
    }
    static func days(_ day: Date, monthly: Bool) -> [Date] {
        let c = calendar
        let first = monthly ? (c.dateInterval(of: .month, for: day)?.start ?? day) : day
        let monday = week(first)
        let leading = (c.component(.weekday, from: first) + 5) % 7
        let count = c.range(of: .day, in: .month, for: first)?.count ?? 31
        let weeks = monthly ? (leading + count + 6) / 7 : 1
        return (0..<(weeks * 7)).compactMap { c.date(byAdding: .day, value: $0, to: monday) }
    }
    static func heading(_ day: Date) -> String {
        let c = calendar
        let name = weekdays[(c.component(.weekday, from: day) + 5) % 7]
        return "\(c.component(.month, from: day)) 月 \(c.component(.day, from: day)) 日  周\(name)"
    }
    static func dayID(_ day: Date) -> String {
        let c = calendar
        return String(format: "%04d-%02d-%02d", c.component(.year, from: day), c.component(.month, from: day), c.component(.day, from: day))
    }
    static func caption(_ day: Date) -> String {
        let c = calendar
        return "\(c.component(.year, from: day)) 年 \(c.component(.month, from: day)) 月"
    }
    static func time(_ date: Date) -> String {
        String(format: "%02d:%02d", calendar.component(.hour, from: date), calendar.component(.minute, from: date))
    }
    static func applyingTime(_ clock: Date, to day: Date, in c: Calendar = calendar) -> Date {
        if c.isDate(day, inSameDayAs: clock) { return clock }
        return c.date(bySettingHour: c.component(.hour, from: clock), minute: c.component(.minute, from: clock), second: 0, of: day) ?? day
    }
    static func changing(_ date: Date, year: Int, month: Int, in c: Calendar = calendar) -> Date {
        guard (1...9999).contains(year), (1...12).contains(month),
              let first = c.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = c.range(of: .day, in: .month, for: first),
              let day = c.date(byAdding: .day, value: min(c.component(.day, from: date), range.count) - 1, to: first)
        else { return date }
        return applyingTime(date, to: day, in: c)
    }
    static func parseTime(_ text: String, on day: Date, in c: Calendar = calendar) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = trimmed.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? trimmed
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
        let h: Substring, m: Substring
        if parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2 {
            h = parts[0]; m = parts[1]
        } else if parts.count == 1 && (3...4).contains(raw.count) {
            h = raw.dropLast(2); m = raw.suffix(2)
        } else { return nil }
        guard h.allSatisfy(\.isNumber), m.allSatisfy(\.isNumber),
              let hour = Int(h), (0..<24).contains(hour), let minute = Int(m), (0..<60).contains(minute),
              let date = c.date(bySettingHour: hour, minute: minute, second: 0, of: day),
              c.isDate(date, inSameDayAs: day), c.component(.hour, from: date) == hour, c.component(.minute, from: date) == minute
        else { return nil }
        return date
    }
    static func defaultTime(_ selected: Date, now: Date = .now, in c: Calendar = calendar) -> Date {
        if c.isDate(selected, inSameDayAs: now) {
            let next = now.addingTimeInterval(1800)
            let minute = c.component(.minute, from: next)
            let whole = c.dateInterval(of: .minute, for: next)?.start ?? next
            let rounded = whole.addingTimeInterval(TimeInterval((15 - minute % 15) % 15 * 60))
            if c.isDate(rounded, inSameDayAs: selected) { return rounded }
            // At the end of a day never slip a draft into tomorrow silently.
            return c.date(bySettingHour: 23, minute: 59, second: 0, of: selected) ?? selected
        }
        return c.date(bySettingHour: 9, minute: 0, second: 0, of: selected) ?? selected
    }
}

/// Click the heading to reach a distant month without stepping through every page.
struct PlannerMonthMenu: View {
    @Binding var selection: Date
    @State private var showingMonths = false
    var body: some View {
        Button {
            showingMonths = true
        } label: {
            HStack(spacing: 6) {
                Text(PlannerDates.caption(selection)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
            }.frame(height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).help("跳至其他年份或月份").accessibilityIdentifier("calendar.month")
            .popover(isPresented: $showingMonths) {
                PlannerMonthGrid(selection: $selection) { showingMonths = false }
            }
    }
}

struct PlannerMonthGrid: View {
    @Binding var selection: Date
    var close: () -> Void
    @State private var year: Int
    @State private var typed: String
    init(selection: Binding<Date>, close: @escaping () -> Void) {
        self._selection = selection
        self.close = close
        let value = PlannerDates.calendar.component(.year, from: selection.wrappedValue)
        self._year = State(initialValue: value)
        self._typed = State(initialValue: String(value))
    }
    private func shift(_ delta: Int) {
        year = max(1, min(9999, year + delta))
        typed = String(year)
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }.help("上一年")
                Spacer()
                TextField("年份", text: $typed)
                    .multilineTextAlignment(.center).frame(width: 68)
                    .onChange(of: typed) { _, value in
                        if let y = Int(value), (1...9999).contains(y) { year = y }
                    }
                Text("年")
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right") }.help("下一年")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 3), spacing: 7) {
                ForEach(1...12, id: \.self) { index in
                    let c = PlannerDates.calendar
                    let chosen = year == c.component(.year, from: selection) && index == c.component(.month, from: selection)
                    Button {
                        selection = PlannerDates.changing(selection, year: year, month: index)
                        close()
                    } label: {
                        Text("\(index) 月").frame(maxWidth: .infinity).frame(height: 31)
                            .background(chosen ? PlannerTheme.red : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                            .foregroundStyle(chosen ? .white : Color.primary).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(Int(typed) != year)
                }
            }
            HStack {
                Button("回到今天") {
                    selection = PlannerDates.applyingTime(selection, to: .now)
                    close()
                }.buttonStyle(.link)
                Spacer()
                Button("取消", action: close).keyboardShortcut(.cancelAction)
            }
        }.frame(width: 226).padding(14)
    }
}

/// A fully visible, Monday-first month picker shared by the calendar and sticky notes.
struct PlannerDateChooser: View {
    @Binding var selection: Date
    var showsShortcuts = true
    var compact = false
    @State private var hovered: Date?
    // Keep the intended day only while a shorter month is clipping it.
    // A clock edit on that day must not turn a temporary 28 into a new choice.
    @State private var clipped: (date: Date, wanted: Int)?
    private var c: Calendar { PlannerDates.calendar }
    var body: some View {
        let dates = PlannerDates.days(selection, monthly: true)
        VStack(spacing: 7) {
            HStack {
                PlannerMonthMenu(selection: Binding(get: { selection }, set: pick))
                Spacer()
                Button { step(-1) } label: { Image(systemName: "chevron.left") }.help("上个月")
                Button { step(1) } label: { Image(systemName: "chevron.right") }.help("下个月")
            }
            HStack(spacing: 0) {
                ForEach(PlannerDates.weekdays, id: \.self) { name in
                    Text(name).font(.caption.weight(.medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            VStack(spacing: 0) {
                ForEach(0..<(dates.count/7), id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { col in
                            let date = dates[row * 7 + col]
                            let chosen = c.isDate(date, inSameDayAs: selection)
                            let currentMonth = c.isDate(date, equalTo: selection, toGranularity: .month)
                            let today = c.isDateInToday(date)
                            Button { pick(date) } label: {
                                Text(String(c.component(.day, from: date)))
                                    .font(.system(size: 13, weight: chosen || today ? .bold : .regular, design: .rounded))
                                    .foregroundStyle(chosen ? .white : (today ? PlannerTheme.red : Color.primary.opacity(currentMonth ? 1 : 0.42)))
                                    .frame(width: 26, height: 26)
                                    .background(chosen ? PlannerTheme.red : .clear, in: Circle())
                                    .overlay(Circle().stroke(today && !chosen ? PlannerTheme.red : .clear))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(hovered == date ? Color.secondary.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 7))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).onHover { over in
                                if over { hovered = date } else if hovered == date { hovered = nil }
                            }.accessibilityLabel(PlannerDates.heading(date)).accessibilityIdentifier("calendar.editor.day." + PlannerDates.dayID(date)).accessibilityAddTraits(chosen ? .isSelected : [])
                        }
                    }.frame(maxHeight: .infinity)
                }
            }.frame(maxHeight: .infinity)
            if showsShortcuts {
                Divider()
                HStack {
                    Button("今天") { pick(.now) }
                    Button("明天") { if let day = c.date(byAdding: .day, value: 1, to: .now) { pick(day) } }
                    Spacer()
                    Button("一周后") { if let day = c.date(byAdding: .day, value: 7, to: selection) { pick(day) } }
                }.controlSize(.regular)
            }
        }.frame(width: 282, height: showsShortcuts ? (compact ? 268 : 300) : 263)
            .onChange(of: c.startOfDay(for: selection)) { _, day in
                // Presets or clock adjustments outside this view can change the day.
                if let clipped, !c.isDate(day, inSameDayAs: clipped.date) { self.clipped = nil }
            }
    }
    private func step(_ direction: Int) {
        let c = self.c
        let wanted = clipped?.wanted ?? c.component(.day, from: selection)
        // Move directly to the target day. Adding a month and then correcting
        // its day can change the clock if the intermediate day has a DST gap.
        guard let first = c.dateInterval(of: .month, for: selection)?.start,
              let month = c.date(byAdding: .month, value: direction, to: first),
              let length = c.range(of: .day, in: .month, for: month)?.count,
              let day = c.date(byAdding: .day, value: min(wanted, length) - 1, to: month),
              let days = c.dateComponents([.day], from: c.startOfDay(for: selection), to: day).day,
              let result = c.date(byAdding: .day, value: days, to: selection) else { return }
        clipped = wanted > length ? (result, wanted) : nil
        selection = result
    }
    private func pick(_ day: Date) {
        // Re-selecting the highlighted 28th explicitly also resets the anchor.
        clipped = nil
        selection = PlannerDates.applyingTime(selection, to: day)
    }
}

extension PlannerDates {
    /// The two columns wrap independently without changing days, including
    /// during daylight saving jumps when an hour may be missing.
    static func roll(_ date: Date, column: Calendar.Component, steps: Int,
                     in c: Calendar = calendar) -> Date {
        let count = column == .hour ? 24 : 60
        let sign = steps < 0 ? -1 : 1
        var hour = c.component(.hour, from: date)
        var minute = c.component(.minute, from: date)
        var remaining = abs(steps)
        guard remaining > 0 else { return date }
        for _ in 0..<(count + remaining) {
            if column == .hour { hour = (hour + count + sign) % count }
            else { minute = (minute + count + sign) % count }
            guard let next = c.date(bySettingHour: hour, minute: minute, second: 0, of: date),
                  c.isDate(next, inSameDayAs: date), c.component(.hour, from: next) == hour,
                  c.component(.minute, from: next) == minute else { continue }
            remaining -= 1
            if remaining == 0 { return next }
        }
        return date
    }
}

/// One control for the calendar, notes, project reminders and schedule drafts.
struct PlannerReminderChoices: View {
    @Binding var selection: Set<Int>
    let elapsed: (Int) -> Bool
    static let presets = [0, 5, 10, 15, 30, 60, 120, 1440]

    var body: some View {
        let custom = selection.subtracting(Self.presets).sorted()
        VStack(spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 6) {
                ForEach(Self.presets, id: \.self) { choice($0) }
            }
            if !custom.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(custom, id: \.self) { choice($0, custom: true).id($0) }
                        }
                    }.frame(height: 26)
                    .onChange(of: custom) { old, current in
                        if let new = current.first(where: { !old.contains($0) }) { proxy.scrollTo(new) }
                    }
                }
            }
        }
    }

    private func choice(_ minutes: Int, custom: Bool = false) -> some View {
        let chosen = selection.contains(minutes)
        let past = elapsed(minutes)
        let label = PlannerDates.offsetLabel(minutes, short: true)
        return Button {
            if chosen { selection.remove(minutes) } else { selection.insert(minutes) }
        } label: {
            HStack(spacing: 5) {
                Text(label).strikethrough(past && chosen).font(.system(size: 12)).lineLimit(1)
                if custom { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)) }
            }.padding(.horizontal, custom ? 10 : 0)
                .frame(maxWidth: custom ? nil : .infinity).frame(height: 26)
                .foregroundStyle(chosen ? Color.white : Color.primary)
                .background(chosen ? PlannerTheme.red : Color.secondary.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityIdentifier("calendar.reminder.\(minutes)")
            .accessibilityLabel((custom ? "移除" : "") + PlannerDates.offsetLabel(minutes))
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .disabled(past && !chosen).opacity(past && chosen ? 0.6 : 1)
            .help(past ? "这个提醒时间已过" : (custom ? "移除" : "") + PlannerDates.offsetLabel(minutes))
    }
}

struct PlannerCustomReminderButton: View {
    @Binding var selection: Set<Int>
    let elapsed: (Int) -> Bool
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Label("自定义", systemImage: "plus").font(.callout)
        }.buttonStyle(.link).fixedSize().accessibilityIdentifier("calendar.reminder.custom")
            .popover(isPresented: $open) {
                PlannerCustomReminderEditor(selection: $selection, elapsed: elapsed) { open = false }
            }
    }
}

struct PlannerCustomReminderEditor: View {
    @Binding var selection: Set<Int>
    let elapsed: (Int) -> Bool
    let close: () -> Void
    @State private var amount = ""
    @State private var unit = 1
    @FocusState private var typing: Bool

    static func minutes(_ input: String, unit: Int) -> Int? {
        let value = input.folding(options: .widthInsensitive, locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard [1, 60, 1440].contains(unit), let n = Int(value),
              n > 0, n <= 365 * 1440 / unit else { return nil }
        return n * unit
    }
    private var minutes: Int? { Self.minutes(amount, unit: unit) }
    private var error: String? {
        guard let minutes else { return amount.isEmpty ? nil : "请输入正整数，最多提前 365 天。" }
        if selection.contains(minutes) { return "已经选择了这个提醒时间。" }
        if elapsed(minutes) { return "这个时间已过，请缩短提前时间。" }
        return nil
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("自定义提前提醒").font(.headline)
            HStack(spacing: 8) {
                Text("提前")
                TextField("20", text: $amount).focused($typing)
                    .textFieldStyle(.roundedBorder).multilineTextAlignment(.center)
                    .frame(width: 70).accessibilityLabel("提前时间")
                Picker("单位", selection: $unit) {
                    Text("分钟").tag(1)
                    Text("小时").tag(60)
                    Text("天").tag(1440)
                }.labelsHidden().pickerStyle(.segmented)
            }
            Text(error ?? "可多次添加。整天按当地同一时刻提醒。")
                .font(.caption).foregroundStyle(error == nil ? Color.secondary : PlannerTheme.red)
            HStack {
                Spacer()
                Button("取消", action: close).keyboardShortcut(.cancelAction)
                Button("添加") {
                    guard let minutes, error == nil else { return }
                    selection.insert(minutes)
                    close()
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(minutes == nil || error != nil)
            }
        }.frame(width: 264).padding(14).tint(PlannerTheme.red)
            .onAppear { typing = true }
    }
}

extension View {
    /// Refresh the available times while an editor is open, including after sleep.
    func plannerReminderClock(_ clock: Binding<Date>) -> some View {
        task {
            while !Task.isCancelled {
                let now = Date.now
                clock.wrappedValue = now
                let boundary = Calendar.current.dateInterval(of: .minute, for: now)?.end
                do { try await Task.sleep(for: .seconds(boundary?.timeIntervalSince(now) ?? 60)) }
                catch { return }
            }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            clock.wrappedValue = .now
        }
    }
}

/// AppKit delivers wheel, trackpad, drag and key events only to the column
/// under the pointer or focused by the user.
private struct PlannerWheelColumn: NSViewRepresentable {
    let date: Date
    let unit: Calendar.Component
    let step: (Int) -> Void
    let typeTime: () -> Void
    func makeNSView(context: Context) -> PlannerWheelView { PlannerWheelView(frame: .zero) }
    func updateNSView(_ view: PlannerWheelView, context: Context) {
        view.step = step
        view.typeTime = typeTime
        view.display(date, unit: unit)
    }
}

@MainActor final class PlannerWheelView: NSView {
    var step: ((Int) -> Void)?
    var typeTime: (() -> Void)?
    private var current: Date?
    private var component: Calendar.Component = .hour
    private var rows: [String] = []
    private var displacement: CGFloat = 0
    private var settling: Timer?
    private var remainder: CGFloat = 0
    private var lastScroll: TimeInterval = 0
    private var dragStart: CGFloat?
    private var dragSteps = 0
    private var rowHeight: CGFloat { max(1, bounds.height / 3) }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }
    func display(_ date: Date, unit: Calendar.Component) {
        guard current != date || component != unit else { return }
        let c = PlannerDates.calendar
        let old = rows
        current = date
        component = unit
        rows = (-2...2).map { index in
            let neighbor = PlannerDates.roll(date, column: unit, steps: index, in: c)
            return String(format: "%02d", c.component(unit, from: neighbor))
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.incrementor)
        setAccessibilityLabel(unit == .hour ? "小时" : "分钟")
        setAccessibilityIdentifier(unit == .hour ? "calendar.wheel.hour" : "calendar.wheel.minute")
        setAccessibilityValue(NSNumber(value: c.component(unit, from: date)))
        needsDisplay = true
        if let next = old.firstIndex(of: rows[2]), next != 2 { settle(from: CGFloat(next - 2)) }
        else if old != rows { settle(from: 0) }
    }
    override func draw(_ dirtyRect: NSRect) {
        for (i, text) in rows.enumerated() {
            let distance = CGFloat(i - 2) + displacement
            guard abs(distance) < 1.95 else { continue }
            let weight = max(0, 1 - abs(distance))
            let font = NSFont.monospacedDigitSystemFont(ofSize: 13 + weight * 4, weight: weight > 0.5 ? .semibold : .regular)
            let color = NSColor.labelColor.withAlphaComponent(0.48 + 0.52 * weight)
            let label = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
            let size = label.size()
            label.draw(at: NSPoint(x: bounds.midX - size.width/2, y: bounds.midY + distance * rowHeight - size.height/2))
        }
    }
    private func settle(from shift: CGFloat) {
        settling?.invalidate()
        settling = nil
        guard shift != 0, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            displacement = 0
            needsDisplay = true
            return
        }
        let start = ProcessInfo.processInfo.systemUptime
        let origin = min(1, max(-1, displacement + shift))
        displacement = origin
        let timer = Timer(timeInterval: 1/60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.window != nil else { timer.invalidate(); return }
                let progress = min(1, (ProcessInfo.processInfo.systemUptime - start) / 0.135)
                self.displacement = origin * pow(1 - progress, 3)
                self.needsDisplay = true
                if progress == 1 { timer.invalidate(); self.settling = nil }
            }
        }
        settling = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { settle(from: 0) }
        super.viewWillMove(toWindow: newWindow)
    }
    override func scrollWheel(with event: NSEvent) {
        let dy = event.scrollingDeltaY
        guard dy != 0, abs(dy) >= abs(event.scrollingDeltaX) else { return }
        if !event.hasPreciseScrollingDeltas {
            step?(dy < 0 ? 1 : -1)
            return
        }
        if event.phase == .began || event.timestamp - lastScroll > 0.25 || dy * remainder > 0 {
            remainder = 0
        }
        lastScroll = event.timestamp
        remainder -= dy
        let n = Int(remainder / rowHeight)
        if n != 0 {
            remainder -= CGFloat(n) * rowHeight
            step?(min(6, max(-6, n)))
        }
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        dragStart = convert(event.locationInWindow, from: nil).y
        dragSteps = 0
    }
    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        let position = convert(event.locationInWindow, from: nil).y
        let steps = Int(((dragStart - position) / rowHeight).rounded())
        if steps != dragSteps { step?(steps - dragSteps); dragSteps = steps }
    }
    override func mouseUp(with event: NSEvent) {
        defer { dragStart = nil }
        guard let dragStart, dragSteps == 0 else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point), abs(point.y - dragStart) < 5 else { return }
        let delta = Int(point.y / rowHeight) - 1
        if delta == 0 { typeTime?() } else { step?(delta) }
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 126: step?(-1)
        case 125: step?(1)
        case 36, 76: typeTime?()
        default: super.keyDown(with: event)
        }
    }
    override func accessibilityPerformIncrement() -> Bool { step?(1); return true }
    override func accessibilityPerformDecrement() -> Bool { step?(-1); return true }
}

struct PlannerTimeChooser: View {
    @Binding var selection: Date
    @Binding var valid: Bool
    @State private var input: String
    @State private var wheels = false
    @FocusState private var editing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(selection: Binding<Date>, valid: Binding<Bool> = .constant(true)) {
        self._selection = selection
        self._valid = valid
        self._input = State(initialValue: PlannerDates.time(selection.wrappedValue))
    }
    private var adjustments: some View {
        HStack(spacing: 6) {
            Button("−15 分") { adjust(-15) }
            Button("+15 分") { adjust(15) }
        }
    }
    private func wheel(_ unit: Calendar.Component) -> some View {
        PlannerWheelColumn(date: selection, unit: unit, step: { count in
            assign(PlannerDates.roll(selection, column: unit, steps: count))
        }, typeTime: typeTime)
        .help("滚动、拖动或用上下键调整，点击中间数字可输入")
    }
    private func setWheelMode(_ show: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.14)) { wheels = show }
    }
    private func typeTime() {
        setWheelMode(false)
        DispatchQueue.main.async { editing = true }
    }
    private var picker: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                wheel(.hour)
                Text(":").font(.headline).padding(.bottom, 2)
                wheel(.minute)
            }
            .frame(width: 112, height: 78)
            .background(PlannerTheme.red.opacity(0.14).frame(height: 26).clipShape(RoundedRectangle(cornerRadius: 7)))
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 9))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            VStack(spacing: 9) {
                Button(action: typeTime) {
                    Label("键盘输入", systemImage: "keyboard").font(.system(size: 13, weight: .medium))
                        .frame(maxWidth: .infinity).frame(height: 29)
                        .background(PlannerTheme.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("calendar.wheel.close")
                if valid {
                    adjustments
                } else {
                    Text("滚动选择有效时间").foregroundStyle(.red).font(.caption)
                }
            }.frame(width: 130)
        }
    }
    private var manual: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                TextField("时:分", text: Binding(get: { input }, set: change))
                    .focused($editing).font(.title3.monospacedDigit())
                    .multilineTextAlignment(.center).textFieldStyle(.roundedBorder).controlSize(.large)
                    .frame(width: 79).help("输入 09:30 或 0930")
                    .accessibilityLabel("时间，24 小时制").accessibilityIdentifier("calendar.editor.time")
                Button {
                    editing = false
                    setWheelMode(true)
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .background(Color.secondary.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .help("展开小时和分钟滚轮").accessibilityLabel("展开时间滚轮")
                    .accessibilityIdentifier("calendar.wheel.open")
                Spacer(minLength: 0)
                adjustments
            }
            if !valid {
                Text("请输入 00:00 到 23:59 的有效时间。").font(.caption).foregroundStyle(.red)
            } else {
                HStack(spacing: 5) {
                    ForEach(["09:00", "12:00", "15:00", "20:00"], id: \.self) { stamp in
                        Button {
                            if let value = PlannerDates.parseTime(stamp, on: selection) { assign(value) }
                        } label: {
                            let chosen = PlannerDates.time(selection) == stamp
                            Text(stamp).font(.system(size: 12).monospacedDigit()).frame(maxWidth: .infinity).frame(height: 25)
                                .background(chosen ? PlannerTheme.red : Color.secondary.opacity(0.11), in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(chosen ? .white : Color.primary).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
    var body: some View {
        Group {
            if wheels { picker } else { manual }
        }.frame(width: 252, height: 82)
            .onChange(of: selection) { _, date in
                // Choosing a day while a time is incomplete must not silently
                // restore the last valid time and enable Save.
                if valid && (!editing || PlannerDates.parseTime(input, on: date) != date) {
                    input = PlannerDates.time(date)
                }
            }
            .onChange(of: editing) { _, active in
                if !active && valid { input = PlannerDates.time(selection) }
            }
    }
    private func change(_ value: String) {
        input = value
        let parsed = PlannerDates.parseTime(value, on: selection)
        valid = parsed != nil
        if let parsed { selection = parsed }
    }
    private func adjust(_ minutes: Int) { assign(selection.addingTimeInterval(TimeInterval(minutes * 60))) }
    private func assign(_ date: Date) {
        editing = false
        input = PlannerDates.time(date)
        valid = true
        selection = date
    }
}
