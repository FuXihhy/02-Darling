import AppKit
import Combine

/// The app owns exactly one of these. Classic mode does not instantiate the
/// diary, install a polling loop, or enqueue any additional spoken prompts.
@MainActor final class LocalCompanion: ObservableObject {
    private let preferences: UserDefaults
    private let directory: URL
    private let pet: PetControls
    private let planner: PlannerStore
    private let jobs: JobStore
    private weak var speaker: HoverSpeaker?
    private weak var panel: PetPanel?
    let chat: ChatSession
    private var cancellation: AnyCancellable?
    private var issueObserver: AnyCancellable?
    private var diary: CompanionMemory?
    private var dialogue: CompanionDialogue
    private var pending: DispatchWorkItem?
    private var queuedPriority = 0
    private var welcomeAfter: Date?
    private var hiddenAt: Date?
    private var started = false
    private var previousSchedule: HoverSchedule
    private var wasVisible: Bool
    private var lastSweep: Date?
    private var lastCheck = Date.distantPast
    private var lastProximity = Date.distantPast
    private static let key = "localCompanion.v1"
    private static let greetingKey = "localHello.v1"

    @Published private(set) var issue: String?
    @Published var options: CompanionOptions {
        didSet {
            guard options != oldValue else {return}
            chat.enable(options.mode == .model)
            if oldValue.work != options.work || oldValue.days != options.days { chat.revokeContext() }
            if let data = try? JSONEncoder().encode(options) {preferences.set(data,forKey:Self.key)}
            if options.local != oldValue.local || oldValue.days != options.days ||
                oldValue.work != options.work { resetContext() }
            else { cancelAside() }
            if oldValue.frequency != options.frequency || oldValue.proactive != options.proactive ||
                oldValue.personality != options.personality {
                dialogue.delayAsides(until:Date().addingTimeInterval(options.interval))
            }
        }
    }
    init(preferences:UserDefaults,directory:URL,pet:PetControls,planner:PlannerStore,jobs:JobStore,isolated:Bool = false) {
        chat = ChatSession(preferences:preferences,isolated:isolated)
        self.preferences = preferences
        self.directory = directory
        self.pet = pet
        self.jobs = jobs
        self.planner = planner
        previousSchedule = pet.hoverSchedule
        wasVisible = pet.visible
        var saved = preferences.data(forKey:Self.key).flatMap {try? JSONDecoder().decode(CompanionOptions.self,from:$0)} ?? CompanionOptions()
        if ![0,1,3,7].contains(saved.days) {saved.days = 0}
        options = saved
        dialogue = CompanionDialogue(greeted:preferences.object(forKey:Self.greetingKey) as? Date ?? .distantPast)
        chat.enable(saved.mode == .model)
        chat.traits = { [weak self] in self?.options ?? CompanionOptions() }
        chat.context = { [weak self] kind,names in
            guard let self, self.options.mode == .model else {return nil}
            return ChatSummary.excerpt(kind,names:names,context:self.snapshot(at:Date()),memory:self.diary)
        }
    }

    func connect(panel:PetPanel,speaker:HoverSpeaker) {
        self.speaker = speaker
        self.panel = panel
        speaker.companion = self
        if options.local { resetContext() }
        cancellation = pet.changesPublisher.sink { [weak self] in
            guard let self else {return}
            if previousSchedule != pet.hoverSchedule {
                previousSchedule = pet.hoverSchedule
                if options.local { resetContext() }
            }
            if wasVisible != pet.visible {
                wasVisible = pet.visible
                if !pet.visible && options.local { hiddenAt = Date() }
            }
        }
        jobs.onPrivacyChange = { [weak self] in
            guard let self,self.options.local else { return }
            self.resetContext()
        }
        jobs.onActivityChange = { [weak self] in
            guard let self,self.options.local,self.options.work else {return}
            self.observe(at:Date())
        }
        panel.surface.onPetting = { [weak self] in
            guard let self,options.local,pet.hoverTalk,!pet.focus,pet.now == .pat else {return}
            _ = speak(.petting)
        }
        planner.onCompletion = { [weak self] entry,date in
            guard let self,self.options.local,pet.hoverSchedule != .off else {return}
            if !entry.offsets.isEmpty || !entry.isDone(date) {
                diary?.recordCompletion(entry,occurrence:date,now:Date(),calendar:.current)
            }
            if entry.isDone(date) {queue(.completion(entry.id,date),delay:0.50)}
            else {cancelAside()}
        }
        planner.afterReminderCheck = { [weak self] time,resuming in
            self?.checkedReminders(at:time,resuming:resuming)
        }
    }

    private func cancelAside() {
        pending?.cancel()
        pending = nil
        queuedPriority = 0
        speaker?.cancel()
    }

    private func resetContext() {
        cancelAside()
        chat.revokeContext()
        let now = Date()
        hiddenAt = nil
        welcomeAfter = nil
        if !options.local {
            preferences.removeObject(forKey:Self.greetingKey)
            diary?.clear(now:now)
            diary = nil
            issueObserver = nil
            dialogue = CompanionDialogue()
            return
        }
        if diary == nil {
            let memory = CompanionMemory(directory:directory)
            diary = memory
            issueObserver = memory.$issue.removeDuplicates().sink { [weak self] value in self?.issue = value }
        }
        configure(at:now)
        if options.days == 0 {preferences.removeObject(forKey:Self.greetingKey)}
        let day = preferences.object(forKey:Self.greetingKey) as? Date ?? .distantPast
        dialogue = CompanionDialogue(greeted:day)
        let first = !Calendar.current.isDate(now,inSameDayAs:day)
        dialogue.delayAsides(until:now.addingTimeInterval(first ? 12 : options.interval))
    }

    private func configure(at now: Date) {
        var sources = Set<DarlingJobSource>()
        if options.work && !jobs.hidden {
            if jobs.enabled {sources.insert(.codex)}
            if jobs.antigravityEnabled {sources.insert(.antigravity)}
        }
        diary?.configure(days:options.days,sources:sources,calendarEnabled:pet.hoverSchedule != .off,
                         now:now,calendar:.current)
        lastSweep = now
    }
    private func observe(at now:Date) {
        guard options.local, options.days > 0, options.work, !jobs.hidden else {return}
        diary?.observe(jobs.currentJobs(at:now),now:now,calendar:.current)
    }
    func forget() {
        preferences.removeObject(forKey:Self.greetingKey)
        diary?.clear(now:Date())
        resetContext()
    }
    func jobChanged(_ kind:String) {
        guard options.local, options.work else {return}
        // Index updates often come in pairs. Choose again from the latest
        // snapshot after the original desktop gesture has settled.
        queue(.job(kind),delay:3.4)
    }
    private func queue(_ cue:CompanionCue,delay:Double) {
        guard options.proactive, pet.visible, !pet.focus, !pet.presenting else {return}
        let priority:Int
        switch cue {
        case .job("waiting"): priority = 5
        case .job("error"): priority = 4
        case .completion: priority = 3
        case .job("completed"): priority = 2
        default: priority = 1
        }
        guard priority >= queuedPriority else {return}
        pending?.cancel()
        queuedPriority = priority
        let work = DispatchWorkItem { [weak self] in
            guard let self else {return}
            pending = nil
            queuedPriority = 0
            _ = speak(cue)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:work)
    }

    /// Piggyback on the planner's 8 s clock. Its timer already stops when
    /// screens sleep, when locking and when switching user sessions.
    private func checkedReminders(at now:Date,resuming:Bool) {
        guard options.local else {return}
        if let lastSweep, !Calendar.current.isDate(lastSweep,inSameDayAs:now) {configure(at:now)}
        if resuming && started {welcomeAfter = now}
        started = true
        guard planner.reminder?.isVisible != true else {
            if speaker?.isAside == true {speaker?.cancel()}
            welcomeAfter = nil
            return
        }
        guard options.proactive, !resuming, pending == nil, now.timeIntervalSince(lastCheck) >= 7 || now < lastCheck else {return}
        lastCheck = now
        if let wake = welcomeAfter {
            welcomeAfter = nil
            if (0...45).contains(now.timeIntervalSince(wake)), speak(.wake) { return }
        }
        if pet.hoverSchedule != .off && (now.timeIntervalSince(lastProximity) >= 60 || now < lastProximity) {
            lastProximity = now
            if speak(.proximity) {return}
        }
        if now >= dialogue.nextAside || !Calendar.current.isDate(now,inSameDayAs:dialogue.greeted) &&
            Calendar.current.component(.hour,from:now) >= 6 && dialogue.greeted != .distantPast {
            _ = speak(.idle)
        }
    }

    private func speak(_ cue: CompanionCue) -> Bool {
        guard let panel,let speaker,options.local,pet.visible,!pet.presenting,!pet.focus,
              !pet.pass,!pet.playlist,panel.isVisible,panel.alphaValue > 0,panel.isOnActiveSpace,
              planner.mayPresent, planner.reminder?.isVisible != true,
              panel.surface.permitsAside, !speaker.hasPending, !pet.sleeping(at:ProcessInfo.processInfo.systemUptime) else {return false}
        let petting:Bool
        if case .petting = cue {petting = true}
        else {
            petting = false
            guard pet.now == nil, pet.pace == .natural, options.proactive,
                  speaker.window == nil, panel.occlusionState.contains(.visible),
                  !(NSApp.keyWindow?.firstResponder is NSTextView) else {return false}
        }
        guard let reply = reply(cue) else {return false}
        speaker.aside(reply,to:panel,planner:planner,jobs:jobs,petting:petting)
        return true
    }

    func arrival() -> CompanionReply? {
        defer {hiddenAt = nil}
        return reply(.arrival(hiddenAt))
    }
    func reply(_ cue:CompanionCue, now:Date = Date()) -> CompanionReply? {
        guard options.local, let diary else {return nil}
        let context = snapshot(at:now)
        let day = dialogue.greeted
        let result = dialogue.next(cue,context:context,memory:diary)
        if dialogue.greeted != day && options.days > 0 {
            preferences.set(Calendar.current.startOfDay(for:now),forKey:Self.greetingKey)
        }
        return result
    }
    private func snapshot(at now: Date) -> CompanionContext {
        let schedule = planner.blocked ? HoverSchedule.off:pet.hoverSchedule
        return CompanionContext(now:now,calendar:.current,options:options,schedule:schedule,
            entries:schedule == .off ? []:planner.entries,
            jobs:options.work ? jobs.currentJobs(at:now):[],privateJobs:jobs.hidden,
            incomplete:jobs.issue != nil || jobs.partialIssue != nil,
            edge:pet.edge,focus:pet.focus,music:pet.audio || pet.now == .music,
            mood:pet.mood.feeling(at:ProcessInfo.processInfo.systemUptime))
    }
}
