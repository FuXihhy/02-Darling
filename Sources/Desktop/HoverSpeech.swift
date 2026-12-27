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
    var calendarDay: Date?
    var opensWork = false
    var workID: String?
    var workSource: DarlingJobSource?
    var hasLink: Bool { calendarDay != nil || opensWork }
}

/// Only the visible part of a gesture should carry the punchline. A peeking
/// face has no hands, and a focused user gets a quieter set of replies.
struct InteractionDialogue {
    struct Reply {
        let action: Routine
        let line: HoverLine
    }
    static let face: Set<Routine> = [.wink, .pat, .pout, .shy]
    static let quiet: Set<Routine> = [.wink, .pat, .shy, .nod, .tilt]
    static let scripts: [(Routine, [String])] = [
        (.wink, ["看见啦，Darling。", "刚才那下，只给你看哦。", "眨一下眼，算我们说好了。"]),
        (.pat, ["再摸一会儿，好不好？", "嗯……就是这里。", "今天的摸摸头，收到了。"]),
        (.pout, ["哼，终于想起我啦？", "不许偷偷拿走我的糖。", "哄一下我就好啦。"]),
        (.shy, ["你这么看着我，我会脸红的。", "别笑嘛，Darling。", "靠这么近，犯规哦。"]),
        (.nod, ["嗯嗯，我听到啦。", "好呀，都听你的。", "说好了哦，不许反悔。"]),
        (.tilt, ["嗯？你在叫我吗？", "再说一遍嘛，我在听。", "今天有什么小秘密？"]),
        (.taste, ["最后一颗，分你一半。", "唔，今天是薄荷味。", "尝一口吗，Darling？"]),
        (.sweet, ["猜猜看，能转几圈？", "看好啦，糖果魔术！", "糖也会跳舞哦。"]),
        (.tiptoe, ["你在看什么呀？", "让我也看一眼嘛。", "再高一点就能看见啦。"]),
        (.butterfly, ["嘘，蝴蝶也想尝尝糖呢。", "快看，来了位小客人。", "别动，它要落下来了。"]),
        (.hop, ["看！差一点就够到云了。", "这次跳得够高吧？", "一、二，跳！"]),
        (.cheer, ["耶！给你一颗小星星。", "今天也给你加油！", "最棒的搭档，举手！"]),
        (.sneeze, ["啊嚏！你又想我啦？", "是谁在偷偷念叨我？", "唔……鼻子好痒。"])
    ]
    private var recent: [Routine] = []
    private var lastText: [Routine: String] = [:]
    static func line(for action: Routine, text: String) -> HoverLine {
        let symbol: String
        switch action {
        case .pat: symbol = "heart.fill"
        case .butterfly: symbol = "butterfly"
        default: symbol = action.icon
        }
        return .init(symbol: symbol, text: text)
    }
    mutating func next(mood: PetMood.Feeling, edge: PeekEdge?, focusing: Bool) -> Reply {
        let available = Self.scripts.filter { action, _ in
            (edge == nil || Self.face.contains(action)) && (!focusing || Self.quiet.contains(action))
        }
        // Even focused + peeking has three options, so a third tap still varies.
        let pool = available.filter { !recent.contains($0.0) }
        let (action, choices) = (pool + pool.filter { mood.favorites.contains($0.0) }).randomElement()!
        var lines = choices
        switch (mood, action) {
        case (.drowsy, .nod): lines.insert("嗯……我还醒着呢。", at: 0)
        case (.drowsy, .shy): lines.insert("差点就梦见你了。", at: 0)
        case (.affectionate, .pat): lines.insert("想赖在你身边，再一会儿。", at: 0)
        case (.happy, .wink): lines.insert("又见面啦，Darling！", at: 0)
        default: break
        }
        if focusing {
            switch action {
            case .wink: lines = ["嘘，这是我们的暗号。", "看见你啦，继续吧。"]
            case .pat: lines = ["摸一下，就陪你安静坐好。", "嗯，手借我枕一会儿。"]
            case .shy: lines = ["偷偷看你一眼就好。", "我就在这里陪你。"]
            case .nod: lines = ["嗯，我会轻轻的。", "慢慢来，我等你。"]
            default: lines = ["我在听，小声说就好。", "要我陪你想一想吗？"]
            }
        }
        let text = lines.filter { $0 != lastText[action] }.randomElement()!
        recent = [action] + recent.prefix(1)
        lastText[action] = text
        return Reply(action: action, line: Self.line(for: action, text: text))
    }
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
                        return HoverLine(symbol: "calendar", text: clock + "，记得哦", detail: short, calendarDay: date)
                    }
                }
                return HoverLine(symbol: "calendar", text: clock + " 有安排哦。", calendarDay: date)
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
