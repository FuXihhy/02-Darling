import AppKit

/// Driven by the existing desktop pointer samples, including samples with no movement.
struct HeadHover {
    enum Change { case none, show, fade, dismiss }
    private var anchor: CGPoint?
    private var since = 0.0
    private var leftAt: Double?
    private var spoken = false
    private var visible = false
    private var nextAllowed = 0.0

    mutating func cancel() -> Change {
        let wasVisible = visible
        visible = false
        if anchor != nil { spoken = true }
        return wasVisible ? .dismiss : .none
    }

    mutating func sample(_ point: CGPoint?, at time: Double) -> Change {
        guard let point else {
            guard anchor != nil else { return .none }
            if leftAt == nil { leftAt = time }
            if time - (leftAt ?? time) < 0.14 { return .none }
            anchor = nil
            leftAt = nil
            spoken = false
            guard visible else { return .none }
            visible = false
            return .fade
        }
        leftAt = nil
        if spoken {
            if visible && time - since >= 4.8 {
                visible = false
                return .fade
            }
            return .none
        }
        guard let origin = anchor, hypot(point.x-origin.x, point.y-origin.y) < 6 else {
            since = time
            anchor = point
            return .none
        }
        guard time - since >= 0.78, time >= nextAllowed else { return .none }
        spoken = true
        visible = true
        since = time
        nextAllowed = time + 5
        return .show
    }
}

struct HoverLine: Equatable {
    let symbol: String
    let text: String
    var detail: String? = nil
}

struct HoverConversation {
    private var lastMention: (id: PlannerNotice.ID, at: Date)?
    private var lastLine: HoverLine?
    private var turn = 0

    /// Read-only: never claim a notification, acknowledge one, or move a snooze.
    static func upcoming(_ entries: [PlannerEntry], at now: Date, calendar: Calendar)
        -> (PlannerEntry, Date)? {
        let end = now.addingTimeInterval(7200)
        let days = calendar.isDate(now, inSameDayAs: end) ? [now] : [now, end]
        var first: (PlannerEntry, Date)?
        for entry in entries where !entry.allDay && !entry.offsets.isEmpty && entry.date <= end {
            for day in days {
                guard let date = entry.occurrence(on: day, calendar: calendar),
                      now < date, date <= end, date < (first?.1 ?? .distantFuture),
                      !entry.isDone(date), entry.deferred == nil,
                      entry.notices?.contains(where: { $0.occurrence == date }) != true else { continue }
                first = (entry, date)
            }
        }
        return first
    }

    mutating func next(at now: Date, entries: [PlannerEntry], schedule: HoverSchedule,
                       edge: PeekEdge?, music: Bool, focusing: Bool, calendar: Calendar = .current) -> HoverLine {
        if schedule != .off, let (event, date) = Self.upcoming(entries, at: now, calendar: calendar) {
            let id = PlannerNotice.ID(event: event.id, occurrence: date)
            if lastMention?.id != id || now.timeIntervalSince(lastMention?.at ?? .distantPast) >= 900 {
                lastMention = (id, now)
                let timing = ReminderTiming(date, at: now, allDay: false, calendar: calendar)
                let clock = timing.day + " " + timing.time
                if schedule == .title {
                    let title = event.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                    if !title.isEmpty {
                        let short = String(title.prefix(14)) + (title.count > 14 ? "…" : "")
                        return HoverLine(symbol: "calendar", text: clock + "，记得哦", detail: short)
                    }
                }
                return HoverLine(symbol: "calendar", text: clock + " 有安排哦。")
            }
        }

        let hour = calendar.component(.hour, from: now)
        let hello: HoverLine
        switch hour {
        case 6..<11: hello = .init(symbol: "sun.max.fill", text: "早呀，Darling。睡得好吗？")
        case 11..<14: hello = .init(symbol: "sun.max.fill", text: "午安！今天吃了什么呀？")
        case 14..<18: hello = .init(symbol: "cup.and.saucer.fill", text: "下午好，要分一颗糖吗？")
        case 18..<23: hello = .init(symbol: "moon.stars.fill", text: "晚上好，今天过得怎么样？")
        default: hello = .init(symbol: "moon.stars.fill", text: "还醒着呀，我陪你一会儿。")
        }
        var lines = [hello,
                     HoverLine(symbol: "heart.fill", text: "你一来，我就开心了。"),
                     HoverLine(symbol: "sparkles", text: "刚才那朵云，好像棉花糖。"),
                     HoverLine(symbol: "heart.fill", text: "再靠近一点，摸摸头嘛。"),
                     HoverLine(symbol: "sparkles", text: "在想什么呢，Darling？")]
        if focusing {
            lines = [.init(symbol: "heart.fill", text: "嘘，我陪你安静一会儿。"),
                     .init(symbol: "sparkles", text: "慢慢来，我在这儿。")]
        } else if music {
            lines.insert(.init(symbol: "music.note", text: "这首好听，分你一边耳机。"), at: 0)
        } else if edge != nil {
            lines.insert(.init(symbol: "heart.fill", text: "被你发现啦，Darling！"), at: 0)
        }
        let start = turn % lines.count
        let index = lines[start] == lastLine ? (start + 1) % lines.count : start
        turn = index + 1
        lastLine = lines[index]
        return lines[index]
    }
}
