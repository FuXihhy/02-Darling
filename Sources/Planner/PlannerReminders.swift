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
    func trigger(for occurrence: Date, offset: Int, calendar: Calendar) -> Date {
        PlannerDates.reminderDate(for: occurrence, offset: offset, calendar: calendar)
    }

    // A receipt consumes a trigger even when completion or a snooze silences it.
    private mutating func consumeTrigger(for event: Date, offset: Int, since start: Date,
                                         now: Date, calendar: Calendar) -> Date? {
        let fire = trigger(for: event, offset: offset, calendar: calendar)
        guard fire >= start, fire <= now,
              delivered.insert("\(key(event))/\(offset)").inserted else { return nil }
        return fire
    }

    mutating func reopen(_ event: Date, now: Date, calendar: Calendar = .current) {
        // The deadline may fall between two polls. Close only this occurrence's
        // elapsed offsets without moving the cursor past other missed reminders.
        let start = reminderFrom ?? .distantPast
        for offset in offsets {
            _ = consumeTrigger(for: event, offset: offset, since: start, now: now, calendar: calendar)
        }
        finished.remove(key(event))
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
        let earliest = reminderFrom ?? offsets.map { trigger(for: first, offset: $0, calendar: calendar) }.min() ?? first
        let start = max(earliest, min(lastPass ?? .distantPast, now))
        // Shift the polling interval forward for each lead time. A 30-day
        // reminder shouldn't require scanning 30 days on every timer tick.
        func occurrenceDay(at instant: Date, offset: Int) -> Date {
            if offset.isMultiple(of: 1440) {
                let day = calendar.startOfDay(for: instant)
                return calendar.date(byAdding: .day, value: offset / 1440, to: day) ?? day
            }
            return calendar.startOfDay(for: instant.addingTimeInterval(Double(offset) * 60))
        }
        var index = Dictionary(queued.indices.map { (queued[$0].occurrence, $0) }, uniquingKeysWith: { a,_ in a })
        func enqueue(_ event: Date, offset: Int) {
            guard let fire = consumeTrigger(for: event, offset: offset, since: start,
                                            now: now, calendar: calendar) else { return }
            changed = true
            guard !isDone(event) else { return }
            let notice = PlannerNotice(event: id, occurrence: event, trigger: fire, offset: offset,
                                       missed: (resuming && now > fire) || now.timeIntervalSince(fire) >= 60)
            if let i = index[event] {
                // A chosen snooze takes precedence over other offsets for this occurrence.
                guard queued[i].snooze == nil, queued[i].trigger <= fire else { return }
                queued[i] = notice
            } else {
                index[event] = queued.count
                queued.append(notice)
            }
            visible = true
        }
        for offset in offsets.sorted(by: >) where start <= now {
            var day = cycle == .once ? first : max(first, occurrenceDay(at: start, offset: offset))
            let end = occurrenceDay(at: now, offset: offset)
            while day <= end {
                if let event = occurrence(on: day, calendar: calendar) { enqueue(event, offset: offset) }
                guard cycle != .once, let next = calendar.date(byAdding: .day, value: 1, to: day),
                      next > day else { break }
                day = next
            }
        }
        if changed || visible {
            notices = queued.isEmpty ? nil : queued
            if start <= now { reminderFrom = now }
        }
        return visible
    }
}
