import SwiftUI

struct ChatSettings: View {
    @ObservedObject var chat:ChatSession
    @State private var showingPath = false
    @State private var asking = false
    private var kind:ChatProvider {chat.provider}
    private var rose:Color { Color(red:0.81,green:0.22,blue:0.32) }

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:12) {
                Picker("模型来源",selection:Binding(get:{kind},set:chat.choose)) {
                    ForEach(ChatProvider.allCases,id:\.self) { Text($0.label).tag($0) }
                }.frame(width:232).disabled(chat.saving)
                Spacer()
                if chat.testing {
                    ProgressView().controlSize(.small)
                    Button("停止测试"){chat.cancel()}
                } else {
                    Button("测试连接"){ chat.test() }
                        .disabled(chat.busy || !chat.keyDraft.isEmpty)
                        .help("只发一条要求回复「收到」的消息，可能消耗额度。")
                }
                Button { chat.present?() } label: {
                    Label("和 02 聊天",systemImage:"bubble.left.and.text.bubble.right")
                }.buttonStyle(.borderedProminent).tint(rose).disabled(chat.testing || chat.saving)
            }
            Group {
                if kind.custom {
                    row("接口地址",chat.provider == .ollama ? "http://127.0.0.1:11434/v1" : "https://example.com/v1",
                        $chat.profile.endpoint)
                }
                row("模型",kind.cli ? "留空跟随命令行默认模型" : (kind.defaultModel.isEmpty ? "服务提供的模型名称":kind.defaultModel),
                    $chat.profile.model)
                if kind.cli {
                    let location = ChatCLI.executable(kind,override:chat.profile.executable)
                    HStack {
                        Label(location == nil ? "未找到 \(kind.rawValue)" : "已找到 \(kind.rawValue)",
                              systemImage:location == nil ? "exclamationmark.triangle":"checkmark.circle.fill")
                            .foregroundStyle(location == nil ? Color.orange : Color.teal)
                            .help(location?.path ?? "请安装并登录命令行工具，或指定可执行文件。")
                        Text("使用命令行的登录状态").foregroundStyle(.secondary)
                        Spacer()
                        Button(showingPath ? "收起路径" : "指定路径") {showingPath.toggle()}
                    }
                    if showingPath {
                        row("命令路径","可选 · 选择可信的 \(kind.rawValue) 文件",$chat.profile.executable)
                    }
                } else if kind != .ollama {
                    HStack {
                        Text("API 密钥").frame(width:64,alignment:.leading)
                        SecureField("API 密钥",text:$chat.keyDraft,prompt:Text("留空沿用钥匙串中已保存的密钥"))
                            .labelsHidden().textFieldStyle(.roundedBorder)
                        Button("保存") { chat.changeKey(remove:false) }.disabled(chat.keyDraft.isEmpty)
                        Button("移除") { asking = true }.foregroundStyle(.secondary)
                            .alert("从钥匙串移除当前接口的密钥？",isPresented:$asking) {
                                Button("取消",role:.cancel){}
                                Button("移除",role:.destructive) { chat.changeKey(remove:true) }
                            } message: {Text("只影响这个模型接口。日程草稿的密钥独立保存。")}
                    }
                }
            }.disabled(chat.busy)
            if let error = chat.error {Text(error).foregroundStyle(.red).font(.callout).fixedSize(horizontal:false,vertical:true)}
            else if let status = chat.notice { Label(status,systemImage:"checkmark.circle.fill").foregroundStyle(.teal).font(.callout) }
            Text(help).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
        .padding(.vertical,6)
        .onChange(of:kind) { _,_ in showingPath = false }
        .onDisappear {chat.keyDraft = ""}
    }

    private func row(_ name:String,_ hint:String,_ value:Binding<String>) -> some View {
        HStack {
            Text(name).frame(width:64,alignment:.leading)
            TextField(name,text:value,prompt:Text(hint)).labelsHidden().textFieldStyle(.roundedBorder)
        }
    }
    private var help:String {
        let detail:String
        switch kind {
        case .codex: detail = "从独立临时目录调用 codex exec。可在终端用 codex login 登录。"
        case .agy: detail = "需安装并登录 agy。Antigravity 可能保留会话并在项目动态中显示。"
        case .ollama: detail = "仅连接本机。填写已安装的模型名，模型是否使用云端取决于 Ollama 配置。"
        case .compatible: detail = "支持 Chat Completions 基址或完整地址。仅本机允许 HTTP 或免密钥。更换地址后需单独保存密钥。"
        case .deepseek: detail = "使用 api.deepseek.com。模型对话密钥与日程草稿分开保存。"
        case .openAI: detail = "使用 api.openai.com 的 Responses API，单独使用 API 密钥。"
        }
        return detail + "测试连接只发送一条测试消息，可能消耗额度。切换模型或来源会清空对话。"
    }
}
