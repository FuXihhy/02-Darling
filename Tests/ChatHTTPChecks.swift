import Foundation
import Darwin

// A single loopback request, no shared URLProtocol state and no provider account.
private final class ChatLoopback: @unchecked Sendable {
    private let fd: Int32
    let endpoint: String
    private let lock = NSLock()
    private var pending = false
    var hasStalled: Bool { lock.withLock { pending } }

    init() throws {
        let server = socket(AF_INET, SOCK_STREAM, 0)
        guard server >= 0 else { throw ChatFailure("本机测试无法创建套接字。") }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(addr.sin_len)
        let ready = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(server, $0, size) == 0 && Darwin.listen(server, 2) == 0 &&
                getsockname(server, $0, &size) == 0
            }
        }
        guard ready else {
            Darwin.close(server)
            throw ChatFailure("本机测试监听失败。")
        }
        fd = server
        endpoint = "http://127.0.0.1:\(UInt16(bigEndian: addr.sin_port))"
    }
    deinit { Darwin.close(fd) }

    func receivedConnection(_ milliseconds: Int32) -> Bool {
        var item = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        return poll(&item, 1, milliseconds) == 1
    }

    func serve(_ body: String, status: Int = 200, headers: String = "",
               stall: Bool = false, declaredBytes: Int? = nil) -> Task<String, Error> {
        Task.detached { [self] in
            guard receivedConnection(4000) else { throw ChatFailure("本机测试没收到请求。") }
            let client = accept(fd, nil, nil)
            guard client >= 0 else { throw ChatFailure("本机测试连接失败。") }
            defer { Darwin.close(client) }
            var limit = timeval(tv_sec: 3, tv_usec: 0)
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout.size(ofValue: limit)))
            var yes: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout.size(ofValue: yes)))
            var bytes = [UInt8](repeating: 0, count: 8192)
            var incoming = Data()
            while incoming.count < 64 * 1024 {
                let count = recv(client, &bytes, bytes.count, 0)
                guard count > 0 else { throw ChatFailure("本机测试请求未完整到达。") }
                incoming.append(contentsOf: bytes.prefix(count))
                guard let range = incoming.range(of: Data("\r\n\r\n".utf8)) else { continue }
                let head = String(decoding: incoming[..<range.lowerBound], as: UTF8.self)
                let value = head.lowercased().components(separatedBy: "\r\n").first { $0.hasPrefix("content-length:") }
                guard let length = value?.split(separator: " ").last.flatMap({ Int($0) }),
                      incoming.count >= range.upperBound + length else { continue }
                let size = declaredBytes ?? (body.utf8.count + (stall ? 100 : 0))
                let response = "HTTP/1.1 \(status) Test\r\n\(headers)Content-Type: application/json\r\nContent-Length: \(size)\r\nConnection: close\r\n\r\n" + body
                _ = response.utf8CString.withUnsafeBufferPointer { send(client, $0.baseAddress, $0.count-1, 0) }
                if stall {
                    lock.withLock { pending = true }
                    // A cancelled task must close the socket, even after headers have arrived.
                    let closed = recv(client, &bytes, bytes.count, 0)
                    precondition(closed == 0 || (closed == -1 && errno == ECONNRESET))
                }
                return String(decoding: incoming, as: UTF8.self)
            }
            throw ChatFailure("本机测试收到意外请求。")
        }
    }
}

func checkChatHTTP() async throws {
    func rejected(_ operation: () throws -> Void) {
        do { try operation(); preconditionFailure("expected request or response rejection") }
        catch { precondition(error is ChatFailure) }
    }
    let messages = [ChatMessage(role:"system",content:"简短回复"), ChatMessage(role:"user",content:"测试问候")]
    func query(_ kind: ChatProvider, _ endpoint: String, key: String = "") -> ChatRequest {
        ChatRequest(provider: kind, endpoint: endpoint, model: kind.defaultModel.isEmpty ? "demo" : kind.defaultModel,
                    executable: "", key: key, messages: messages)
    }
    let open = try ChatHTTP.makeRequest(query(.openAI, "https://ignored.invalid", key: "test-key"))
    let ds = try ChatHTTP.makeRequest(query(.deepseek, "https://ignored.invalid", key: "test-key"))
    let oaBody = try JSONSerialization.jsonObject(with: open.httpBody!) as! [String:Any]
    let dsBody = try JSONSerialization.jsonObject(with: ds.httpBody!) as! [String:Any]
    precondition(open.url?.absoluteString == "https://api.openai.com/v1/responses")
    precondition(oaBody["store"] as? Bool == false && (oaBody["input"] as? [[String:String]])?.count == 2)
    precondition(ds.url?.absoluteString == "https://api.deepseek.com/chat/completions")
    precondition((dsBody["thinking"] as? [String:String])?["type"] == "disabled" && dsBody["messages"] != nil)
    precondition(open.value(forHTTPHeaderField:"Authorization") == "Bearer test-key" && !open.httpShouldHandleCookies)
    for url in ["", "https://name:pass@server.invalid", "http://localhost.bad.invalid", "http://127.0.0.1@server.invalid",
                "http://127.0.0.1:70000", "https://server.invalid/#x", "https://server.invalid/?key=test", "file:///tmp/demo"] {
        rejected { _ = try ChatHTTP.url(.compatible, endpoint: url) }
    }
    rejected { _ = try ChatHTTP.makeRequest(query(.compatible, "https://api.example/v1")) }
    rejected { _ = try ChatHTTP.url(.ollama, endpoint: "https://server.invalid") }
    rejected { _ = try ChatHTTP.makeRequest(query(.openAI, "", key:"bad\r\nX-Test: 1")) }
    let boundary = String(repeating:"B", count:2048)
    let accepted = try ChatHTTP.makeRequest(query(.openAI, "", key:boundary))
    precondition(accepted.value(forHTTPHeaderField:"Authorization") == "Bearer " + boundary)
    rejected { _ = try ChatHTTP.makeRequest(query(.openAI, "", key:boundary + "C")) }
    let ollama = try ChatHTTP.makeRequest(query(.ollama, "", key:"ignored"))
    precondition(ollama.url?.absoluteString == "http://127.0.0.1:11434/v1/chat/completions")
    precondition(ollama.value(forHTTPHeaderField:"Authorization") == nil)
    let full = try ChatHTTP.url(.compatible, endpoint:"https://api.example/custom/v1/chat/completions/")
    let base = try ChatHTTP.url(.compatible, endpoint:"https://api.example/custom/v1/")
    let ipv6 = try ChatHTTP.url(.compatible, endpoint:"http://[::1]:1234")
    precondition(base == full && ipv6.path == "/v1/chat/completions")
    let response = #"{"status":"completed","output":[{"type":"reasoning","content":[{"text":"private"}]},{"type":"message","role":"assistant","content":[{"type":"output_text","text":"你好"}]}]}"#
    let greeting = try ChatHTTP.parse(Data(response.utf8), provider:.openAI)
    precondition(greeting == "你好")
    let chat = #"{"choices":[{"finish_reason":"stop","message":{"role":"assistant","content":"<think>内部</think> 在呢","reasoning_content":"private"}}]}"#
    let dsText = try ChatHTTP.parse(Data(chat.utf8), provider:.deepseek)
    precondition(dsText == "在呢")
    for bad in ["{}", #"{"error":{"message":"private"}}"#, #"{"choices":[{"message":{"content":"<think>private"}}]}"#,
                #"{"choices":[{"message":{"role":"tool","content":"private"}}]}"#, chat.replacingOccurrences(of:"stop",with:"length")] {
        rejected { _ = try ChatHTTP.parse(Data(bad.utf8),provider:.compatible) }
    }
    print("PASS fixed API hosts, offline OpenAI and DeepSeek payloads, URL and key validation, reasoning omitted")
    for provider in [ChatProvider.compatible,.ollama] {
        let server = try ChatLoopback()
        let received = server.serve(chat)
        let reply = try await ChatHTTP.reply(query(provider, server.endpoint, key: "fixture"))
        let http = try await received.value
        precondition(reply == "在呢" && http.hasPrefix("POST /v1/chat/completions HTTP/1.1"))
        precondition(http.contains("测试问候") && http.contains("简短回复"))
        precondition(http.contains("Bearer fixture") == (provider == .compatible))
    }
    let first = try ChatLoopback(), other = try ChatLoopback()
    let redirect = first.serve("private", status:307, headers:"Location: \(other.endpoint)/target\r\n")
    do {
        _ = try await ChatHTTP.reply(query(.compatible, first.endpoint, key:"fixture"))
        preconditionFailure("unexpected redirect")
    } catch let failure as ChatFailure { precondition(failure.message.contains("跳转")) }
    _ = try await redirect.value
    precondition(!other.receivedConnection(40))
    let wrongKey = first.serve("private",status:401)
    do {
        _ = try await ChatHTTP.reply(query(.compatible, first.endpoint, key:"fixture"))
        preconditionFailure("unexpected authorization success")
    } catch let failure as ChatFailure { precondition(!failure.message.contains("private") && failure.message.contains("密钥")) }
    _ = try await wrongKey.value
    let oversized = first.serve("{", declaredBytes: 1024 * 1024)
    do {
        _ = try await ChatHTTP.reply(query(.compatible, first.endpoint))
        preconditionFailure("unexpected oversized reply")
    } catch let failure as ChatFailure { precondition(failure.message.contains("大小限制")) }
    _ = try await oversized.value
    let stalled = first.serve("{", stall:true)
    let pending = query(.compatible, first.endpoint)
    let task = Task { try await ChatHTTP.reply(pending) }
    for _ in 0..<200 {
        if first.hasStalled { break }
        try await Task.sleep(nanoseconds:10_000_000)
    }
    precondition(first.hasStalled)
    task.cancel()
    do { _ = try await task.value; preconditionFailure("failed to cancel") }
    catch is CancellationError {}
    _ = try await stalled.value
    print("PASS loopback compatible and Ollama chat, 307 stopped, 401 sanitized, oversize rejected, cancellation closes socket")
}
