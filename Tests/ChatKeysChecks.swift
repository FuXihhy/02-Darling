import Foundation

func checkChatKeys() throws {
    let keys = ChatKeys(isolated: true)
    let address = "https://example.invalid/tenant-a/v1"
    func expect(_ kind: ChatProvider, _ url: String, _ expected: String) throws {
        let actual = try keys.read(kind, endpoint: url)
        precondition(actual == expected, "Incorrect credential scope")
    }
    func rejected(_ operation: () throws -> Void) throws {
        do {
            try operation()
            preconditionFailure("Invalid credential was accepted")
        } catch is ChatFailure {}
    }

    try expect(.deepseek, "", "")
    try keys.save("  synthetic-a\n", for: .deepseek, endpoint: "")
    try keys.save("synthetic-b", for: .openAI, endpoint: "")
    try keys.save("synthetic-c", for: .compatible, endpoint: " \(address)\n")
    try expect(.compatible, address, "synthetic-c")
    for changed in ["", address + "/", address.uppercased(), "https://example.invalid/tenant-b/v1",
                    "https://other.invalid/tenant-a/v1", "https://api.deepseek.com/chat/completions"] {
        try expect(.compatible, changed, "")
    }
    for kind in [ChatProvider.codex, .agy, .ollama] {
        try expect(kind, address, "")
        try rejected { try keys.save("synthetic", for: kind, endpoint: address) }
    }
    try rejected { try keys.save("synthetic", for: .compatible, endpoint: " ") }
    for bad in ["", "  ", "bad key", "bad\r\nkey", "bad\0key", "bad\u{200b}key"] {
        try rejected { try keys.save(bad, for: .compatible, endpoint: address) }
    }
    try expect(.compatible, address, "synthetic-c")
    try keys.save("replacement", for: .compatible, endpoint: address)
    try keys.save("other", for: .compatible, endpoint: address + "/other")
    try expect(.compatible, address, "replacement")
    let separate = try ChatKeys(isolated: true).read(.compatible, endpoint: address)
    precondition(separate.isEmpty)
    try keys.remove(.compatible, endpoint: address)
    try keys.remove(.compatible, endpoint: address)
    try expect(.compatible, address, "")
    try expect(.compatible, address + "/other", "other")
    try expect(.deepseek, "", "synthetic-a")
    try expect(.openAI, "", "synthetic-b")
    print("PASS isolated chat keys, provider and endpoint separation, update, delete and rejected inputs")
}
