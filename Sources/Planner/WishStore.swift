import Foundation
import Combine

// A wish carries neither a deadline nor any reference to a reminder or a job.
struct Wish: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var note: String
    var fulfilled: Bool
}

@MainActor final class WishStore: ObservableObject {
    private let file: URL
    @Published private(set) var items: [Wish] = []
    @Published private(set) var error: String?
    @Published private(set) var removed: Wish?
    private var removedAt = 0
    private(set) var blocked = false
    @Published var draft = ""
    @Published var draftNote = ""
    @Published var showNote = false
    @Published var expanded = false
    @Published var editing: UUID?

    init(directory: URL) {
        file = directory.appendingPathComponent("wishes-v1.json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            let list = try JSONDecoder().decode([Wish].self, from: Data(contentsOf: file))
            guard Set(list.map(\.id)).count == list.count,
                  list.allSatisfy({ !Self.clean($0.title).isEmpty }) else {throw CocoaError(.fileReadCorruptFile)}
            items = list
        } catch {
            blocked = true
            self.error = "没能读取想做的事，原文件已保留。"
        }
    }

    private static func clean(_ text: String) -> String {text.trimmingCharacters(in: .whitespacesAndNewlines)}
    func matching(_ query: String) -> [Wish] {
        let word = Self.clean(query)
        guard !word.isEmpty else {return items}
        return items.filter { $0.title.localizedCaseInsensitiveContains(word) ||
            $0.note.localizedCaseInsensitiveContains(word) || $0.id == editing }
    }
    @discardableResult private func commit(_ list: [Wish]) -> Bool {
        guard !blocked else {return false}
        if items == list {return true}
        do {
            try JSONEncoder().encode(list).write(to: file, options: .atomic)
            items = list
            error = nil
            return true
        } catch {
            self.error = "没能写入想做的事，请检查可用空间。"
            return false
        }
    }
    @discardableResult func add() -> UUID? {
        let title = Self.clean(draft)
        guard !title.isEmpty else {return nil}
        let entry = Wish(id: UUID(), title: title, note: Self.clean(draftNote), fulfilled: false)
        guard commit([entry] + items) else {return nil}
        draft = ""
        draftNote = ""
        showNote = false
        editing = nil
        return entry.id
    }
    @discardableResult func edit(_ id: UUID, title: String, note: String) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else {return false}
        var list = items
        let value = Self.clean(title)
        // Clearing a title should never discard a note or delete an entry.
        if !value.isEmpty {list[index].title = value}
        list[index].note = Self.clean(note)
        return commit(list)
    }
    func mark(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else {return}
        var list = items
        list[index].fulfilled.toggle()
        if commit(list), editing == id {editing = nil}
    }
    func move(_ id: UUID, to target: UUID, matching query: String) {
        guard let current = items.first(where: { $0.id == id }), id != target else {return}
        let visible = Set(matching(query).filter { $0.fulfilled == current.fulfilled }.map(\.id))
        let slots = items.indices.filter { visible.contains(items[$0].id) }
        var rows = slots.map {items[$0]}
        guard let a = rows.firstIndex(where: {$0.id == id}),
              let b = rows.firstIndex(where: {$0.id == target}) else {return}
        rows.insert(rows.remove(at: a), at: b)
        var list = items
        for (index, value) in zip(slots, rows) {list[index] = value}
        commit(list)
    }
    func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else {return}
        var list = items
        let entry = list.remove(at: index)
        guard commit(list) else {return}
        if editing == id {editing = nil}
        removedAt = index
        removed = entry
    }
    func undoRemoval() {
        guard let entry = removed, !items.contains(where: { $0.id == entry.id }) else {return}
        var list = items
        list.insert(entry, at: min(list.count, removedAt))
        if commit(list) {
            removed = nil
            if entry.fulfilled {expanded = true}
        }
    }
}
