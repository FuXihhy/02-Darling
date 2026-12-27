import Foundation

/// A cue names the gesture or the precise change that prompted this turn.
/// The catalogue never receives raw records. Only two small placeholders in
/// an authored phrase can be substituted; user text stays in a separate row.
enum CompanionCue {
    case interact, hover, petting, idle, wake, proximity, arrival(Date?)
    case completion(UUID, Date), job(String)
}

struct CompanionContext {
    let now: Date
    let calendar: Calendar
    var options: CompanionOptions
    let schedule: HoverSchedule
    var entries: [PlannerEntry] = []
    var jobs: [DarlingJob] = []
    var privateJobs = false
    var incomplete = false
    var edge: PeekEdge?
    var focus = false
    var music = false
    var mood: PetMood.Feeling = .curious
    var named: Bool { options.work && !privateJobs }
    var hour: Int { calendar.component(.hour, from:now) }
    var late: Bool { hour < 6 || hour >= 23 }
}

struct CompanionReply {
    let topic: CompanionTopic
    let line: HoverLine
    let action: Routine
}

@MainActor struct CompanionDialogue {
    private struct Subject {
        var topic: CompanionTopic
        var key: String? = nil
        var time = ""
        var detail: String? = nil
        var day: Date? = nil
        var work = false
        var target: DarlingJob?
        var cooldown: TimeInterval = 1800
        init(_ topic:CompanionTopic) {self.topic = topic}
    }
    private var recent = [String]()
    private var lastActions = [Routine]()
    private var lastTopics = [CompanionTopic]()
    private var mentions = [String:Date]()
    private var previousTap = Date.distantPast
    private var chain = 0
    private var personalityTurn = 0
    private var lastContact: Date?
    private var lastReply = Date.distantPast
    private var lastEvent = Date.distantPast
    private(set) var nextAside = Date.distantPast
    private(set) var greeted = Date.distantPast

    init(greeted:Date = .distantPast) { self.greeted = greeted }

    mutating func delayAsides(until date:Date) { nextAside = date }
    private func available(_ item:Subject, now:Date) -> Bool {
        guard let key = item.key, let last = mentions[key] else {return true}
        return now.timeIntervalSince(last) >= item.cooldown
    }

    /// Throttling happens before choosing a phrase. Unread formal reminders,
    /// pending input and window visibility are checked by the presenter.
    mutating func next(_ cue:CompanionCue, context c: CompanionContext, memory: CompanionMemory) -> CompanionReply? {
        guard c.options.local else {return nil}
        let now = c.now
        var direct = false, event = false
        switch cue {
        case .interact, .hover, .petting: direct = true
        case .completion, .job, .proximity: event = true
        case .idle, .wake, .arrival: break
        }
        if !direct {
            guard c.options.proactive, !c.focus else {return nil}
            if now >= lastReply && now.timeIntervalSince(lastReply) < 12 {return nil}
            switch cue {
            case .idle: guard now >= nextAside || (greeted != .distantPast && c.hour >= 6 &&
                !c.calendar.isDate(greeted,inSameDayAs:now)) else {return nil}
            case .proximity: guard now.timeIntervalSince(lastReply) >= 600 else {return nil}
            case .job(let kind):
                guard kind == "waiting" || kind == "error" || now.timeIntervalSince(lastEvent) >= 120 else {return nil}
            case .completion: break
            case .arrival, .wake:
                if now.timeIntervalSince(lastReply) < 120 {return nil}
            default: break
            }
        }
        if c.focus, case .hover = cue {return nil}
        mentions = mentions.filter { (0..<86400).contains(now.timeIntervalSince($0.value)) }
        let first = !c.calendar.isDate(greeted, inSameDayAs:now)
        let chosen: Subject
        switch cue {
        case .proximity:
            guard c.schedule != .off, let item = planned(c,first:false),
                  let day = item.day, (600...900).contains(day.timeIntervalSince(now)),
                  available(item,now:now) else {return nil}
            chosen = item
        case .petting:
            chosen = Subject(.petting)
        case .interact:
            chain = (0..<9).contains(now.timeIntervalSince(previousTap)) ? chain + 1 : 1
            previousTap = now
            if c.focus { chosen = Subject(.focus) }
            else if chain == 2 { chosen = Subject(.second) }
            else if chain == 3 { chosen = Subject(.third) }
            else if chain == 4 { chosen = Subject(.tease) }
            else if chain > 4 { chosen = ambient(c, first:false) }
            else { chosen = contextTopic(c, memory:memory, first:first, request:true) }
        case .completion(let id,let date):
            guard let item = completion(id,date,c), available(item,now:now) else {return nil}
            chosen = item
        case .job(let kind):
            guard let item = work(c,memory:memory,kind:kind), available(item,now:now) else {return nil}
            chosen = item
        case .arrival(let since):
            if c.options.work, let since,
               let finished = c.jobs.first(where: { j in
                   j.status == .ended && j.end.map { $0 > since && $0 <= now } == true
               }), available(jobSubject(.backToWork,finished,c),now:now) {
                chosen = jobSubject(.backToWork,finished,c)
            } else {chosen = Subject(.recall)}
        case .wake:
            let imminent = planned(c,first:first)
            if let imminent, [.soon,.imminent,.beforeWorkEvent].contains(imminent.topic), available(imminent,now:now) {
                chosen = imminent
            } else { chosen = Subject(.wake) }
        case .idle, .hover:
            chosen = contextTopic(c,memory:memory,first:first,request:direct)
        }
        if let key = chosen.key {mentions[key] = now}
        if first {greeted = now}
        if event {lastEvent = now}
        if direct {lastContact = now}
        if !direct || nextAside < now { nextAside = now.addingTimeInterval(c.options.interval) }
        lastReply = now
        return render(chosen, c)
    }

    private mutating func contextTopic(_ c:CompanionContext,memory:CompanionMemory,first:Bool,request:Bool) -> Subject {
        let plan = planned(c,first:first)
        let job = work(c,memory:memory,kind:nil)
        let candidates = [plan,job].compactMap {$0}.filter {available($0, now:c.now)}
        if let urgent = candidates.first(where:{[.imminent,.beforeWorkEvent,.waiting,.failed].contains($0.topic)}) {
            return urgent
        }
        if let job, [.mixed,.parallel,.selfDev,.yesterday,.familiar,.revisit,.longRun].contains(job.topic),
           available(job,now:c.now), plan?.topic != .soon {return job}
        if let other = candidates.first(where:{$0.topic != .free && $0.topic != .later}) {return other}
        if c.schedule != .off && c.options.days > 1 && memory.completedYesterday(now:c.now,calendar:c.calendar) {
            var item = Subject(.yesterdayDone)
            item.key = "yesterdayDone";item.cooldown = 23*3600
            if available(item,now:c.now) {return item}
        }
        if let item = candidates.first, first || request {return item}
        if !request, !c.late, let lastContact, c.now.timeIntervalSince(lastContact) >= 7200,
           c.options.personality != .quiet, !lastTopics.contains(.miss) {return Subject(.miss)}
        return ambient(c,first:first)
    }

    private mutating func ambient(_ c:CompanionContext, first:Bool) -> Subject {
        personalityTurn += 1
        if c.music && !lastTopics.contains(.music) {return Subject(.music)}
        if c.late && !lastTopics.contains(.night) {return Subject(.night)}
        if first && (6..<11).contains(c.hour) {return Subject(.morning)}
        let favorite:CompanionTopic
        switch c.options.personality {
        case .quiet: favorite = .quiet
        case .fond: favorite = .fond
        case .playful: favorite = .playful
        case .natural:
            switch c.mood {
            case .affectionate: favorite = .fond
            case .drowsy: favorite = .quiet
            case .happy: favorite = .playful
            case .curious: favorite = .hello
            }
        }
        if !lastTopics.prefix(1).contains(favorite) && personalityTurn % 3 != 0 {return Subject(favorite)}
        let other:[CompanionTopic] = c.options.personality == .quiet || c.late ?
            [.quiet,.idle,.hello]:[.idle,.hello,.playful,.fond]
        return Subject(other.filter{!lastTopics.contains($0)}.randomElement() ?? .idle)
    }

    private func completion(_ id:UUID,_ date:Date,_ c:CompanionContext) -> Subject? {
        guard c.schedule != .off, let entry = c.entries.first(where:{$0.id == id}),
              entry.occurrence(on:date,calendar:c.calendar) == date,
              entry.isDone(date), !entry.offsets.isEmpty else {return nil}
        let all = c.calendar.isDate(date,inSameDayAs:c.now) && c.entries.allSatisfy {
            guard let day = $0.occurrence(on:date,calendar:c.calendar) else {return true}
            return $0.isDone(day)
        }
        var item = agendaSubject(all ? .allDone:.completed, entry, date, c)
        item.key = "done-" + (item.key ?? "")
        item.cooldown = 86400
        return item
    }

    private func agendaSubject(_ topic: CompanionTopic, _ entry:PlannerEntry, _ occurrence:Date, _ c:CompanionContext) -> Subject {
        var s = Subject(topic)
        s.key = entry.id.uuidString + "/" + String(occurrence.timeIntervalSince1970)
        s.cooldown = 12*3600
        let timing = ReminderTiming(occurrence,at:c.now,allDay:entry.allDay,calendar:c.calendar)
        let when = (timing.day.isEmpty ? timing.date:timing.day) + " " + timing.time
        s.time = timing.time
        let linkedJob = ["codex","darling-job"].contains(entry.link?.scheme?.lowercased() ?? "")
        let title = c.schedule == .title && (!linkedJob || c.named) ? short(entry.title):""
        s.detail = title.isEmpty ? when : when + " · " + title
        s.day = occurrence
        return s
    }

    private func planned(_ c:CompanionContext,first:Bool) -> Subject? {
        guard c.schedule != .off else {return nil}
        let now = c.now, cal = c.calendar
        var today = false, future = [(PlannerEntry,Date)](), recentEvent:(PlannerEntry,Date)?
        let tomorrow = cal.date(byAdding:.day,value:1,to:now)
        for entry in c.entries {
            if entry.occurrence(on:now,calendar:cal) != nil { today = true }
            guard !entry.offsets.isEmpty, !entry.allDay, entry.deferred == nil else {continue}
            for day in [now,tomorrow].compactMap({$0}) {
                guard let date = entry.occurrence(on:day,calendar:cal), !entry.isDone(date),
                      entry.notices?.contains(where:{$0.occurrence == date}) != true else {continue}
                let delta = date.timeIntervalSince(now)
                if (-5400 ... -1800).contains(delta), cal.isDate(now,inSameDayAs:date) {
                    if date > (recentEvent?.1 ?? .distantPast) {recentEvent = (entry,date)}
                }
                guard delta > 180, (cal.isDate(now,inSameDayAs:date) || c.hour >= 18 || delta <= 7200) else {continue}
                // Avoid repeating a prior alert or talking over the next one.
                let conflict = entry.offsets.contains { offset in
                    let fire = entry.trigger(for:date,offset:offset,calendar:cal)
                    return abs(fire.timeIntervalSince(now)) <= 600 ||
                        entry.delivered.contains("\(entry.key(date))/\(offset)")
                }
                if !conflict { future.append((entry,date)) }
            }
        }
        if let (entry,date) = future.min(by:{$0.1 < $1.1}) {
            let delta = date.timeIntervalSince(now)
            let topic: CompanionTopic
            if !cal.isDate(now,inSameDayAs:date) {topic = .tomorrow}
            else if c.options.work && c.jobs.contains(where:{$0.status.active}) && delta <= 3600 {topic = .beforeWorkEvent}
            else if delta <= 900 {topic = .imminent}
            else if delta <= 7200 {topic = .soon}
            else if first && future.filter({cal.isDate($0.1,inSameDayAs:now)}).count >= 3 {topic = .fullDay}
            else if first && c.hour < 11 && cal.component(.hour,from:date) < 12 {topic = .early}
            else {topic = .today}
            return agendaSubject(topic,entry,date,c)
        }
        if let (entry,date) = recentEvent, c.schedule == .title {return agendaSubject(.later,entry,date,c)}
        if !today, first, (6..<17).contains(c.hour) {
            var item = Subject(.free)
            item.key = "clearDay";item.cooldown = 86400
            return item
        }
        return nil
    }

    private func short(_ value:String) -> String {
        let clean = value.split(whereSeparator:\.isWhitespace).joined(separator:" ")
        return clean.count <= 16 ? clean : String(clean.prefix(15)) + "…"
    }

    private func jobSubject(_ topic: CompanionTopic, _ job:DarlingJob, _ c:CompanionContext) -> Subject {
        var s = Subject(topic)
        let group = job.source.rawValue + "-" + job.id + "-" + job.turn
        s.key = group + "-" + topic.rawValue
        s.work = true
        s.target = job
        let name = job.project.isEmpty || job.project == "未分组" ? (job.conversation ?? "") : job.project
        let title = c.named && !DarlingJob.validID(name) ? short(name):""
        let status = job.pendingQuestions > 0 ? "有问题等你回答" : job.status.rawValue
        s.detail = (title.isEmpty ? job.source.displayName : title) + " · " + status
        return s
    }

    private func work(_ c: CompanionContext, memory:CompanionMemory, kind:String?) -> Subject? {
        guard c.options.work else {return nil}
        let active = c.jobs.filter { $0.status.active }
        let waiting = c.jobs.filter { $0.needsAttention }
        let ended = c.jobs.filter { job in
            guard job.status == .ended,let end = job.end else {return false}
            return (0...300).contains(c.now.timeIntervalSince(end))
        }
        if kind == nil || kind == "waiting", let target = waiting.first {
            return jobSubject(.waiting,target,c)
        }
        if kind == nil || kind == "error",let target = c.jobs.first(where:{ job in
            job.status == .failed && job.end.map{(0...120).contains(c.now.timeIntervalSince($0))} == true
        }) {return jobSubject(.failed,target,c)}
        if kind == "completed" || kind == nil, let finished = ended.first {
            if !active.isEmpty {
                var s = jobSubject(.mixed,finished,c)
                s.target = nil
                s.detail = "\(ended.count) 轮结束 · \(active.count) 运行中"
                return s
            }
            if waiting.isEmpty {
                let uncertain = c.incomplete || c.jobs.contains(where:{$0.status == .unknown})
                return jobSubject(uncertain ? .ended:.afterWork,finished,c)
            }
        }
        guard kind == nil || kind == "running" else {return nil}
        guard let job = active.first else {
            guard kind == nil, c.named, c.options.days > 0, !c.incomplete,
                  !c.jobs.contains(where:{$0.status == .unknown}) else {return nil}
            for prior in c.jobs where memory.remembers(prior,now:c.now,calendar:c.calendar) {
                guard let start = prior.start, let end = prior.end, end >= start,
                      c.now.timeIntervalSince(end) >= 1800 else {continue}
                let timing = ReminderTiming(start,at:c.now,allDay:false,calendar:c.calendar)
                let day = timing.day.isEmpty ? timing.date:timing.day
                let name = prior.project == "未分组" ? prior.conversation ?? "" : prior.project
                guard !name.isEmpty,!DarlingJob.validID(name) else {continue}
                var s = jobSubject(c.calendar.isDate(c.now,inSameDayAs:start) ? .earlierToday:.lookingBack,prior,c)
                s.detail = day + " · " + short(name)
                s.cooldown = 12*3600
                if available(s,now:c.now) {return s}
            }
            return nil
        }
        if active.count > 1 {
            var s = jobSubject(.parallel,job,c)
            s.target = nil
            s.detail = "\(active.count) 项运行中"
            return s
        }
        if !job.observedTime, let start = job.start, (3600...86400).contains(c.now.timeIntervalSince(start)) {
            return jobSubject(.longRun,job,c)
        }
        guard c.named else {return jobSubject(.working,job,c)}
        if c.options.days > 1, let relation = memory.relation(to:job,now:c.now,calendar:c.calendar) {
            switch relation {
            case .yesterday: return jobSubject(.yesterday,job,c)
            case .familiar: return jobSubject(.familiar,job,c)
            case .revisit: return jobSubject(.revisit,job,c)
            case .changed: return jobSubject(.changed,job,c)
            }
        }
        let name = (job.project + " " + (job.conversation ?? "")).lowercased()
        let topic: CompanionTopic
        func mentions(_ words:[String]) -> Bool { words.contains {name.contains($0)} }
        if mentions(["02-darling","02 · darling","zero-two-desktop-pet","02桌宠","02 桌宠"]) {
            topic = .selfDev
        } else if mentions(["代数","几何","理论物理","场论","量子","algebra","geometry","数学","数学物理","scft","macdonald"]) {
            topic = .math
        } else if mentions(["论文","写作","稿件","manuscript","overleaf","latex"]) {
            topic = .writing
        } else if mentions(["代码","程序","开发","插件","调试","swift","debug","python","编译","编程"]) {
            topic = .coding
        } else {topic = .working}
        return jobSubject(topic,job,c)
    }

    private mutating func render(_ s: Subject, _ c: CompanionContext) -> CompanionReply {
        let entries = CompanionLines.options(s.topic).filter { c.edge == nil || InteractionDialogue.face.contains($0.action) }
        // When all face-compatible phrases have been used, rotate the oldest
        // one back into circulation instead of playing a full-body action.
        let oldest = entries.map {recent.firstIndex(of:$0.text) ?? Int.max}.max()
        var choices = entries.filter { (recent.firstIndex(of:$0.text) ?? Int.max) == oldest }
        let fresh = choices.filter{!lastActions.contains($0.action)}
        if !fresh.isEmpty {choices = fresh}
        let preferred: [Routine]
        switch c.options.personality {
        case .natural: preferred = c.mood.favorites
        case .fond: preferred = [.pat,.shy,.pout]
        case .playful: preferred = [.wink,.hop,.sweet,.taste,.tiptoe]
        case .quiet: preferred = [.tilt,.nod,.shy]
        }
        let phrase = (choices + choices.filter{preferred.contains($0.action)}).randomElement()!
        let action = phrase.action
        recent = [phrase.text] + recent.prefix(18)
        lastActions = [action] + lastActions.prefix(1)
        lastTopics = [s.topic] + lastTopics.prefix(1)
        let text = phrase.text.replacingOccurrences(of:"{time}",with:s.time)
            .replacingOccurrences(of:"{name}",with:c.options.name)
        let symbol = s.work ? "briefcase.fill":(s.day != nil ? "calendar":InteractionDialogue.line(for:action,text:text).symbol)
        let line = HoverLine(symbol:symbol,text:text,detail:s.detail,calendarDay:s.day,opensWork:s.work,
                             workID:s.target?.id,workSource:s.target?.source)
        return .init(topic:s.topic,line:line,action:action)
    }
}
