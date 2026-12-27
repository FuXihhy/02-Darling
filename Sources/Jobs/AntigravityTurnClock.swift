import Foundation

/// Antigravity publishes status, input time and last modification separately.
/// Resolve the running interval before computing events, ordering or expiry.
/// Retain only timing data, never titles or paths. Each store owns its clock.
struct AntigravityTurnClock {
    private struct Interval {
        let key: String
        let observed: Date
        var input: Date?
        var start: Date?
        var end: Date?
        var estimated: Bool
        var lastSeen: Date
    }

    private var intervals: [String: Interval] = [:]
    // Two normal polling intervals. An older input on first contact can belong
    // to an earlier run, so distinguish observation time from reported time.
    private let tolerance: TimeInterval = 6

    mutating func apply(_ jobs: [DarlingJob], now: Date) -> [DarlingJob] {
        let ids = Set(jobs.map(\.id))
        intervals = intervals.filter { ids.contains($0.key) || now.timeIntervalSince($0.value.lastSeen) <= 90 }
        return jobs.map { resolve($0, now: now) }
    }

    private mutating func resolve(_ job: DarlingJob, now: Date) -> DarlingJob {
        guard job.source == .antigravity, job.status != .unknown else { return job }
        let previous = intervals[job.id]
        let input = job.start.flatMap { $0 <= now ? $0 : nil }
        // The provider can also timestamp an input just *after* entering
        // RUNNING. Treat a near-simultaneous backfill as the same observed run.
        let backfill = previous.map { old in
            old.estimated && input != old.input &&
                abs((input ?? .distantPast).timeIntervalSince(old.observed)) <= tolerance
        } ?? false
        var span: Interval
        if var old = previous, old.end == nil,
           backfill || input == old.input || (input ?? .distantPast) <= old.observed {
            // A late timestamp belongs to this turn only if it is close to the
            // first observation. Keep the original event key during correction.
            // Even a stale, late-populated input is useful as a deduplication
            // marker when the provider next republishes the completed record.
            if old.estimated, let input { old.input = input }
            if backfill, let input {
                old.start = min(input, old.observed)
                old.estimated = false
            }
            span = old
        } else if let old = previous, old.end != nil, job.status.terminal, old.input == input {
            // Renaming or annotating an idle conversation changes modified time.
            // It must not add duration or bring its expired card back.
            span = old
        } else {
            let fresh = input.map { date in
                now.timeIntervalSince(date) <= tolerance && date > (previous?.end ?? .distantPast)
            } ?? false
            let estimated = !job.status.terminal && !fresh
            span = Interval(key: estimated ? "observed-\(now.timeIntervalSince1970)" : job.turn,
                            observed: now, input: input, start: estimated ? now : input,
                            end: nil, estimated: estimated, lastSeen: now)
        }
        if job.status.terminal, span.end == nil {
            if let finish = job.end, finish >= (span.start ?? .distantPast), finish <= now {
                span.end = finish
            } else if let previous, previous.end == nil {
                span.end = now
            } else {
                // Historical rows without valid dates cannot establish an end.
                return job
            }
        }
        span.lastSeen = now
        intervals[job.id] = span
        let updated = span.end ?? max(span.observed, job.updated)
        let stale = job.updated == .distantPast && now.timeIntervalSince(span.observed) > 1800
        return DarlingJob(id: job.id, turn: span.key, project: job.project, status: stale ? .unknown : job.status,
                          updated: updated, start: span.start, end: span.end, duration: nil,
                          conversation: job.conversation, source: .antigravity, observedTime: span.estimated)
    }
}
