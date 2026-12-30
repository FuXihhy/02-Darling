import Foundation

/// Local fake commands only. These tests do not contact a provider.
func checkChatCLI() async throws {
    let chat = ChatCLI.codexArguments(ephemeral: true)
    let cargo = CargoBrief.args([])
    precondition(chat.contains("--ephemeral") && !cargo.contains("--ephemeral"))
    precondition(chat.filter { $0 != "--ephemeral" } == Array(cargo.dropLast(2)))
    precondition(cargo.suffix(2) == ["--", "-"])
    precondition(Set(chat).isDisjoint(with: ["--web-search", "--no-read-memories", "--no-subagents"]))
    for option in [#"web_search="disabled""#, "features.memories=false", "features.multi_agent=false",
                   "features.multi_agent_v2=false", "features.shell_tool=false", "mcp_servers={}"] {
        precondition(zip(chat, chat.dropFirst()).contains { $0 == "-c" && $1 == option })
    }
    print("PASS Codex shared read-only arguments, disabled search, memory and subagents, separate thread lifetimes")
    let fm = FileManager.default
    let bin = fm.temporaryDirectory.appendingPathComponent("CLI fixture \(UUID().uuidString)",isDirectory:true)
    try fm.createDirectory(at:bin,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:bin) }
    func install(_ kind:ChatProvider, _ program:String) throws {
        let file = bin.appendingPathComponent(kind.rawValue)
        try Data(("#!/bin/sh\nset -eu\n"+program+"\n").utf8).write(to:file,options:.atomic)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:file.path)
    }
    func request(_ kind:ChatProvider, extra:String = "") -> ChatRequest {
        .init(provider:kind,endpoint:"",model:"fixture model",executable:bin.appendingPathComponent(kind.rawValue).path,
              key:"unused-test-key",messages:[.init(role:"system",content:"fixture-persona"),
                                             .init(role:"user",content:"Hello\n世界-stdin-only" + extra)])
    }
    func expectFailure(_ job:ChatRequest, _ text:String, timeout:TimeInterval = 2) async throws {
        do { _ = try await ChatCLI.reply(job,timeout:timeout); preconditionFailure("Unexpected CLI success") }
        catch let error as ChatFailure {
            precondition(error.message.contains(text) && !error.message.contains("DO-NOT-DISPLAY"),error.message)
        }
    }
    let initial = #"""
    case "$PWD" in */02-chat-*.noindex) ;; *) exit 2 ;; esac
    [ -z "$(ls -A)" ] || exit 3
    case "$*" in *stdin-only*|*fixture-persona*|*unused-test-key*) exit 4 ;; esac
    case "$*" in *"--model fixture model"*) ;; *) exit 5 ;; esac
    if env | grep -q '_API_KEY=';then exit 6;fi
    input=$(cat)
    case "$input" in *"fixture-persona"*stdin-only*) ;; *) exit 7 ;; esac
    echo "DO-NOT-DISPLAY" >&2

    """#
    try install(.codex,initial + #"""
    case "$*" in *--ephemeral*--ignore-user-config*"--sandbox read-only"*features.shell_tool=false*features.plugins=false*) ;; *) exit 8 ;; esac
    echo '{"type":"item.completed","item":{"type":"reasoning","text":"DO-NOT-DISPLAY"}}'
    echo '{"type":"item.completed","item":{"type":"agent_message","text":"intermediate"}}'
    echo '{"type":"item.completed","item":{"type":"agent_message","text":"  你好，Darling。 "}}'
    echo '{"type":"turn.completed"}'
    """#)
    try install(.agy,initial + #"""
    case "$*" in *--input-format*stream-json*--output-format*stream-json*--disable-slash-commands*--sandbox*"command(*)"*"mcp(*)"*) ;; *) exit 8 ;; esac
    case "$input" in *'"event":"user"'*) ;; *) exit 9 ;; esac
    echo '{"event":"step_update","step":{"text":"DO-NOT-DISPLAY"}}'
    echo '{"event":"result","result":{"status":"SUCCESS","response":"今天的糖分你一半。"}}'
    """#)
    let codex = request(.codex,extra:String(repeating:"y",count:115_000))
    let agy = request(.agy)
    let first = try await ChatCLI.reply(codex), second = try await ChatCLI.reply(agy)
    precondition(first == "你好，Darling。" && second == "今天的糖分你一半。")
    precondition(ChatCLI.executable(.codex,override:agy.executable) == nil)
    precondition(ChatCLI.executable(.agy,override:"agy") == nil)
    precondition(ChatCLI.executable(.openAI,override:codex.executable) == nil)
    print("PASS Codex and agy isolated stdin, model argument, restricted tools, event filtering and large message")
    try install(.agy,#"cat >/dev/null; echo '{"event":"result","result":{"status":"ERROR","response":"DO-NOT-DISPLAY"}}'"#)
    try await expectFailure(agy,"完整")
    try install(.codex,"cat >/dev/null\necho DO-NOT-DISPLAY >&2\nexit 17")
    try await expectFailure(codex,"登录")
    try install(.codex,"exit 17")
    try await expectFailure(codex,"登录")
    try await expectFailure(request(.codex,extra:String(repeating:"z",count:262_144)),"太长")
    try install(.codex,"cat >/dev/null\n/usr/bin/head -c 1048580 /dev/zero")
    try await expectFailure(codex,"太长")
    try install(.codex,"exec /bin/sleep 10")
    let start = ProcessInfo.processInfo.systemUptime
    try await expectFailure(codex,"超时",timeout:0.25)
    let pending = Task { try await ChatCLI.reply(codex) }
    try await Task.sleep(nanoseconds:120_000_000)
    pending.cancel()
    do { _ = try await pending.value; preconditionFailure("Cancellation ignored") }
    catch is CancellationError {}
    precondition(ProcessInfo.processInfo.systemUptime - start < 3)
    print("PASS CLI provider error redaction, size limit, blocked stdin timeout and cancellation")
}
