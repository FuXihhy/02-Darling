import CryptoKit
import Foundation
import Security
import os

/// Only call on explicit chat actions. SecItem may wait for user interaction.
final class ChatKeys: Sendable {
    private let isolatedKeys: OSAllocatedUnfairLock<[String:String]>?

    init(isolated: Bool) {
        isolatedKeys = isolated ? OSAllocatedUnfairLock(initialState: [:]) : nil
    }

    private func account(_ provider: ChatProvider, _ endpoint: String) -> String? {
        switch provider {
        case .openAI, .deepseek:
            return provider.rawValue
        case .compatible:
            // Bind to the exact endpoint, including path and case, without
            // exposing a private URL in the Keychain Access account field.
            let address = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !address.isEmpty else { return nil }
            let digest = SHA256.hash(data: Data(address.utf8))
            return provider.rawValue + "." + digest.map { String(format: "%02x", $0) }.joined()
        case .codex, .agy, .ollama:
            return nil
        }
    }

    private func identity(_ account: String) throws -> [String:Any] {
        guard let id = Bundle.main.bundleIdentifier, !id.isEmpty else {
            throw ChatFailure("无法确认应用身份，请从已安装的桌宠打开。")
        }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: id + ".companion.chat.v1",
                kSecAttrAccount as String: account,
                kSecAttrSynchronizable as String: false]
    }

    /// Use the same limits before replacing a credential and before sending it.
    static func validate(_ input: String) throws -> String {
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.utf8.count <= 2048 else {
            throw ChatFailure("API 密钥过长，请使用不超过 2048 个可见 ASCII 字符的密钥。")
        }
        guard !token.isEmpty, token.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw ChatFailure("请输入有效的 API 密钥，检查是否含有空格或换行。")
        }
        return token
    }

    private func check(_ status: OSStatus) throws {
        if status == errSecUserCanceled { throw ChatFailure("已取消钥匙串操作。") }
        guard status == errSecSuccess else {
            throw ChatFailure("无法访问模型对话的密钥，请检查这台 Mac 的钥匙串授权。")
        }
    }

    func read(_ kind: ChatProvider, endpoint: String) throws -> String {
        guard let id = account(kind, endpoint) else { return "" }
        if let isolatedKeys { return isolatedKeys.withLock { $0[id] ?? "" } }
        var query = try identity(id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return "" }
        try check(status)
        guard let data = item as? Data, let token = String(data: data, encoding: .utf8) else {
            throw ChatFailure("无法读取已存的模型密钥，请重新保存。")
        }
        return try Self.validate(token)
    }

    func save(_ key: String, for kind: ChatProvider, endpoint: String) throws {
        guard let id = account(kind, endpoint) else {
            throw ChatFailure("请先选择需要密钥的服务，并填写接口地址。")
        }
        let token = try Self.validate(key)
        if let isolatedKeys { return isolatedKeys.withLock { $0[id] = token } }
        let query = try identity(id)
        let value = [kSecValueData as String: Data(token.utf8)]
        var item = query
        item[kSecAttrLabel as String] = "02 · Darling / 模型对话 / " + kind.rawValue
        item[kSecValueData as String] = Data(token.utf8)
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem {
            try check(SecItemUpdate(query as CFDictionary, value as CFDictionary))
        } else {
            try check(status)
        }
    }

    func remove(_ kind: ChatProvider, endpoint: String) throws {
        guard let id = account(kind, endpoint) else { return }
        if let isolatedKeys { return isolatedKeys.withLock { $0[id] = nil } }
        let query = try identity(id)
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }
}
