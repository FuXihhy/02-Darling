import Foundation

extension PlannerEntry {
    /// Only a weekday schedule can skip its chosen first date. Use the same
    /// local occurrence rule as the day grid and reminder delivery.
    func firstOccurrence(calendar: Calendar = .current) -> Date {
        if let first = occurrence(on: date, calendar: calendar) { return first }
        for step in 1...2 {
            if let day = calendar.date(byAdding: .day, value: step, to: date),
               let first = occurrence(on: day, calendar: calendar) { return first }
        }
        return date
    }

    /// A time or title edit shouldn't bring a user looking at a later
    /// occurrence back to the start. A new schedule opens on its first date.
    func selection(afterEditing old: PlannerEntry?, from selected: Date) -> Date {
        let first = firstOccurrence()
        guard let old, cycle != .once, old.cycle == cycle,
              Calendar.current.isDate(old.firstOccurrence(), inSameDayAs: first),
              old.occurrence(on: selected) != nil else { return first }
        return occurrence(on: selected) ?? first
    }

    func expiredOffsets(at now: Date, calendar: Calendar = .current) -> Set<Int> {
        let first = firstOccurrence(calendar: calendar)
        return offsets.filter { trigger(for: first, offset: $0, calendar: calendar) <= now }
    }
}

/// Compute what can still fire when saving. Preserve pending notices when
/// only text changes, and keep all offsets for subsequent dates in a series.
struct CalendarDraft {
    let entry: PlannerEntry
    let first: Date
    let expired: Set<Int>
    let past: Bool
    let preservesSchedule: Bool
    let recordOnly: Bool

    func elapsed(_ minutes: Int, at now: Date, calendar: Calendar = .current) -> Bool {
        entry.cycle == .once && entry.trigger(for: first, offset: minutes, calendar: calendar) <= now
    }

    init(_ draft: PlannerEntry, original: PlannerEntry?, now: Date, calendar: Calendar = .current) {
        var result = draft
        let sameDate = original?.date == draft.date && original?.cycle == draft.cycle && original?.allDay == draft.allDay
        if !sameDate {
            if let interval = calendar.dateInterval(of: .minute, for: draft.date) { result.date = interval.start }
            if draft.cycle == .weekdays {
                let first = result.firstOccurrence(calendar: calendar)
                result.date = PlannerDates.applyingTime(result.date, to: first, in: calendar)
            }
        }
        first = result.firstOccurrence(calendar: calendar)
        expired = result.expiredOffsets(at: now, calendar: calendar)
        past = draft.cycle == .once && first <= now
        preservesSchedule = sameDate && original?.offsets == draft.offsets
        if draft.cycle == .once && !preservesSchedule { result.offsets.subtract(expired) }
        recordOnly = result.offsets.isEmpty && (past || !expired.isEmpty)
        entry = result
    }

    /// Never move the draft across midnight unless the user chooses the
    /// proposed time. If there is no room today, offer tomorrow at 09:00.
    static func suggestedDate(after now: Date, allDay: Bool, calendar: Calendar = .current) -> Date {
        let later = PlannerDates.defaultTime(now, now: now, in: calendar)
        if !allDay && later.timeIntervalSince(now) >= 60 { return later }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86400)
        return PlannerDates.defaultTime(tomorrow, now: now, in: calendar)
    }
}
