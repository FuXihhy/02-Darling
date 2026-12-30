import Foundation

/// Freeze exactly the preview the user selects. No paths, identifiers, note
/// content, tool events, or accumulated chat history enter this projection.
@MainActor enum ChatSummary {
    static func excerpt(_ kind:ChatAttachment, names:Bool, context c:CompanionContext,
                        memory:CompanionMemory?) -> ChatExcerpt? {
        var lines = [String]()
        func short(_ value:String) -> String {
            let text = value.split(whereSeparator:\.isWhitespace).joined(separator:" ")
            // Inspect the entire label before truncation. A path or thread ID
            // may follow ordinary text, including Chinese without a separator.
            let check = text.precomposedStringWithCompatibilityMapping
            guard check.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\")) == nil,
                  check.range(of: #"(?i)thr_[a-z0-9_-]+|[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}"#,
                              options: .regularExpression) == nil else {return ""}
            return String(text.prefix(50))
        }
        func jobName(_ job:DarlingJob) -> String {
            guard names && c.named else { return "" }
            let label = short(job.project == "未分组" ? (job.conversation ?? "") : job.project)
            return label.isEmpty ? "" : " · " + label
        }
        switch kind {
        case .agenda:
            guard c.schedule != .off else {return nil}
            for offset in 0...1 {
                guard let day = c.calendar.date(byAdding:.day,value:offset,to:c.now) else { continue }
                let rows = c.entries.compactMap { e -> (Date,String)? in
                    guard let t = e.occurrence(on:day,calendar:c.calendar), !e.isDone(t),
                          !e.offsets.isEmpty, e.deferred == nil, e.allDay || t >= c.now,
                          e.notices?.contains(where:{$0.occurrence == t}) != true else {return nil}
                    let when = e.allDay ? "全天" : String(format:"%02d:%02d",c.calendar.component(.hour,from:t),
                                                            c.calendar.component(.minute,from:t))
                    let linked = ["codex","darling-job"].contains(e.link?.scheme?.lowercased() ?? "")
                    let title = names && c.schedule == .title && e.noteID == nil && !linked ? short(e.title) : ""
                    return (t, (offset == 0 ? "今天 " : "明天 ") + when + (title.isEmpty ? "" : " · " + title))
                }.sorted {$0.0 < $1.0}
                lines += rows.prefix(4).map(\.1)
            }
        case .work:
            guard c.options.work else { return nil }
            for job in c.jobs where job.status.active || job.needsAttention ||
                (job.status.terminal && job.end.map { (0...300).contains(c.now.timeIntervalSince($0)) } == true) {
                let pending = job.pendingQuestions > 0 ? " · 待答 \(job.pendingQuestions)" : ""
                lines.append(job.source.displayName + " · " + job.status.rawValue + pending + jobName(job))
            }
        case .recent:
            guard let memory, c.options.days > 0 else {return nil}
            if c.schedule != .off && memory.completedYesterday(now:c.now,calendar:c.calendar) {
                lines.append("昨天勾选过日程")
            }
            if c.named {
                for job in c.jobs where memory.remembers(job,now:c.now,calendar:c.calendar) {
                    guard let date = job.start else {continue}
                    let d = c.calendar.dateComponents([.day],from:c.calendar.startOfDay(for:date),to:c.calendar.startOfDay(for:c.now)).day ?? 0
                    let when = d == 0 ? "今天" : d == 1 ? "昨天" : "\(d) 天前"
                    let line = when + " · " + job.source.displayName + " 有一轮工作" + jobName(job)
                    if !lines.contains(line) { lines.append(line) }
                }
            }
        }
        guard !lines.isEmpty else {return nil}
        return ChatExcerpt(kind:kind,text:lines.prefix(8).joined(separator:"\n"))
    }
}
