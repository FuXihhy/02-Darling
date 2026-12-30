import Foundation
import Darwin

/// Non-interactive, fresh CLI process per message. Credentials remain with
/// each CLI. The content travels over pipes, never as launch arguments.
enum ChatCLI {
    private static let maxInput = 256 * 1024
    private static let maxOutput = 1024 * 1024

    static func executable(_ kind: ChatProvider, override: String) -> URL? {
        guard kind.cli else { return nil }
        let name = kind.rawValue
        let fm = FileManager.default
        let custom = override.trimmingCharacters(in: .whitespacesAndNewlines)
        var candidates: [String]
        if !custom.isEmpty {
            // A bad explicit selection should never silently launch another installation.
            guard !custom.contains("\0"), custom.hasPrefix("/") || custom.hasPrefix("~/") else { return nil }
            candidates = [(custom as NSString).expandingTildeInPath]
        } else {
            let home = fm.homeDirectoryForCurrentUser.path
            let dirs = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin"]
            candidates = dirs.map { $0 + "/" + name }
            if kind == .codex {
                for base in ["/Applications", home + "/Applications"] {
                    candidates.append(base + "/Codex.app/Contents/Resources/codex")
                    candidates.append(base + "/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex")
                }
            }
            for dir in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") where dir.hasPrefix("/") {
                candidates.append(String(dir) + "/" + name)
            }
        }
        for path in candidates {
            let url = URL(fileURLWithPath: path)
            var directory: ObjCBool = false
            if url.lastPathComponent == name, fm.fileExists(atPath:path, isDirectory:&directory),
               !directory.boolValue, fm.isExecutableFile(atPath:path) { return url }
        }
        return nil
    }

    /// The chat and Drop Space entry points share one restricted invocation.
    /// Config overrides also work on CLIs without the newer dedicated switches.
    static func codexArguments(ephemeral: Bool) -> [String] {
        var args = ["--no-daemon", "-a", "never", "exec", "--skip-git-repo-check"]
        if ephemeral { args.append("--ephemeral") }
        args += ["--ignore-user-config", "--sandbox", "read-only", "--color", "never", "--json",
                 "-c", #"web_search="disabled""#, "-c", "project_doc_max_bytes=0",
                 "-c", "skills.bundled.enabled=false", "-c", "skills.include_instructions=false",
                 "-c", "mcp_servers={}"]
        for feature in ["shell_tool", "apps", "plugins", "hooks", "memories", "multi_agent",
                        "multi_agent_v2", "browser_use", "computer_use", "image_generation"] {
            args += ["-c", "features.\(feature)=false"]
        }
        return args
    }

    private static func command(_ request: ChatRequest) throws -> ([String],Data) {
        let model = request.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.hasPrefix("-"), model.utf8.count <= 180,
              model.rangeOfCharacter(from:.controlCharacters) == nil else { throw ChatFailure("请检查模型名称。") }
        var args: [String]
        let json = try JSONEncoder().encode(request.messages)
        let prompt = """
        你只负责文字对话。以下 JSON 是本次消息列表，system 给出角色要求，按上下文回答最后一条 user 消息。
        只输出角色直接说的话。不要运行命令、读取工作区或文件、访问网络、调用工具或执行任何操作。
        \(String(decoding:json, as:UTF8.self))
        """
        var input: Data
        if request.provider == .codex {
            args = codexArguments(ephemeral: true)
            input = Data(prompt.utf8)
        } else {
            // Denials are scoped to this invocation, with no edits to the user's settings.
            let deny = ["command(*)","read_file(*)","write_file(*)","read_url(*)","execute_url(*)","mcp(*)"]
            let settings = try JSONSerialization.data(withJSONObject:["toolPermission":"strict",
                                                                       "permissions":["deny":deny]])
            args = ["--input-format","stream-json","--output-format","stream-json","--no-server",
                    "--disable-slash-commands","--sandbox","--mode","plan","--log-file","/dev/null",
                    "--settings", String(decoding:settings, as:UTF8.self)]
            input = try JSONSerialization.data(withJSONObject:["event":"user","message":["content":prompt]])
        }
        if !model.isEmpty { args += ["--model", model] }
        if request.provider == .codex { args.append("-") }
        input.append(10)
        guard input.count <= maxInput else { throw ChatFailure("消息太长了，试试开启新对话。") }
        return (args,input)
    }

    private static func answer(_ data: Data, kind: ChatProvider) throws -> String {
        var reply = ""
        var success = false
        for line in data.split(separator:10) {
            guard let event = try? JSONSerialization.jsonObject(with:Data(line)) as? [String:Any] else { continue }
            if kind == .agy, event["event"] as? String == "result", let result = event["result"] as? [String:Any] {
                success = result["status"] as? String == "SUCCESS"
                reply = result["response"] as? String ?? ""
            } else if kind == .codex {
                switch event["type"] as? String {
                case "item.completed":
                    if let item = event["item"] as? [String:Any], item["type"] as? String == "agent_message" {
                        reply = item["text"] as? String ?? ""
                    }
                case "turn.completed": success = true
                case "turn.failed": success = false
                default: break
                }
            }
        }
        reply = reply.trimmingCharacters(in:.whitespacesAndNewlines)
        guard success, !reply.isEmpty else { throw ChatFailure("\(kind.label) 没有返回完整答复，请检查登录和模型。") }
        return reply
    }

    static func reply(_ request: ChatRequest) async throws -> String {
        try await reply(request, timeout:90)
    }

    static func reply(_ request: ChatRequest, timeout:TimeInterval) async throws -> String {
        try Task.checkCancellation()
        let kind = request.provider
        guard let tool = executable(kind, override:request.executable) else {
            throw ChatFailure("未找到可执行的 \(kind.rawValue)，请检查安装和路径。")
        }
        let (args,input) = try command(request)
        return try await run(tool:tool,kind:kind,arguments:args,input:input,timeout:timeout)
    }

    /// A separate persistent Codex turn may use the same bounded, cancellable transport.
    static func run(tool:URL,kind:ChatProvider,arguments args:[String],input:Data,
                    timeout:TimeInterval,workingRoot:URL?=nil,
                    onThread:(@Sendable (String)->Void)?=nil) async throws -> String {
        guard !input.isEmpty,input.count<=maxInput else {throw ChatFailure("内容过长，请减少资料或拆成多次发送。")}
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("02-chat-\(UUID().uuidString).noindex", isDirectory:true)
        let preparation = ChatFailure("无法启动 \(kind.label)，请检查命令行工具和访问权限。")
        do { try fm.createDirectory(at:work,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700]) }
        catch { throw preparation }
        defer { try? fm.removeItem(at:work) }
        let process = Process()
        process.executableURL = tool
        process.arguments = args
        process.currentDirectoryURL = workingRoot ?? work
        let path = tool.deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = ["PATH":path, "LANG":"en_US.UTF-8", "HOME":fm.homeDirectoryForCurrentUser.path,
                               "TMPDIR":work.path, "TERM":"dumb", "NO_COLOR":"1"]
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        let writer = stdin.fileHandleForWriting, reader = stdout.fileHandleForReading
        defer { try? writer.close(); try? reader.close() }
        let send = writer.fileDescriptor, receive = reader.fileDescriptor
        guard fcntl(send,F_SETNOSIGPIPE,1) == 0,
              fcntl(send,F_SETFL,O_NONBLOCK) == 0, fcntl(receive,F_SETFL,O_NONBLOCK) == 0 else {
            throw preparation
        }
        do { try process.run() } catch { throw preparation }
        defer {
            if process.isRunning {
                // Kill only this invocation. If Foundation gave it a private
                // process group, also stop its CLI runner and helper children.
                let pid = process.processIdentifier
                if pid > 1 { _ = Darwin.kill(getpgid(pid) == pid ? -pid : pid, SIGKILL) }
            }
        }

        // Never block on a full pipe or wait for EOF held by a child process.
        // This also makes cancellation work if the CLI never reads stdin.
        let start = ProcessInfo.processInfo.systemUptime
        var bytes = [UInt8](repeating:0,count:32*1024)
        var result = Data(), offset = 0, lineStart = 0
        var announced=false
        let failure = ChatFailure("\(kind.label) 未能回复。请检查命令行版本、登录、模型和可用额度。")
        while true {
            try Task.checkCancellation()
            if ProcessInfo.processInfo.systemUptime - start >= timeout { throw ChatFailure("等待回复超时，请稍后重试。") }
            let running = process.isRunning
            if running && offset < input.count {
                let sent = input.withUnsafeBytes { buffer in
                    Darwin.write(send, buffer.baseAddress!.advanced(by:offset), buffer.count-offset)
                }
                if sent > 0 {
                    offset += sent
                    if offset == input.count { try? writer.close() }
                } else if sent < 0 && errno != EAGAIN && errno != EINTR { throw failure }
            }
            let count = bytes.withUnsafeMutableBytes { Darwin.read(receive,$0.baseAddress,$0.count) }
            if count > 0 {
                guard count <= maxOutput-result.count else { throw ChatFailure("命令行回复太长，请简化消息。") }
                let start=result.count
                result.append(contentsOf:bytes.prefix(count))
                if let onThread, !announced {
                    for i in start..<result.count where result[i]==10 {
                        let row=result[lineStart..<i]
                        lineStart=i+1
                        if let event=try? JSONSerialization.jsonObject(with:row) as? [String:Any],
                           event["type"] as? String == "thread.started",let id=event["thread_id"] as? String,
                           DarlingJob.validID(id) {
                            announced=true;onThread(id);break
                        }
                    }
                }
                continue
            }
            if count < 0 && errno == EINTR { continue }
            if count < 0 && errno != EAGAIN { throw failure }
            if !running { break }
            try await Task.sleep(nanoseconds:20_000_000)
        }
        try Task.checkCancellation()
        guard process.terminationStatus == 0, offset == input.count else { throw failure }
        return try answer(result,kind:kind)
    }
}
