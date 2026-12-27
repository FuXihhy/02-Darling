import SwiftUI

enum CompanionMode { case classic, local, model }

struct CompanionOptions: Codable, Equatable {
    enum Personality: String, Codable, CaseIterable {
        case natural = "自然", fond = "更黏人", playful = "更调皮", quiet = "安静陪伴"
        var example: String {
            switch self {
            case .natural: "今天的糖，分你一半？"
            case .fond: "你再靠近一点点嘛。"
            case .playful: "猜猜我把糖藏哪儿了？"
            case .quiet: "嗯，我在这里。"
            }
        }
    }
    enum Frequency: String, Codable, CaseIterable {
        case rare = "偶尔", usual = "适中", often = "经常"
        var minutes: ClosedRange<Int> {
            switch self {
            case .rare: 90...120
            case .usual: 30...60
            case .often: 15...25
            }
        }
    }
    var local = false
    // Optional so that the original saved preferences still decode.
    var modelEnabled: Bool?
    var mode: CompanionMode {
        get { local ? (modelEnabled == true ? .model : .local) : .classic }
        set { local = newValue != .classic; modelEnabled = newValue == .model ? true : nil }
    }
    var proactive = true
    var frequency = Frequency.usual
    var personality = Personality.natural
    var nickname = ""
    var work = true
    var days = 7
    var name: String {
        let text = nickname.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.isEmpty ? "Darling" : String(text.prefix(10))
    }
    var interval: TimeInterval {
        Double(Int.random(in: frequency.minutes) * (personality == .quiet ? 120 : 60))
    }
}

struct CompanionSettings: View {
    @Environment(\.colorScheme) private var scheme
    private var rose: Color {
        scheme == .dark ? Color(red:1,green:0.62,blue:0.69):Color(red:0.77,green:0.207,blue:0.281)
    }
    @ObservedObject var companion: LocalCompanion
    @ObservedObject var pet: PetControls
    @ObservedObject var jobs: JobStore
    @State private var asking = false
    @State private var more = false
    @State private var feedback = false

    private func mode(_ title:String, _ icon:String, _ caption:String, _ value:CompanionMode) -> some View {
        let selected = value == companion.options.mode
        return Button {
            guard !selected else { return }
            feedback = false
            companion.options.mode = value
        } label: {
            HStack(spacing:9) {
                Image(systemName:icon).font(.system(size:17, weight:.medium))
                    .foregroundStyle(selected ? rose : .secondary)
                    .frame(width:22)
                VStack(alignment:.leading,spacing:4) {
                    Text(title).font(.system(size:13,weight:.semibold))
                    Text(caption).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength:0)
                Image(systemName: selected ? "checkmark.circle.fill":"circle")
                    .foregroundStyle(selected ? rose : .secondary)
            }
            .padding(.horizontal,10).frame(maxWidth:.infinity,minHeight:57)
            .background(selected ? rose.opacity(0.08):Color.secondary.opacity(0.045),in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(selected ? rose.opacity(0.68):Color.secondary.opacity(0.16)))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .accessibilityLabel(title).accessibilityValue(selected ? "使用中":caption)
        .accessibilityAddTraits(selected ? .isSelected:[])
    }

    var body: some View {
        Section("陪伴与互动") {
            VStack(alignment:.leading,spacing:9) {
                HStack(spacing:8) {
                    mode("经典版", "heart", "原有互动", .classic)
                    mode("本地陪伴版", "bubble.left.and.bubble.right", "离线 · 无需密钥", .local)
                    mode("模型对话版", "sparkles", "和 02 聊天", .model)
                }
                Text(companion.options.mode == .model ? "右键「互动」打开对话。主动问候仍用本地台词，只有发送和测试时才调用模型。切回经典版会清空近期记忆。"
                     : companion.options.local
                     ? "只在这台 Mac 上选台词。切回经典版会清空近期记忆，日程、便签和项目不受影响。"
                     : "沿用原来的动作和气泡，不记录近期活动。选择本地陪伴版后，02 可以记住最近几天。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }.padding(.vertical,3)
            if companion.options.mode == .model { ChatSettings(chat:companion.chat) }
            if companion.options.local { traits }
            Toggle("停在头顶时，02 会和你说话", isOn:$pet.hoverTalk)
            if companion.options.local {
                Toggle("主动找我说话", isOn:$companion.options.proactive)
                if companion.options.proactive {
                    let range = companion.options.frequency.minutes
                    let factor = companion.options.personality == .quiet ? 2:1
                    HStack {
                        Picker("主动闲聊",selection:$companion.options.frequency) {
                            ForEach(CompanionOptions.Frequency.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                        }.fixedSize()
                        Spacer()
                        Text("约每 \(range.lowerBound*factor)～\(range.upperBound*factor) 分钟")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Picker("提到日程时",selection:$pet.hoverSchedule) {
                ForEach(HoverSchedule.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.disabled(!companion.options.local && !pet.hoverTalk)
            if companion.options.local {
                privacy
            } else {
                Text("偶尔提起未来两小时内的日程。已关闭提醒的日程不会提及。").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var traits: some View {
        Picker("性格倾向",selection:$companion.options.personality) {
            ForEach(CompanionOptions.Personality.allCases,id:\.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented)
        HStack(spacing:12) {
            LabeledContent("我的称呼") {
                TextField("我的称呼",text:$companion.options.nickname,prompt:Text("Darling"))
                    .labelsHidden().textFieldStyle(.roundedBorder).frame(width:158)
                    .accessibilityLabel("我的称呼")
                    .onChange(of:companion.options.nickname) { _, value in
                        if value.count > 10 { companion.options.nickname = String(value.prefix(10)) }
                    }
            }.fixedSize()
            Spacer(minLength:4)
            Label(companion.options.personality.example,systemImage:"heart.fill")
                .font(.callout).foregroundStyle(rose)
                .padding(.vertical,5).padding(.horizontal,10)
                .background(rose.opacity(0.075),in:Capsule())
        }
    }

    @ViewBuilder private var privacy: some View {
        Toggle("感知工作动态",isOn:$companion.options.work)
        if companion.options.work {
            Text(!jobs.anyEnabled ? "还没有工作来源。在下方「连接」中选择 Codex 或 Antigravity，其他互动可照常使用。" :
                 jobs.hidden ? "项目动态已隐藏名称。只提状态和数量，不辨认项目。" :
                 "沿用「项目动态」中的名称显示设置。只根据标题、状态和待操作数量互动。")
                .font(.caption).foregroundStyle(.secondary)
        }
        HStack {
            Picker("近期记忆",selection:$companion.options.days) {
                ForEach([0,1,3,7],id:\.self) { Text($0 == 0 ? "关闭":"\($0) 天").tag($0) }
            }.fixedSize()
            Spacer()
            if feedback { Text("已清除").font(.caption).foregroundStyle(.secondary) }
            Button("清除近期记忆") { asking = true }.disabled(companion.options.days == 0 && companion.issue == nil)
                .alert("清除 02 的近期记忆？",isPresented:$asking) {
                    Button("取消",role:.cancel) {}
                    Button("清除",role:.destructive) {
                        companion.forget()
                        feedback = companion.issue == nil
                        DispatchQueue.main.asyncAfter(deadline:.now()+3) {feedback = false}
                    }
                } message:{Text("只清除陪伴记录，保留日历和工作数据。之后从新的活动开始记忆。")}
        }
        if let issue = companion.issue {Text(issue).font(.caption).foregroundStyle(.red)}
        DisclosureGroup("隐私与数据范围",isExpanded:$more) {
            Text("记忆天数包含今天。只在本机保存用于匹配的代号和日期等摘要，不保存对话、项目名或日程标题。缩短保留期会移除过期摘要，关闭记忆会全部清除。关闭工作感知或隐藏名称后清除项目记忆，选「不提日程」后清除日程记忆。正式提醒仍按日历设置发送。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
}
