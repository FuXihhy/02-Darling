import SwiftUI
import AppKit

let jobRed = Color(red: 0.785, green: 0.247, blue: 0.314)

let jobsTeal = Color(nsColor: NSColor(name:nil) { appearance in
    appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        ? NSColor(srgbRed:0.30,green:0.82,blue:0.76,alpha:1)
        : NSColor(srgbRed:0.04,green:0.44,blue:0.42,alpha:1)
})
let jobsAmber = Color(nsColor: NSColor(name:nil) { appearance in
    appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        ? NSColor(srgbRed:1,green:0.73,blue:0.3,alpha:1)
        : NSColor(srgbRed:0.68,green:0.35,blue:0.03,alpha:1)
})

extension DarlingJobStatus {
    var color: Color {
        switch self {
        case .running, .thinking, .reviewing: return jobsTeal
        case .failed: return jobRed
        case .waiting: return jobsAmber
        case .ended: return .secondary
        case .interrupted, .unknown: return .secondary
        }
    }
    var icon: String {
        switch self {
        case .running: return "waveform.path.ecg"
        case .thinking: return "ellipsis.bubble"
        case .reviewing: return "doc.text.magnifyingglass"
        case .failed: return "exclamationmark.circle"
        case .waiting: return "hand.raised"
        case .ended: return "flag.checkered"
        case .interrupted: return "stop.circle"
        case .unknown: return "questionmark.circle"
        }
    }
}

enum DarlingJobFilter: String, CaseIterable {
    case all = "最近"
    case active = "运行中"
    case waiting = "待操作"
    case ended = "已结束"
    func includes(_ job: DarlingJob) -> Bool {
        switch self {
        case .all: return true
        case .active: return job.status.active
        case .waiting: return job.needsAttention
        case .ended: return job.status.terminal
        }
    }

    func apply(to jobs:[DarlingJob], project:String?, query:String, hidden:Bool, source:DarlingJobSource? = nil) -> [DarlingJob] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return jobs.filter { job in
            guard includes(job), source == nil || source == job.source else { return false }
            if hidden { return true }
            guard project == nil || project == job.project else { return false }
            return term.isEmpty || job.label(hidden: false).localizedCaseInsensitiveContains(term)
                || job.project.localizedCaseInsensitiveContains(term)
                || job.source.displayName.localizedCaseInsensitiveContains(term)
        }
    }

}

struct JobsView: View {
    @ObservedObject var store: JobStore
    @State private var filter: DarlingJobFilter = .all
    @State private var source: DarlingJobSource?
    @State private var project: String?
    @State private var query = ""
    private var bothConnected: Bool { store.enabled && store.antigravityEnabled }
    private var filtered: [DarlingJob] {
        filter.apply(to: store.jobs, project: project, query: query, hidden: store.hidden, source: source)
    }

    private var footerHint: String {
        guard store.antigravityEnabled else {
            return "仅显示本地轮次。结束不等于项目成功，活动超过 30 分钟未更新则标为未知。"
        }
        let destinations = store.enabled ? "点击 Codex 可直达会话，点击 Antigravity 会打开应用。" : "点击 Antigravity 任务会打开应用。"
        return store.hidden ? destinations : destinations + "右键可复制 Antigravity 对话名。"
    }

    private var sources: some View {
        HStack(spacing: 16) {
            Toggle("Codex", isOn: $store.enabled)
                .help("接入本机 Codex 项目动态")
                .accessibilityIdentifier("jobs.codex")
            Toggle("Antigravity", isOn: $store.antigravityEnabled)
                .help("接入本机 Antigravity 项目动态")
                .accessibilityIdentifier("jobs.antigravity")
        }.toggleStyle(.switch).controlSize(.small).fixedSize()
    }

    private var displayOptions: some View {
        HStack(spacing: 16) {
            Toggle("显示名称", isOn: Binding(
                get: { !store.hidden }, set: { store.hidden = !$0 }
            )).help("显示对话名和项目名，关闭后同时隐藏列表与浮窗中的名称")
                .accessibilityIdentifier("jobs.showNames")
            Toggle("弹幕浮窗", isOn: $store.floating)
                .help("在「02の仕事」中显示运行和置顶的任务。点头顶的气泡可收起或展开，空闲时自动隐藏")
                .accessibilityIdentifier("jobs.floating")
        }.toggleStyle(.switch).controlSize(.small)
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索对话或项目", text: $query).textFieldStyle(.plain)
                .help("搜索对话、项目或来源，如 Antigravity")
                .accessibilityIdentifier("jobs.search")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain).accessibilityLabel("清空搜索")
            }
        }.padding(.horizontal, 9).frame(width: 197, height: 28)
            .background(.quaternary.opacity(0.36), in: RoundedRectangle(cornerRadius: 8))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("项目动态").font(.system(size: 25, weight: .bold))
                Spacer()
                if store.anyEnabled && !store.hidden { search.padding(.trailing, 12) }
                sources
            }
            if let issue = store.preferenceIssue {
                Label(issue, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(jobsAmber)
            }
            if !store.anyEnabled {
                Spacer()
                VStack(spacing: 14) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 44, weight: .light)).foregroundStyle(jobRed)
                    Text("关注本机项目").font(.title2.bold())
                    Text("在右上角开启 Codex 或 Antigravity，也可以同时开启。\n02 只读本机会话摘要，显示对话名、项目名和运行状态。")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    displayOptions.padding(.vertical, 4)
                    Text("随时可以断开，下次启动会记住你的选择。")
                        .font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity)
                Spacer()
            } else {
                controls
                if let issue = store.issue {
                    ContentUnavailableView {
                        Label("连接暂不可用", systemImage: "antenna.radiowaves.left.and.right.slash")
                    } description: {
                        Text(issue)
                    } actions: {
                        Button("重新连接") { store.refresh() }.buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if store.updated == nil {
                    ProgressView("正在检查本机项目…").frame(maxWidth: .infinity,maxHeight: .infinity)
                } else {
                    rows
                }
                HStack {
                    if let notice = store.notice {
                        Text(notice).foregroundStyle(.primary)
                    } else if let issue = store.partialIssue {
                        Label(issue, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(jobsAmber).fixedSize(horizontal: false, vertical: true)
                        Button("重试") { store.refresh() }.controlSize(.small).fixedSize()
                    } else if store.issue == nil {
                        Text(footerHint).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if let date = store.updated { Text(date, style: .time).monospacedDigit().fixedSize() }
                }.font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity,maxHeight: .infinity, alignment: .topLeading)
        .padding(24)
        .tint(jobRed)
        .onChange(of: store.hidden) { _, hidden in if hidden { project = nil; query = "" } }
        .onChange(of: bothConnected) { _, both in if !both { source = nil } }
        .onChange(of: store.anyEnabled) { _, enabled in if !enabled { project = nil; query = ""; filter = .all } }
        .onChange(of: store.jobs) { _, jobs in
            if let project, !jobs.contains(where: { $0.project == project }) { self.project = nil }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 15) {
                Button { project = nil; filter = filter == .active ? .all : .active } label: {
                    Label("\(store.activeCount) 运行", systemImage: "waveform.path.ecg").foregroundStyle(jobsTeal)
                }.buttonStyle(.plain).help("筛选所有正在运行的项目")
                Button { project = nil; filter = filter == .waiting ? .all : .waiting } label: {
                    Label("\(store.waitingCount) 待操作", systemImage: "hand.raised").foregroundStyle(jobsAmber)
                }.buttonStyle(.plain).help("筛选待回答或待确认的项目，运行中的项目也可能有待答问题")
                Spacer()
                displayOptions
                Button { store.refresh() } label: { Image(systemName:"arrow.clockwise") }.help("立即刷新")
            }
            HStack(spacing: bothConnected ? 6 : 8) {
                Picker("筛选", selection: $filter) {
                    ForEach(DarlingJobFilter.allCases, id: \.self) { value in Text(value.rawValue).tag(value) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 254)
                if bothConnected {
                    Picker("来源", selection: $source) {
                        Text("全部来源").tag(DarlingJobSource?.none)
                        ForEach(DarlingJobSource.allCases, id: \.self) { value in
                            Text(value.displayName).tag(Optional(value))
                        }
                    }
                    .labelsHidden().frame(width: 115)
                    .help("按来源筛选列表，顶部计数和浮窗仍显示全部来源")
                    .accessibilityLabel("筛选来源").accessibilityIdentifier("jobs.source")
                }
                if !store.hidden {
                    Picker("项目", selection: $project) {
                        Text("所有项目").tag(String?.none)
                        ForEach(Set(store.jobs.map(\.project)).sorted(), id: \.self) { value in
                            Text(value).tag(Optional(value))
                        }
                    }.labelsHidden().frame(maxWidth: bothConnected ? 110 : 160)
                }
                Spacer(minLength: 0)
                Menu {
                    Picker("结束后置顶",selection: $store.retention) {
                        ForEach([0,1,5,15,30],id: \.self) { m in Text(m == 0 ? "立即收起" : "\(m) 分钟").tag(m) }
                    }
                    Button("浮窗移回角色旁") { store.reposition() }.disabled(!store.floating)
                } label: {
                    if bothConnected {
                        Label(store.retention == 0 ? "关闭" : "\(store.retention) 分钟",
                              systemImage: store.retention == 0 ? "pin.slash" : "pin")
                    } else {
                        Label(store.retention == 0 ? "关闭置顶" : "置顶 \(store.retention) 分钟", systemImage: "pin")
                    }
                }.fixedSize().help("设置任务结束后的置顶时间")
            }
        }
    }

    @ViewBuilder private var rows: some View {
        if filtered.isEmpty {
            ContentUnavailableView {
                Label(store.jobs.isEmpty ? "暂无本机记录" : "没有匹配的任务", systemImage: "tray")
            } description: {
                Text(store.jobs.isEmpty ? "新的本地记录会在这里出现。" : "当前筛选下没有记录。")
            } actions: {
                if !store.jobs.isEmpty {
                    Button("清除筛选") { source = nil; project = nil; query = ""; filter = .all }
                }
            }
            .frame(maxWidth: .infinity,maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filtered) { job in
                        DarlingJobRow(store: store, job: job, compact: false)
                        Divider()
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct JobOpenActions: View {
    @ObservedObject var store: JobStore
    let job: DarlingJob

    var body: some View {
        Button(job.openTitle) { store.open(job) }
        if job.source == .antigravity, !store.hidden, job.conversation?.isEmpty == false {
            Button("复制对话名") {
                // A menu may outlive a refresh, privacy change, or disconnection.
                guard !store.hidden, store.antigravityEnabled,
                      let current = store.jobs.first(where: { $0.id == job.id && $0.source == .antigravity }),
                      let title = current.conversation, !title.isEmpty else { return }
                let board = NSPasteboard.general
                board.clearContents()
                board.setString(title, forType: .string)
            }
        }
    }
}

struct DarlingJobRow: View {
    @ObservedObject var store: JobStore
    let job: DarlingJob
    let compact: Bool
    @State private var selectingTime = false
    @State private var hovered = false

    var body: some View {
        HStack(spacing: compact ? 6 : 10) {
            Button { store.open(job) } label: {
                HStack(spacing: compact ? 8 : 12) {
                    Image(systemName: job.status.icon)
                        .foregroundStyle(job.status.color)
                        .frame(width: compact ? 23 : 34, height: compact ? 23 : 34)
                        .background(job.status.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading,spacing: 2) {
                        Text(verbatim: job.label(hidden: store.hidden))
                            .font(compact ? .callout.weight(.medium) : .body.weight(.semibold))
                            .lineLimit(1).truncationMode(.tail)
                        HStack(spacing: 7) {
                            Text(job.source.displayName)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary.opacity(0.84))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background((job.source == .antigravity ? Color.indigo : Color.secondary).opacity(0.13), in: Capsule())
                                .fixedSize()
                            Text(job.status.rawValue).foregroundStyle(job.status.color).fixedSize()
                            if job.pendingQuestions > 0 && job.needsAttention {
                                QuestionBadge(count:job.pendingQuestions)
                            }
                            if let project = job.projectName(hidden: store.hidden) {
                                Text("·")
                                Text(verbatim: project).truncationMode(.middle)
                            }
                            if !compact && job.updated != .distantPast {
                                Text("·")
                                Text(job.updated, format: .dateTime.month().day().hour().minute()).fixedSize()
                            }
                        }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    if job.start != nil && (job.status.active || job.status == .waiting) {
                        TimelineView(.periodic(from: .now, by: 1)) { clock in
                            Text(job.elapsedLabel(now: clock.date) ?? "00:00")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                        }.help(job.elapsedHint)
                    } else if let elapsed = job.elapsedLabel(now: store.updated ?? Date()) {
                        Text(elapsed).font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize().help(job.elapsedHint)
                    }
                    if !compact { Image(systemName:"arrow.up.forward").foregroundStyle(.secondary) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(job.help(hidden: store.hidden))
            .contextMenu { JobOpenActions(store: store, job: job) }
            Button { selectingTime = true } label: {
                Image(systemName:"calendar.badge.plus").font(.body).frame(width: 25, height: 25)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(jobRed).disabled(store.onReminder == nil)
            .accessibilityLabel("添加日历提醒").help("添加日历提醒")
            .popover(isPresented: $selectingTime,arrowEdge:.leading) {
                JobReminderEditor(store:store,job:job)
            }
        }.padding(.horizontal,compact ? 12 : 3)
         .frame(height:compact ? 49 : 61)
         .background(hovered ? Color.primary.opacity(0.045) : .clear, in:RoundedRectangle(cornerRadius:9))
         .onHover { hovered = $0 }
    }
}

struct JobReminderEditor: View {
    @ObservedObject var store: JobStore
    let job: DarlingJob
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date().addingTimeInterval(1800)
    @State private var error: String?
    @State private var timeValid = true
    @State private var presetRevision = 0
    @State private var clock = Date.now
    @State private var offsets: Set<Int> = [0]
    private var minute: Date { PlannerDates.calendar.dateInterval(of: .minute, for: date)?.start ?? date }
    private func elapsed(_ minutes: Int) -> Bool {
        PlannerDates.reminderDate(for: minute, offset: minutes) <= clock
    }

    var body: some View {
        let upcoming = offsets.filter { !elapsed($0) }
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Label("添加日历提醒",systemImage:"calendar.badge.plus").font(.headline).fixedSize()
                Spacer(minLength:6)
                Text(verbatim: job.label(hidden: store.hidden)).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.tail).help(job.label(hidden: store.hidden))
            }
            PlannerDateChooser(selection:$date, showsShortcuts:false)
            Divider()
            HStack(spacing:5) {
                ForEach(DarlingJobDelay.allCases,id:\.self) { delay in
                    Button {
                        guard let next=delay.date(now:Date()) else {
                            error="这个时间已过，请重新选择。"
                            return
                        }
                        // Choosing an explicit clock preset also clears incomplete time input.
                        date=next
                        error=nil
                        timeValid=true
                        presetRevision += 1
                    } label: { Text(delay.rawValue).frame(maxWidth:.infinity).lineLimit(1) }
                    .disabled(delay.date(now:clock) == nil)
                }
            }.controlSize(.small)
            PlannerTimeChooser(selection:$date, valid:$timeValid).id(presetRevision)
                .frame(maxWidth:.infinity)
            HStack {
                Label("提前提醒", systemImage:"bell.fill").foregroundStyle(jobRed)
                Text(offsets.count > 1 ? "已选 \(offsets.count) 项" : "可多选").font(.caption).foregroundStyle(.secondary)
                Spacer()
                PlannerCustomReminderButton(selection:$offsets) { elapsed($0) }
            }
            PlannerReminderChoices(selection:$offsets) { elapsed($0) }
            if let error { Text(error).font(.caption).foregroundStyle(jobRed) }
            else if timeValid && minute <= clock {
                Text("这个时间已经过去，请选择以后的时间。").font(.caption).foregroundStyle(.orange)
            } else if offsets.isEmpty {
                Text("请至少选择一个提醒时间。").font(.caption).foregroundStyle(.orange)
            } else if timeValid && upcoming.isEmpty {
                Text("提醒时间已过，请改选时间。").font(.caption).foregroundStyle(.orange)
            } else if timeValid && upcoming != offsets {
                Text("划线的提醒时间已过，只保存其余提醒。").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("添加提醒") {
                    guard timeValid, !upcoming.isEmpty else { return }
                    if store.remind(job,at:minute,offsets:upcoming) { dismiss() }
                    else { error = store.notice }
                }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(!timeValid || minute <= clock || upcoming.isEmpty)
            }
        }
        .onChange(of:date) { _,_ in error = nil }
        .onChange(of:offsets) { _,_ in error = nil }
        .plannerReminderClock($clock)
        .frame(width:282).padding(14).tint(jobRed)
    }
}

