import Foundation

enum ChatProvider: String, CaseIterable, Codable, Sendable {
    case codex, agy, deepseek, openAI, compatible, ollama
    var label: String {
        switch self {
        case .codex: "Codex"
        case .agy: "Antigravity · agy"
        case .deepseek: "DeepSeek"
        case .openAI: "OpenAI API"
        case .compatible: "兼容 API"
        case .ollama: "Ollama"
        }
    }
    var cli: Bool { self == .codex || self == .agy }
    var custom: Bool { self == .compatible || self == .ollama }
    var defaultModel: String {
        switch self {
        case .deepseek: "deepseek-flash"
        case .openAI: "gpt-5.4-mini"
        case .ollama: "qwen2.5:3b"
        default: ""
        }
    }
}
struct ChatMessage: Codable, Sendable, Equatable {
    let role: String
    let content: String
}
struct ChatRequest: Sendable {
    let provider: ChatProvider
    let endpoint: String
    let model: String
    let executable: String
    let key: String
    let messages: [ChatMessage]
}
struct ChatFailure: LocalizedError, Sendable {
    let message: String
    init(_ message:String) { self.message = message }
    var errorDescription: String? { message }
}

struct ChatProfile: Codable, Equatable, Sendable {
    var model = ""
    var endpoint = ""
    var executable = ""
    init(_ provider: ChatProvider) {
        model = provider.defaultModel
        if provider == .ollama { endpoint = "http://127.0.0.1:11434/v1" }
    }
}

