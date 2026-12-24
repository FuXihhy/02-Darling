import SwiftUI
import AppKit

enum DarlingJobDelay: String, CaseIterable {
    case later = "半小时后"
    case evening = "今晚 20:00"
    case tomorrow = "明早 09:00"

    func date(now: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .later: return now.addingTimeInterval(1800)
        case .evening: return calendar.date(bySettingHour: 20, minute: 0, second: 0, of: now).flatMap { $0 > now ? $0 : nil }
        case .tomorrow:
            return calendar.date(byAdding: .day, value: 1, to: now).flatMap {
                calendar.date(bySettingHour: 9, minute: 0, second: 0, of: $0)
            }
        }
    }
}

/// Ignore the initial history, reconnection snapshots and duplicate polls. Never persist thread metadata.
struct DarlingJobChanges {
    private var baseline: [String:DarlingJob]?
    private var lastPoll: Date?

    mutating func receive(_ jobs: [DarlingJob], now: Date) -> String? {
        defer {
            baseline = Dictionary(uniqueKeysWithValues: jobs.map { ($0.id,$0) })
            lastPoll = now
        }
        guard let before = baseline, let lastPoll, (0...30).contains(now.timeIntervalSince(lastPoll)) else { return nil }
        var events = Set<String>()
        for job in jobs {
            let previous = before[job.id]
            guard let event = job.status.event, job.updated >= lastPoll.addingTimeInterval(-10),
                  job.updated <= now.addingTimeInterval(60) else { continue }
            if previous?.turn == job.turn && previous?.status.event == event { continue }
            if previous?.turn == job.turn, previous?.status.terminal == true { continue }
            if job.status.terminal && job.end == nil && previous?.status.active != true &&
                previous?.status != .waiting { continue }
            events.insert(event)
        }
        return ["waiting","error","completed","running"].first { events.contains($0) }
    }
}

@MainActor
final class JobStore: ObservableObject {
    // Only these explicit choices are persisted. Legacy previews kept every
    // option in memory, so absence of this file also covers upgrades.
    private struct DisplayPreferences: Codable {
        var enabled: Bool?
        var hidden: Bool?
        var floating: Bool?
        var collapsed: Bool?
        var retention: Int?
    }
    private let settings: URL
    private var restoring = true
    private var stopping = false
    @Published var enabled = false {
        didSet {
            guard oldValue != enabled, !restoring else { return }
            if !stopping { persist() }
            if enabled { refresh() } else { disconnect() }
        }
    }
    @Published private(set) var jobs: [DarlingJob] = []
    @Published private(set) var foreground: [DarlingJob] = []
    @Published private(set) var updated: Date?
    @Published private(set) var issue: String?
    @Published private(set) var notice: String?
    @Published private(set) var preferenceIssue: String?
    @Published var hidden = false {
        didSet { if !restoring && oldValue != hidden { persist(); overlay.dismiss(); syncPanel() } }
    }
    @Published var retention = 5 {
        didSet {
            guard !restoring, oldValue != retention else { return }
            persist()
            order(jobs, at: Date())
        }
    }
    @Published var floating = true {
        didSet { if !restoring && oldValue != floating { persist(); syncPanel() } }
    }
    var suppressOverlay = false { didSet { if oldValue != suppressOverlay { syncPanel() } } }
    @Published var collapsed = false {
        didSet {
            guard !restoring,oldValue != collapsed else {return}
            persist()
            syncPanel(animated:true)
        }
    }
    var onReminder: ((String, Date, URL?) -> Void)?
    var canAddReminder: (() -> Bool)?
    private var recentReminder: (thread: String, date: Date, added: Date)?
    var onEvent: ((String) -> Void)?
    var onShowHome: (() -> Void)?
    var onShowJobs: (() -> Void)?
    var petLevel: (() -> NSWindow.Level)?
    var petFrame: (() -> NSRect?)?
    var activeCount: Int { jobs.filter { $0.status.active }.count }
    var waitingCount: Int { jobs.filter { $0.status == .waiting }.count }

    private let index: DarlingJobIndex
    private var changes = DarlingJobChanges()
    private var polling: Task<Void,Never>?
    private var toast: Task<Void,Never>?
    private var expiry: Task<Void,Never>?
    private var generation = 0
    private let overlay = JobOverlay()
    var overlayFrames: [CGRect] {
        [overlay.panel, overlay.bubble, overlay.flight].compactMap { window in
            guard let window, window.isVisible else { return nil }
            return window.frame
        }
    }
    private var positionPending = false
    private var animationRequested = false
    private var measureRequested = false
    @Published private var cardLimit = 4
    var visibleCards: [DarlingJob] { Array(foreground.prefix(cardLimit)) }
    var completedCount: Int { foreground.filter { $0.status == .ended }.count }

    init(directory: URL, index: DarlingJobIndex = .local) {
        self.index = index
        self.settings = directory.appendingPathComponent("job-display-v1.json")
        if let data = try? Data(contentsOf: settings),
           let prefs = try? JSONDecoder().decode(DisplayPreferences.self, from: data) {
            hidden = prefs.hidden ?? false
            floating = prefs.floating ?? true
            collapsed = prefs.collapsed ?? false
            if let minutes = prefs.retention, [0,1,5,15,30].contains(minutes) { retention = minutes }
            enabled = prefs.enabled ?? false
        }
        restoring = false
        if enabled { refresh() }
    }

    private func persist() {
        let prefs = DisplayPreferences(enabled: enabled, hidden: hidden, floating: floating, collapsed: collapsed, retention: retention)
        do {
            try FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(prefs).write(to: settings, options: .atomic)
            preferenceIssue = nil
        } catch {
            preferenceIssue = "未能保存连接和显示设置。请检查本地数据文件夹是否可写。"
        }
    }

    func stop() {
        // Terminating the app is not a user request to disconnect on next launch.
        stopping = true
        defer { stopping = false }
        if enabled { enabled = false } else { disconnect() }
    }

    private func disconnect() {
        generation &+= 1
        polling?.cancel()
        polling = nil
        changes = DarlingJobChanges()
        recentReminder = nil
        toast?.cancel()
        jobs = []
        updated = nil
        issue = nil
        notice = nil
        foreground = []
        expiry?.cancel()
        expiry = nil
        overlay.tearDown()
    }

    func refresh() {
        guard enabled else { return }
        generation &+= 1
        let token = generation
        polling?.cancel()
        polling = Task { [weak self, index] in
            while !Task.isCancelled {
                let read = Task.detached(priority: .utility) { try index.snapshot() }
                var next: Duration = .seconds(3)
                do {
                    let result = try await withTaskCancellationHandler {
                        try await read.value
                    } onCancel: {
                        read.cancel()
                    }
                    guard let self, self.generation == token, self.enabled, !Task.isCancelled else { return }
                    self.consume(result)
                } catch {
                    guard let self, self.generation == token, self.enabled, !Task.isCancelled else { return }
                    self.issue = error.localizedDescription
                    self.order([], at: Date())
                    self.updated = nil
                    self.changes = DarlingJobChanges()
                    next = .seconds(15)
                }
                do { try await Task.sleep(for: next) } catch { return }
            }
        }
    }

    private func consume(_ result: [DarlingJob]) {
        let now = Date()
        let event = changes.receive(result, now: now)
        updated = now
        if issue != nil { issue = nil }
        order(result, at: now)
        if let event { onEvent?(event) }
    }

    func remainingSeconds(for job: DarlingJob, at now: Date = .now) -> Int {
        guard job.status.terminal, let end = job.end, retention > 0 else { return 0 }
        let age = now.timeIntervalSince(end)
        let limit = TimeInterval(retention) * 60
        guard age >= 0, age < limit else { return 0 }
        return Int(ceil(limit - age))
    }

    private func rank(_ job: DarlingJob, at now: Date) -> Int {
        if job.status == .waiting { return 0 }
        if remainingSeconds(for: job, at: now) > 0 { return 1 }
        if job.status.active { return 2 }
        return 3
    }

    private func order(_ result: [DarlingJob], at now: Date) {
        let sorted = result.sorted {
            let a = rank($0, at: now), b = rank($1, at: now)
            if a != b { return a < b }
            if $0.updated != $1.updated { return $0.updated > $1.updated }
            return $0.id < $1.id
        }
        let cards = sorted.prefix { rank($0, at: now) < 3 }
        if jobs != sorted { jobs = sorted }
        if !foreground.elementsEqual(cards) { foreground = Array(cards) }
        // Retention is relative to each card's original end time, never the
        // poll that discovered it. Do not hold an expired card until next poll.
        expiry?.cancel()
        expiry = nil
        if let end = cards.compactMap({ $0.status.terminal ? $0.end : nil }).min() {
            let wait = max(0.01, end.addingTimeInterval(TimeInterval(retention) * 60).timeIntervalSinceNow)
            expiry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                guard let self, self.enabled, !Task.isCancelled else { return }
                self.order(self.jobs, at: Date())
            }
        }
        syncPanel()
    }

    func open(_ job: DarlingJob) {
        guard enabled, let url = job.link, NSWorkspace.shared.open(url) else {
            showNotice("无法打开本地会话，请检查 Codex 是否已安装。")
            return
        }
    }

    @discardableResult
    func remind(_ job: DarlingJob, _ delay: DarlingJobDelay) -> Bool {
        guard let date = delay.date(now: Date()) else { showNotice("这个时间已过，请重新选择。"); return false }
        return remind(job, at: date)
    }

    @discardableResult
    func remind(_ job: DarlingJob, at date: Date) -> Bool {
        let now = Date()
        guard date > now else { showNotice("这个时间已过，请重新选择。"); return false }
        guard enabled, let callback = onReminder, let url = job.link,
              canAddReminder?() != false else { showNotice("日历暂不可写，提醒未添加。"); return false }
        // Debounce repeated taps without persisting a second copy of reminder data.
        if let last = recentReminder, last.thread == job.id,
           abs(last.date.timeIntervalSince(date)) < 5, now.timeIntervalSince(last.added) < 5 {
            showNotice("刚刚已添加这条提醒。")
            return false
        }
        callback(hidden ? "查看 Codex 对话" : "查看「\(job.label(hidden: false))」", date, url)
        recentReminder = (job.id,date,now)
        showNotice("已添加提醒 · " + date.formatted(.dateTime.month().day().hour().minute()))
        return true
    }

    private func showNotice(_ text: String) {
        toast?.cancel()
        notice = text
        toast = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            self?.notice = nil
        }
    }

    func reposition() {
        overlay.reposition()
        syncPanel()
    }

    func followPetIfNeeded() {
        if overlay.panel != nil { syncPanel(measure:false) }
    }

    func setCardLimit(_ newValue:Int) -> Bool {
        guard newValue != cardLimit else {return false}
        cardLimit=newValue
        return true
    }

    private var canPresent: Bool {
        enabled && floating && !suppressOverlay && !foreground.isEmpty
    }

    private func syncPanel(animated:Bool=false,measure:Bool=true) {
        if !canPresent {
            animationRequested=false
            overlay.dismiss()
            return
        }
        // Coalesce repeated movement notifications; dragging need not remeasure
        // every card. A click arriving in the same iteration still animates.
        animationRequested = animationRequested || animated
        measureRequested = measureRequested || measure
        guard !positionPending else {return}
        positionPending=true
        DispatchQueue.main.async { [weak self] in
            guard let self else {return}
            self.positionPending=false
            guard self.canPresent else {return}
            let animate=self.animationRequested,measure=self.measureRequested
            self.animationRequested=false
            self.measureRequested=false
            self.overlay.layout(self,requestAnimation:animate,remeasure:measure)
        }
    }

    static let floatingWidth: CGFloat = 316

    static func floatingFrame(size: CGSize, in visible: CGRect, anchor: CGRect?, dragged: CGRect?) -> CGRect {
        let size = CGSize(width: min(visible.width, size.width), height: min(visible.height, size.height))
        var x = visible.maxX - size.width - 24
        var y = visible.maxY - size.height - 32
        if let dragged {
            x = dragged.minX
            y = dragged.maxY - size.height
        } else if let anchor {
            let right = visible.maxX - anchor.maxX
            let left = anchor.minX - visible.minX
            x = right >= size.width + 8 || right > left ? anchor.maxX + 8 : anchor.minX - 8 - size.width
            y = anchor.maxY - size.height
            if max(right, left) < size.width + 8 {
                if visible.maxY - anchor.maxY >= size.height + 8 { y = anchor.maxY + 8 }
                else if anchor.minY - visible.minY >= size.height + 8 { y = anchor.minY - 8 - size.height }
            }
            // In a corner the thought can only fit beside the horn. Reserve
            // that space before pinning the stack to the screen's work area.
            let thought=JobBubblePlacement(pet:anchor,panel:.null,workArea:visible).frame
            let box=CGRect(x:x,y:max(visible.minY,min(visible.maxY-size.height,y)),width:size.width,height:size.height)
            if box.intersects(thought) {
                if box.minY>=anchor.maxY {y=thought.maxY+4}
                else if box.maxY<=anchor.minY {y=thought.minY-size.height-4}
                else if box.midX>=anchor.midX {x=thought.maxX+4}
                else {x=thought.minX-size.width-4}
            }
        }
        return CGRect(x: max(visible.minX,min(x,visible.maxX - size.width)),
                      y: max(visible.minY,min(y,visible.maxY - size.height)), width:size.width, height:size.height)
    }

    #if QA
    var testingPanel: NSPanel? { overlay.panel }
    var testingBubble: NSPanel? { overlay.bubble }
    var testingOverlay: JobOverlay { overlay }

    // A disconnected store can render the same sample in tests and the
    // dashboard preview without polling a real index or saving preferences.
    func previewCards(now: Date = .now, showPanel: Bool = false) {
        precondition(!enabled)
        if showPanel {
            restoring = true
            enabled = true
            restoring = false
        }
        func card(_ n: Int, _ title: String, _ project: String, _ state: DarlingJobStatus,
                  _ elapsed: TimeInterval, age: TimeInterval = 0) -> DarlingJob {
            let stamp = now.addingTimeInterval(-age)
            return DarlingJob(id: "thr_fixture_\(n)", turn: "1", project: project, status: state,
                              updated: stamp, start: stamp.addingTimeInterval(-elapsed),
                              end: state.terminal ? stamp : nil, duration: state.terminal ? elapsed : nil,
                              conversation: title)
        }
        updated = now
        order([
            card(1, "整理本周的阅读笔记", "读书会", .ended, 56, age: 4),
            card(2, "校对活动海报文案", "周末花店", .ended, 43, age: 8),
            card(3, "检查新建日程的日期选择", "桌面工具", .thinking, 3),
            card(4, "生成壁纸预览图", "插画集", .running, 12, age: 1)
        ], at: now)
    }
    #endif

    func beginDrag() { overlay.beginDrag() }
}
