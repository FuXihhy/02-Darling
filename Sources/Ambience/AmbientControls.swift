import SwiftUI

private let darlingCrimson = Color(red: 200.0/255, green: 63.0/255, blue: 80.0/255)
private let darlingLagoon = Color(red: 0.13, green: 0.58, blue: 0.56)

private struct AmbienceSectionTitle: View {
    let icon: String
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(darlingCrimson)
                .font(.system(size: 15, weight: .semibold))
            Text(text).font(.system(size: 16, weight: .semibold))
        }
    }
}

private struct AmbientVolume: View {
    let name: String
    let value: Double
    let update: (Double) -> Void
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: value == 0 ? "speaker.slash.fill" : "speaker.wave.1.fill")
                .foregroundStyle(.secondary)
                .frame(width: 17)
                .accessibilityHidden(true)
            Slider(value: Binding(get: { value }, set: update), in: 0...1)
                .controlSize(.small)
                .accessibilityLabel(name)
            Text(value, format: .percent.precision(.fractionLength(0)))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 35, alignment: .trailing)
        }
    }
}

private struct AmbientIconControl: View {
    let name: String
    let label: String
    var active = false
    var main = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: main ? 12 : 11, weight: .semibold))
                .frame(width: main ? 29 : 20, height: main ? 29 : 20)
                .foregroundStyle(active ? .white : Color.primary)
                .background(active ? darlingCrimson : Color.secondary.opacity(main ? 0.13 : 0), in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }
}

@MainActor
struct SoundPopover: View {
    @ObservedObject var store: AmbientStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                AmbienceSectionTitle(icon: "headphones", text: "背景声音")
                Spacer()
                Button("全部停止") { store.stopAll() }
                    .controlSize(.small)
                    .disabled(!store.soundActive)
            }
            Divider()
            ambientTrack
            Divider()
            musicTrack
            Divider()
            HStack {
                Label("定时关闭", systemImage: "moon")
                    .foregroundStyle(.secondary)
                if let left = store.stopLabel {
                    Text(left).font(.caption.monospacedDigit()).foregroundStyle(darlingCrimson)
                }
                Spacer()
                Picker("定时关闭", selection: Binding(get: { store.preferences.sleepMinutes }, set: { store.setSleepMinutes($0) })) {
                    Text("不定时").tag(0)
                    ForEach([10, 15, 30, 45, 60, 90, 120], id: \.self) { minute in
                        Text("\(minute) 分钟").tag(minute)
                    }
                }
                .labelsHidden()
                .frame(width: 106)
                .help("从开始播放或重新选定时长起计时")
            }
            if let text = store.audioMessage ?? store.fileWarning {
                Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(width: 350)
        .tint(darlingCrimson)
    }

    private var ambientTrack: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("环境音").fontWeight(.semibold)
                Spacer()
                if store.preparing {
                    Text("正在合成…").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("离线合成").font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 12) {
                Picker("环境音", selection: Binding(get: { store.preferences.scene }, set: { store.setScene($0) })) {
                    ForEach(AmbientScene.allCases, id: \.self) { scene in
                        Label(scene.rawValue, systemImage: scene.icon).tag(scene)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
                AmbientIconControl(name: store.hasNoise ? "stop.fill" : "play.fill",
                                   label: store.hasNoise ? "停止环境音" : "播放环境音",
                                   active: store.hasNoise, main: true, action: store.toggleNoise)
            }
            AmbientVolume(name: "环境音音量", value: store.preferences.noiseLevel, update: store.setNoiseLevel)
                .tint(darlingLagoon)
        }
    }

    private var musicTrack: some View {
        let count = store.preferences.tracks.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("本地音乐").fontWeight(.semibold)
                if count > 0 {
                    Text("\(store.preferences.track+1) / \(count)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
                if count > 0 {
                    Button(action: store.appendMusic) {
                        Label("添加", systemImage: "plus")
                    }.buttonStyle(.plain).foregroundStyle(darlingCrimson).help("添加音乐或文件夹，保留当前播放列表")
                }
                Menu {
                    Button(count > 0 ? "替换播放列表…" : "选择音乐或文件夹…", action: store.chooseMusic)
                    if count > 0 { Button("清空播放列表", action: store.clearTracks) }
                    Divider()
                    Menu("选曲参考") {
                        Link("KISS OF DEATH · 官方版本", destination: URL(string:"https://darli-fra.jp/music/")!)
                        Link("ひとり · 02 独唱制作访谈", destination: URL(string:"https://www.animatetimes.com/news/details.php?id=1524405262")!)
                        Link("Lilac、VICTORIA · 原声第二卷", destination: URL(string:"https://ototoy.jp/_/default/p/906451")!)
                        Link("CODE:002 · 原声第一卷试听", destination: URL(string:"https://www.youtube.com/watch?v=oiXYUBwOV74")!)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .fixedSize()
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .accessibilityLabel("管理播放列表与查看选曲参考")
            }
            HStack(spacing: 5) {
                if count > 0 {
                    Menu {
                        Picker("选择曲目", selection: Binding(get: { store.preferences.track }, set: { store.selectTrack($0) })) {
                            ForEach(Array(store.preferences.tracks.enumerated()), id: \.offset) { index, url in
                                Text("\(index + 1) · \(url.deletingPathExtension().lastPathComponent)").tag(index)
                            }
                        }.pickerStyle(.inline)
                    } label: {
                        Label(store.trackName, systemImage: "music.note").lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.visible)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help("选择曲目 · \(store.trackName)")
                } else {
                    Button(action: store.chooseMusic) {
                        Label("选择本地音乐或文件夹", systemImage: "folder.badge.plus")
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                if count > 1 {
                    AmbientIconControl(name: store.preferences.repeatOne ? "repeat.1" : "repeat",
                                       label: store.preferences.repeatOne ? "改为列表循环" : "改为单曲循环",
                                       active: store.preferences.repeatOne) {
                        store.setRepeat(!store.preferences.repeatOne)
                    }
                    AmbientIconControl(name: "backward.fill", label: "上一首") { store.changeTrack(-1) }
                }
                if count > 0 {
                    AmbientIconControl(name: store.hasMusic ? "stop.fill" : "play.fill",
                                       label: store.hasMusic ? "停止音乐" : "播放音乐",
                                       active: store.hasMusic, main: true, action: store.toggleMusic)
                } else {
                    Button("选取…", action: store.chooseMusic).controlSize(.small)
                }
                if count > 1 {
                    AmbientIconControl(name: "forward.fill", label: "下一首") { store.changeTrack(1) }
                }
            }
            AmbientVolume(name: "音乐音量", value: store.preferences.musicLevel, update: store.setMusicLevel)
        }
    }
}

@MainActor
struct FocusPopover: View {
    @ObservedObject var store: AmbientStore
    @State private var custom = false
    @State private var customMinutes = "30"
    @FocusState private var editing: Bool

    init(store: AmbientStore) {
        self.store = store
        let minutes = store.preferences.focusMinutes
        if ![25,45,60].contains(minutes) {
            _custom = State(initialValue: true)
            _customMinutes = State(initialValue: String(minutes))
        }
    }

    private var underway: Bool { store.focusing || store.paused }
    private var customValue: Int? { AmbientStore.parseMinutes(customMinutes) }
    private var editingDuration: Bool { custom && !underway && !store.focusComplete }
    private var caption: String {
        if store.focusing { return "专注中" }
        if store.paused { return "已暂停" }
        if store.focusComplete { return "已完成 \(store.preferences.focusMinutes) 分钟，休息一下吧" }
        return "选择专注时长"
    }

    private var actionTitle: String {
        if store.focusing { return "暂停" }
        if store.paused { return "继续专注" }
        if store.focusComplete { return "再来 \(store.preferences.focusMinutes) 分钟" }
        return "开始专注"
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                AmbienceSectionTitle(icon: "timer", text: "专注时间")
                Spacer()
                if let end = store.preferences.focusDeadline {
                    Text(end, format: .dateTime.hour().minute()) + Text(" 结束")
                }
            }
            VStack(spacing: 5) {
                Text(editingDuration ? customValue.map { AmbientStore.format($0*60) } ?? "--:--" : store.timeLabel)
                    .font(.system(size: 45, weight: .medium, design: .rounded).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.75)
                Text(caption).font(.callout).foregroundStyle(.secondary)
            }
            if underway {
                ProgressView(value: 1 - Double(store.remaining) / Double(60*store.preferences.focusMinutes))
                    .accessibilityLabel("专注进度")
            } else if !store.focusComplete {
                Picker("时长", selection: Binding(
                    get: { custom ? 0 : store.preferences.focusMinutes },
                    set: { minutes in
                        custom = minutes == 0
                        if custom { editing = true } else { store.setFocusMinutes(minutes) }
                    }
                )) {
                    ForEach([25,45,60], id: \.self) { minutes in Text("\(minutes) 分").tag(minutes) }
                    Text("自定义").tag(0)
                }.labelsHidden().pickerStyle(.segmented)
                if custom {
                    HStack {
                        Text(customValue == nil ? "请输入 1–240 的整数" : "1–240 分钟")
                            .font(.caption).foregroundStyle(customValue == nil ? darlingCrimson : Color.secondary)
                        Spacer()
                        TextField("时长", text: $customMinutes)
                            .frame(width: 58).multilineTextAlignment(.center)
                            .focused($editing)
                            .onSubmit { if customValue != nil { start() } }
                        Text("分钟")
                        Stepper("调整时长", value: Binding(
                            get: { customValue ?? store.preferences.focusMinutes },
                            set: { customMinutes = String($0) }
                        ), in: 1...240).labelsHidden()
                    }
                }
            }
            if !store.focusComplete {
                Toggle("到时淡出背景声音", isOn: Binding(get: { store.preferences.fadeAfterFocus }, set: { store.setFadeAfterFocus($0) }))
                    .toggleStyle(.switch).controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                if underway {
                    Button("结束", action: store.endFocus)
                } else if store.focusComplete {
                    Button("更换时长", action: store.endFocus)
                }
                Button {
                    if store.focusing { store.pauseFocus() }
                    else { start() }
                } label: {
                    Text(actionTitle).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(editingDuration && customValue == nil)
            }.controlSize(.large)
            if let text = store.fileWarning {
                Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(width: 350)
        .tint(darlingCrimson)
    }

    private func start() {
        if editingDuration {
            guard let value = customValue else { return }
            store.setFocusMinutes(value)
        }
        store.startFocus()
    }
}
