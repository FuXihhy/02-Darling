import Foundation

/// Persistent receipt for a particular occurrence, not the recurring series.
/// A nil snooze means the card is waiting for a response, including after a restart.
struct PlannerNotice: Codable, Hashable, Identifiable {
    struct ID: Hashable {
        let event: UUID
        let occurrence: Date
    }
    let event: UUID
    let occurrence: Date
    var trigger: Date
    var offset: Int?
    var snooze: Date?
    var missed = false
    var id: ID { ID(event: event, occurrence: occurrence) }

    func timing(at now: Date, allDay: Bool, calendar: Calendar = .current) -> ReminderTiming {
        ReminderTiming(occurrence, at: now, allDay: allDay, calendar: calendar)
    }
}

struct ReminderTiming: Equatable {
    let day: String
    let date: String
    let time: String
    init(_ occurrence: Date, at now: Date, allDay: Bool, calendar: Calendar = .current) {
        let distance = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                                to: calendar.startOfDay(for: occurrence)).day
        switch distance {
        case -2: day = "前天"
        case -1: day = "昨天"
        case 0: day = "今天"
        case 1: day = "明天"
        case 2: day = "后天"
        default: day = ""
        }
        let parts = calendar.dateComponents([.year, .month, .day, .weekday, .hour, .minute], from: occurrence)
        let year = calendar.component(.year, from: now) == parts.year ? "" : "\(parts.year!)年"
        let week = ["日", "一", "二", "三", "四", "五", "六"][parts.weekday! - 1]
        date = "\(year)\(parts.month!)月\(parts.day!)日 周\(week)"
        time = allDay ? "全天" : String(format: "%02d:%02d", parts.hour!, parts.minute!)
    }
}

extension PlannerEntry {
    /// "前一天" is the same local clock time on the previous calendar day, even across DST.
    func trigger(for occurrence: Date, offset: Int, calendar: Calendar) -> Date {
        if offset == 1440, let prior = calendar.date(byAdding: .day, value: -1, to: occurrence) {
            return prior
        }
        return occurrence.addingTimeInterval(-Double(offset) * 60)
    }

    /// Legacy archives stored only one snooze deadline. Recover the most recent
    /// matching delivered reminder instead of jumping to today's occurrence.
    private func deferredOccurrence(_ deadline: Date, calendar: Calendar) -> Date? {
        if cycle == .once { return occurrence(on: date, calendar: calendar) }
        return delivered.compactMap { token -> (Date, Date)? in
            let pair = token.split(separator: "/")
            guard pair.count == 2, let stamp = Double(pair[0]), stamp.isFinite,
                  let offset = Int(pair[1]), offsets.contains(offset) else { return nil }
            let day = Date(timeIntervalSince1970: stamp)
            let fire = trigger(for: day, offset: offset, calendar: calendar)
            return fire <= deadline ? (day, fire) : nil
        }.max { $0.1 < $1.1 }?.0 ?? occurrence(on: deadline, calendar: calendar)
    }

    /// Record all elapsed triggers, coalescing offsets for the same occurrence.
    /// The cursor belongs to the schedule, so an old missed reminder survives
    /// a long shutdown, but creating a new entry never manufactures past alerts.
    @discardableResult
    mutating func collect(now: Date, since lastPass: Date? = nil, resuming: Bool = false, calendar: Calendar = .current) -> Bool {
        guard !offsets.isEmpty else { return false }
        var queued = notices ?? []
        var changed = false
        if let deadline = deferred {
            deferred = nil
            if let day = deferredOccurrence(deadline, calendar: calendar), !isDone(day),
               !queued.contains(where: { $0.occurrence == day }) {
                queued.append(PlannerNotice(event: id, occurrence: day, trigger: deadline, snooze: deadline))
            }
            changed = true
        }
        var visible = false
        for i in queued.indices {
            if let due = queued[i].snooze, due <= now {
                queued[i].snooze = nil
                queued[i].trigger = due
                queued[i].offset = nil
                queued[i].missed = (resuming && now > due) || now.timeIntervalSince(due) >= 60
                visible = true
            }
        }

        let first = calendar.startOfDay(for: date)
        let start = max(reminderFrom ?? (calendar.date(byAdding: .day, value: -1, to: first) ?? first),
                        min(lastPass ?? .distantPast, now))
        // Iterate only touched days during normal polling. On the first pass
        // through a v1 file there may be no cursor: use the first scheduled day.
        let end = offsets.contains(1440) ? (calendar.date(byAdding: .day, value: 1, to: now) ?? now)
                                        : now.addingTimeInterval(Double(offsets.max() ?? 0) * 60)
        var day = cycle == .once ? first : max(first, calendar.startOfDay(for: start))
        var index = Dictionary(queued.indices.map { (queued[$0].occurrence, $0) }, uniquingKeysWith: { a,_ in a })
        let ordered = offsets.sorted(by: >)
        while start <= now && day <= end {
            if let event = occurrence(on: day, calendar: calendar), !isDone(event) {
                for offset in ordered {
                    let fire = trigger(for: event, offset: offset, calendar: calendar)
                    guard fire >= start, fire <= now,
                          delivered.insert("\(key(event))/\(offset)").inserted else { continue }
                    let notice = PlannerNotice(event: id, occurrence: event, trigger: fire, offset: offset,
                                               missed: (resuming && now > fire) || now.timeIntervalSince(fire) >= 60)
                    if let i = index[event] {
                        // A chosen snooze takes precedence over other offsets for this occurrence.
                        guard queued[i].snooze == nil, queued[i].trigger <= fire else { continue }
                        queued[i] = notice
                    } else {
                        index[event] = queued.count
                        queued.append(notice)
                    }
                    visible = true
                }
            }
            guard cycle != .once, let next = calendar.date(byAdding: .day, value: 1, to: day),
                  next > day else { break }
            day = next
        }
        if changed || visible {
            notices = queued.isEmpty ? nil : queued
            if start <= now { reminderFrom = now }
        }
        return visible
    }
}
