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
    case waiting = "待确认"
    case ended = "已结束"
    func includes(_ job: DarlingJob) -> Bool {
        switch self {
        case .all: return true
        case .active: return job.status.active
        case .waiting: return job.status == .waiting
        case .ended: return job.status.terminal
        }
    }

    func apply(to jobs:[DarlingJob], project:String?, query:String, hidden:Bool) -> [DarlingJob] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return jobs.filter { job in
            guard includes(job) else { return false }
            if hidden { return true }
            guard project == nil || project == job.project else { return false }
            return term.isEmpty || job.label(hidden: false).localizedCaseInsensitiveContains(term)
                || job.project.localizedCaseInsensitiveContains(term)
        }
    }

}

struct JobsView: View {
    @ObservedObject var store: JobStore
    @State private var filter: DarlingJobFilter = .all
    @State private var project: String?
    @State private var query = ""
    private var filtered: [DarlingJob] {
        filter.apply(to: store.jobs, project: project, query: query, hidden: store.hidden)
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
                if store.enabled && !store.hidden { search.padding(.trailing, 12) }
                Toggle("本机 Codex", isOn: $store.enabled).toggleStyle(.switch)
            }
            if let issue = store.preferenceIssue {
                Label(issue, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(jobsAmber)
            }
            if !store.enabled {
                Spacer()
                VStack(spacing: 14) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 44, weight: .light)).foregroundStyle(jobRed)
                    Text("关注本机项目").font(.title2.bold())
                    Text("连接后每 3 秒只读检查最近 80 个会话的名称、项目和轮次状态。\n不读取对话正文。下次启动沿用你的选择，可随时断开。")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    displayOptions.padding(.vertical, 4)
                    Button("连接 Codex") { store.enabled = true }
                        .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 6)
                }.frame(maxWidth: .infinity)
                Spacer()
            } else {
                controls
                if let issue = store.issue {
                    Spacer()
                    ContentUnavailableView {
                        Label("连接暂不可用", systemImage: "antenna.radiowaves.left.and.right.slash")
                    } description: {
                        Text(issue)
                    } actions: {
                        Button("重新连接") { store.refresh() }.buttonStyle(.borderedProminent)
                    }
                    Spacer()
                } else if store.updated == nil {
                    ProgressView("检查本机索引…").frame(maxWidth: .infinity,maxHeight: .infinity)
                } else {
                    rows
                }
                HStack {
                    if let notice = store.notice { Text(notice).foregroundStyle(.primary) }
                    else { Text("仅显示本地轮次。结束不等于项目成功，活动超过 30 分钟未更新则标为未知。").lineLimit(2) }
                    Spacer()
                    if let date = store.updated { Text(date, style: .time).monospacedDigit() }
                }.font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity,maxHeight: .infinity, alignment: .topLeading)
        .padding(24)
        .tint(jobRed)
        .onChange(of: store.hidden) { _, hidden in if hidden { project = nil; query = "" } }
        .onChange(of: store.enabled) { _, enabled in if !enabled { project = nil; query = ""; filter = .all } }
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
                    Label("\(store.waitingCount) 待确认", systemImage: "hand.raised").foregroundStyle(jobsAmber)
                }.buttonStyle(.plain).help("筛选所有等待确认的项目")
                Spacer()
                displayOptions
                Button { store.refresh() } label: { Image(systemName:"arrow.clockwise") }.help("立即刷新")
            }
            HStack {
                Picker("筛选", selection: $filter) {
                    ForEach(DarlingJobFilter.allCases, id: \.self) { value in Text(value.rawValue).tag(value) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 254)
                if !store.hidden {
                    Picker("项目", selection: $project) {
                        Text("所有项目").tag(String?.none)
                        ForEach(Set(store.jobs.map(\.project)).sorted(), id: \.self) { value in
                            Text(value).tag(Optional(value))
                        }
                    }.labelsHidden().frame(maxWidth: 160)
                }
                Spacer()
                Menu {
                    Picker("结束后置顶",selection: $store.retention) {
                        ForEach([0,1,5,15,30],id: \.self) { m in Text(m == 0 ? "立即收起" : "\(m) 分钟").tag(m) }
                    }
                    Button("浮窗移回角色旁") { store.reposition() }.disabled(!store.floating)
                } label: {
                    Label(store.retention == 0 ? "关闭置顶" : "置顶 \(store.retention) 分钟", systemImage: "pin")
                }.fixedSize()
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
                    Button("清除筛选") { project = nil; query = ""; filter = .all }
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
                            Text(job.status.rawValue).foregroundStyle(job.status.color).fixedSize()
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
                    if let elapsed = job.elapsed(now: store.updated ?? Date()) {
                        Text(elapsed).font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                    }
                    if !compact { Image(systemName:"arrow.up.forward").foregroundStyle(.secondary) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(job.help(hidden: store.hidden))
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
    private var minute: Date { PlannerDates.calendar.dateInterval(of: .minute, for: date)?.start ?? date }

    var body: some View {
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
                    .disabled(delay.date(now:Date()) == nil)
                }
            }.controlSize(.small)
            PlannerTimeChooser(selection:$date, valid:$timeValid).id(presetRevision)
                .frame(maxWidth:.infinity)
            if let error { Text(error).font(.caption).foregroundStyle(jobRed) }
            else if timeValid && minute <= Date() {
                Text("这个时间已经过去，请选择以后的时间。").font(.caption).foregroundStyle(.orange)
            }
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("添加提醒") {
                    guard timeValid else { return }
                    if store.remind(job,at:minute) { dismiss() }
                    else { error = store.notice }
                }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(!timeValid || minute <= Date())
            }
        }
        .onChange(of:date) { _,_ in error = nil }
        .frame(width:282).padding(14).tint(jobRed)
    }
}

