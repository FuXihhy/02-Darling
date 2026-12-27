import Foundation

/// A fresh, stateless session for a single explicitly requested reply.
enum ChatHTTP {
    private static let maximumBytes = 512 * 1024
    private static let loopback = ["127.0.0.1", "localhost", "[::1]", "::1"]

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            // Even a redirect to the same origin could forward the prompt and bearer token.
            completionHandler(nil)
        }
    }

    private static func local(_ host: String?) -> Bool {
        guard let host else { return false }
        return loopback.contains(host.lowercased())
    }

    static func requiresKey(_ kind: ChatProvider, url: URL) -> Bool {
        switch kind {
        case .deepseek, .openAI: return true
        case .compatible: return !local(url.host)
        default: return false
        }
    }

    static func url(_ kind: ChatProvider, endpoint: String) throws -> URL {
        switch kind {
        case .deepseek: return URL(string: "https://api.deepseek.com/chat/completions")!
        case .openAI: return URL(string: "https://api.openai.com/v1/responses")!
        case .compatible, .ollama: break
        default: throw ChatFailure("当前服务请改用命令行连接。")
        }
        var raw = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind == .ollama && raw.isEmpty { raw = "http://127.0.0.1:11434/v1" }
        let invalid = ChatFailure("请填写有效的 API 地址，去掉用户名、密码、查询参数和片段。")
        guard raw.utf8.count <= 2048, !raw.contains("\\"),
              var parts = URLComponents(string: raw, encodingInvalidCharacters: false),
              let host = parts.host, !host.isEmpty, parts.percentEncodedHost?.contains("%") == false,
              let scheme = parts.scheme?.lowercased(), ["http","https"].contains(scheme),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.port.map({ (1...65535).contains($0) }) ?? true else { throw invalid }
        if kind == .ollama && !local(host) {
            throw ChatFailure("Ollama 只连接本机，其他服务请选兼容 API。")
        }
        if scheme != "https" && !local(host) {
            throw ChatFailure("远程连接请使用 HTTPS。只有本机地址可以用 HTTP。")
        }
        parts.scheme = scheme
        parts.host = host.lowercased()
        var path = parts.percentEncodedPath
        while path.last == "/" { path.removeLast() }
        if path.isEmpty { path = "/v1" }
        if !path.hasSuffix("/chat/completions") { path += "/chat/completions" }
        parts.percentEncodedPath = path
        guard let url = parts.url else { throw invalid }
        return url
    }

    static func makeRequest(_ request: ChatRequest) throws -> URLRequest {
        let target = try url(request.provider, endpoint: request.endpoint)
        let model = request.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty, model.utf8.count <= 256 else { throw ChatFailure("请检查模型名称。") }
        let messages = request.messages.map { ["role": $0.role, "content": $0.content] }
        var body: [String:Any] = ["model":model, "stream":false]
        if request.provider == .openAI {
            body["input"] = messages
            body["store"] = false
            body["max_output_tokens"] = 1024
        } else {
            body["messages"] = messages
            body["max_tokens"] = 1024
            if request.provider == .deepseek { body["thinking"] = ["type":"disabled"] }
            if target.host?.lowercased() == "api.openai.com" { body["store"] = false }
        }
        var result = URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        result.httpMethod = "POST"
        result.httpShouldHandleCookies = false
        result.setValue("application/json", forHTTPHeaderField: "Content-Type")
        result.setValue("application/json", forHTTPHeaderField: "Accept")
        result.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        let key = request.key.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty, request.provider != .ollama {
            guard key.utf8.count <= 2048, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
                throw ChatFailure("密钥格式不正确，请检查是否包含空格或换行。")
            }
            result.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        } else if requiresKey(request.provider, url: target) {
            throw ChatFailure("请先填写这个服务的 API 密钥。")
        }
        result.httpBody = try JSONSerialization.data(withJSONObject: body)
        return result
    }

    private static func statusError(_ code: Int, provider: ChatProvider) -> ChatFailure {
        switch code {
        case 300..<400: return ChatFailure("服务要求跳转，已停止发送。请填写最终的 API 地址。")
        case 401, 403: return ChatFailure("请检查 API 密钥和模型使用权限。")
        case 402: return ChatFailure("服务账户余额不足，请检查用量。")
        case 404 where provider == .ollama: return ChatFailure("没找到本机模型，请用 ollama list 核对模型名称。")
        case 400, 404, 422: return ChatFailure("服务未接受请求，请核对模型名称和 API 地址。")
        case 408, 504: return ChatFailure("服务响应超时，请稍后再试。")
        case 429: return ChatFailure("请求过于频繁或额度不足，请稍后再试。")
        case 500..<600: return ChatFailure("模型服务暂时不可用，请稍后再试。")
        default: return ChatFailure("模型服务请求失败（HTTP \(code)）。")
        }
    }

    /// Read only the final assistant text. Never render tool calls, reasoning or server error details.
    static func parse(_ data: Data, provider: ChatProvider) throws -> String {
        let empty = ChatFailure("没有收到可显示的文字，请检查模型和接口格式。")
        let incomplete = ChatFailure("回复没有生成完，可以把问题说短一点再试。")
        guard data.count <= maximumBytes,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              object["error"] == nil || object["error"] is NSNull else { throw empty }
        var text = ""
        if provider == .openAI {
            if let status = object["status"] as? String, status != "completed" { throw incomplete }
            let output = object["output"] as? [[String:Any]] ?? []
            for item in output where item["type"] as? String == "message" && item["role"] as? String == "assistant" {
                let parts = item["content"] as? [[String:Any]] ?? []
                for part in parts where part["type"] as? String == "output_text" {
                    if let line = part["text"] as? String { text += line + "\n" }
                }
            }
        } else {
            guard let choice = (object["choices"] as? [[String:Any]])?.first,
                  let message = choice["message"] as? [String:Any],
                  message["role"] as? String ?? "assistant" == "assistant" else { throw empty }
            if choice["finish_reason"] as? String == "length" { throw incomplete }
            if let plain = message["content"] as? String { text = plain }
            else if let parts = message["content"] as? [[String:Any]] {
                for part in parts where part["type"] as? String == "text" {
                    if let line = part["text"] as? String { text += line + "\n" }
                }
            }
        }
        if let boundary = text.range(of: "</think>", options: [.backwards,.caseInsensitive]) {
            text = String(text[boundary.upperBound...])
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.range(of: "<think>", options: .caseInsensitive) == nil else { throw empty }
        guard text.count <= 8000 else { throw incomplete }
        return text
    }

    static func reply(_ request: ChatRequest) async throws -> String {
        try Task.checkCancellation()
        let query = try makeRequest(request)
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 90
        if local(query.url?.host) { config.connectionProxyDictionary = [:] }
        let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            return try await withTaskCancellationHandler {
                try Task.checkCancellation()
                let (bytes, response) = try await session.bytes(for: query)
                guard let http = response as? HTTPURLResponse else { throw ChatFailure("模型服务返回了未知格式。") }
                guard (200...299).contains(http.statusCode) else {
                    throw statusError(http.statusCode, provider: request.provider)
                }
                let oversized = ChatFailure("回复超出大小限制，请缩短问题再试。")
                guard http.expectedContentLength <= Int64(maximumBytes) else { throw oversized }
                var data = Data()
                for try await byte in bytes {
                    guard data.count < maximumBytes else { throw oversized }
                    data.append(byte)
                }
                try Task.checkCancellation()
                return try parse(data, provider: request.provider)
            } onCancel: {
                session.invalidateAndCancel()
            }
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            if let failure = error as? ChatFailure { throw failure }
            if (error as? URLError)?.code == .timedOut { throw ChatFailure("模型响应超时，请稍后再试。") }
            if request.provider == .ollama { throw ChatFailure("连不上本机 Ollama，请确认它已启动并检查端口。") }
            throw ChatFailure("暂时连不上模型，请检查网络、服务地址和证书。")
        }
    }
}
