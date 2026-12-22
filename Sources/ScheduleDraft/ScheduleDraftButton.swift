import SwiftUI

struct ScheduleDraftButton: View {
    let planner: PlannerStore
    @State private var presented = false
    var body: some View {
        Button("DeepSeek 日程草稿…") { presented = true }
            .sheet(isPresented:$presented) { ScheduleDraftSheet(planner:planner) }
    }
}

struct ScheduleDraftSheet: View {
    let planner: PlannerStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var key = ""
    @State private var preview: ScheduleDraftRequest?
    @State private var editing = false
    @State private var title = ""
    @State private var date = Date()
    @State private var message = ""
    @State private var busy: Task<Void,Never>?
    @State private var confirm: ScheduleDraftKeys.Action?
    @State private var added = false

    var body: some View {
        VStack(alignment:.leading, spacing:16) {
            Text(editing ? "核对提醒" : preview == nil ? "一句话安排" : "发送前预览").font(.title2.bold())
            if editing {
                Text("请检查时间与标题。修改只保留在本机。").foregroundStyle(.secondary)
                TextField("提醒标题",text:$title).disabled(added)
                DatePicker("本地时间", selection:$date, displayedComponents:[.date,.hourAndMinute])
                    .datePickerStyle(.field).disabled(added)
            } else if let preview {
                Text("api.deepseek.com  ·  deepseek-flash  ·  可能产生 API 费用")
                    .font(.callout).foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        Text(verbatim:preview.message).textSelection(.enabled)
                        Divider()
                        Text("固定解析指令").font(.caption.bold())
                        Text(verbatim:ScheduleDraftRequest.guidance).foregroundStyle(.secondary).font(.callout)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
                }.frame(height:185).background(.quaternary,in:RoundedRectangle(cornerRadius:9))
                Text("点击发送后，将以密钥向 DeepSeek 验证身份并发送以上内容。").font(.callout)
            } else {
                Text("只处理你输入的一项提醒。不会附带备忘、日历或 Codex 内容。")
                    .font(.callout).foregroundStyle(.secondary)
                TextField("例如，明天下午三点提醒我参加组会",text:$text,axis:.vertical)
                    .lineLimit(2...4)
                SecureField("DeepSeek API 密钥",text:$key)
                HStack {
                    Button("从钥匙串读取") { manage(.load) }
                    Button("存入钥匙串…") { confirm = .save }.fixedSize().disabled(key.isEmpty)
                    Button("删除已存密钥…") { confirm = .remove }
                }.controlSize(.small).fixedSize()
                Text("默认仅本次使用。预览阶段不会联网。").font(.caption).foregroundStyle(.secondary)
            }
            if !message.isEmpty { Text(message).font(.callout).fixedSize(horizontal:false,vertical:true) }
            HStack {
                Button(added ? "关闭" : "取消") { close() }.keyboardShortcut(.cancelAction)
                Spacer()
                if busy != nil {
                    ProgressView().controlSize(.small)
                    Text(preview == nil ? "正在访问钥匙串" : "正在生成草稿").foregroundStyle(.secondary)
                } else if editing {
                    Button(added ? "重试保存" : "存入本地日历") { save() }.buttonStyle(.borderedProminent)
                } else if let preview {
                    Button("返回修改") { self.preview = nil; message = "" }
                    Button("发送并生成") { generate(preview) }.buttonStyle(.borderedProminent)
                } else {
                    Button("预览发送内容") { prepare() }
                        .disabled(key.isEmpty || text.isEmpty)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .textFieldStyle(.roundedBorder)
        .tint(Color(red:0.785,green:0.247,blue:0.314))
        .padding(24).frame(width:490)
        .disabled(busy != nil && preview == nil)
        .confirmationDialog("仅管理此应用的 DeepSeek 密钥",isPresented:Binding(
            get:{confirm != nil}, set:{if !$0 { confirm = nil }}), titleVisibility:.visible, presenting:confirm) { choice in
            if choice == .save { Button("保存并替换已有密钥") { manage(.save) } }
            else { Button("删除并清空输入", role:.destructive) { manage(.remove) } }
        }
        .onDisappear { busy?.cancel(); key = "" }
    }

    private func close() {
        busy?.cancel()
        key = ""
        dismiss()
    }

    private func manage(_ action: ScheduleDraftKeys.Action) {
        guard busy == nil else { return }
        message = ""
        busy = Task { @MainActor in
            defer { busy = nil }
            do {
                let saved = try await ScheduleDraftKeys.shared.perform(action,input:key)
                guard !Task.isCancelled else { return }
                switch action {
                case .load: key = saved ?? ""; message = "已读取密钥。"
                case .save: message = "已保存到钥匙串。"
                case .remove: key = ""; message = "已删除密钥。"
                }
            } catch { message = error.localizedDescription }
        }
    }

    private func prepare() {
        do {
            key = try ScheduleDraftRequest.validated(key)
            guard !text.contains(key) else { throw ScheduleDraftFailure("请从安排文字中移除密钥。") }
            preview = try ScheduleDraftRequest(text:text)
            message = ""
        } catch { message = error.localizedDescription }
    }

    private func generate(_ request: ScheduleDraftRequest) {
        guard busy == nil else { return }
        message = ""
        busy = Task { @MainActor in
            defer { busy = nil }
            do {
                let result = try await request.generate(key:key)
                guard !Task.isCancelled else { return }
                key = ""
                title = result.title
                date = result.date
                editing = true
                preview = nil
                if date <= Date() { message = "草稿时间已过，请修改后保存。" }
            } catch let error as ScheduleDraftFailure { message = error.localizedDescription }
            catch { if !Task.isCancelled { message = "未能连接 DeepSeek，请检查网络后重试。" } }
        }
    }

    private func save() {
        if planner.blocked { message = "本地日历当前无法写入。"; return }
        if !added {
            let name = title.trimmingCharacters(in:.whitespacesAndNewlines)
            guard (1...160).contains(name.count), date > Date() else {
                message = "请填好标题（最多 160 字）并选择未来的时间。"; return
            }
            planner.addReminder(title:name,date:date,link:nil)
            added = true
        }
        planner.flush()
        if planner.storageError == nil { close() }
        else { message = "提醒在内存中，写入磁盘失败。请检查存储空间后重试。" }
    }
}
