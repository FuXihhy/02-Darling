import AppKit
import Combine

enum CargoKind: String, Codable, CaseIterable { case image, pdf, folder, file, link, text }

struct CargoItem: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var kind: CargoKind
    var text: String? = nil
    var pinned = false
    var group = ""
    var created = Date()
    var sourceURL: URL? = nil

    func file(in root: URL) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent(name, isDirectory: kind == .folder)
    }
}

enum CargoExport: String, CaseIterable {
    case copies, organized, zip, pdf, png, jpeg, ocr, markdown
    case horizontal, vertical, smaller, split
}

struct CargoIssue: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor final class CargoStore: ObservableObject {
    private struct Removed: Codable {
        var item: CargoItem
        var index: Int
        var date: Date
    }
    private struct Shelf: Codable {
        var items: [CargoItem] = []
        var removed: [Removed] = []
        var retentionDays = 0
    }

    let root: URL
    private var manifest: URL {root.appendingPathComponent("index.json")}
    private var removed: [Removed] = []
    private var locked = false
    var acceptsDeposits: Bool { !locked }
    private var work: Task<Void, Never>?
    private var pending = 0
    @Published private(set) var items: [CargoItem] = []
    @Published private(set) var busy = false
    @Published private(set) var duplicateIDs = Set<UUID>()
    @Published var message = ""
    @Published var retentionDays = 0 {
        didSet {
            guard retentionDays != oldValue else {return}
            if ![0,1,3,7,30].contains(retentionDays) || !save(items) {retentionDays=oldValue}
        }
    }
    var protectedIDs: (() -> Set<UUID>)?
    // A task references an item by ID, so editing is safe. A handoff also
    // references its exact filename and contents until its preview closes.
    weak var preview:CargoTransfer?
    private var inUseIDs:Set<UUID> { (protectedIDs?() ?? []).union(preview?.protectedIDs ?? []) }
    func canEdit(_ ids:Set<UUID>)->Bool {
        guard let preview,!preview.protectedIDs.isDisjoint(with:ids) else {return true}
        message="「交给 Codex」正在使用所选资料。请先关闭任务预览，或从预览中移除资料。"
        return false
    }
    var canUndoRemove: Bool { !removed.isEmpty }

    init(directory: URL) {
        root = directory.appendingPathComponent("DropSpace", isDirectory:true)
        do {
            try CargoDisk.prepare(root)
            guard FileManager.default.fileExists(atPath:manifest.path) else {return}
            let saved = try JSONDecoder().decode(Shelf.self, from:Data(contentsOf:manifest))
            let all = saved.items + saved.removed.map(\.item)
            guard Set(all.map(\.id)).count == all.count,
                  all.allSatisfy({CargoDisk.validName($0.name)
                      && ($0.kind != .link || CargoDisk.http($0.text ?? "") != nil)
                      && ($0.sourceURL == nil || CargoDisk.http($0.sourceURL?.absoluteString ?? "") != nil)}),
                  [0,1,3,7,30].contains(saved.retentionDays) else { throw CargoIssue("无法识别暂存舱目录") }
            items = saved.items
            removed = saved.removed
            retentionDays = saved.retentionDays
        } catch {
            locked = true
            message = "暂存舱无法打开，已保留原有资料。请检查存储位置与权限。"
        }
    }

    func url(_ item: CargoItem) -> URL { item.file(in:root) }

    func open(_ item: CargoItem) {
        let file=url(item)
        if item.kind == .link {
            guard let web=CargoDisk.http(item.text ?? ""),NSWorkspace.shared.open(web) else {
                message="无法打开该网页，请检查链接。";return
            }
            return
        }
        guard FileManager.default.fileExists(atPath:file.path) else {
            message="没有找到暂存副本。";return
        }
        // Keep executable downloads and file-based URL shortcuts inert on double-click.
        let guarded=["app","command","sh","scpt","scptd","pkg","mpkg","workflow","action",
                     "terminal","tool","webloc","inetloc","url","dmg","applescript","jar"]
        if guarded.contains(file.pathExtension.lowercased()) ||
           (item.kind != .folder && FileManager.default.isExecutableFile(atPath:file.path)) {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } else if !NSWorkspace.shared.open(file) {message="打不开这份资料，可以先将它拖到访达。"}
    }

    /// Serialize disk work but leave imports open for more drops in the meantime.
    func enqueue(_ job: @escaping @MainActor () async -> Void) {
        guard !locked else { message="暂存舱无法写入，原有资料已保留"; return }
        let previous = work
        pending += 1
        busy = true
        work = Task { @MainActor in
            await previous?.value
            await job()
            pending -= 1
            if pending == 0 { work=nil; busy=false }
        }
    }

    @discardableResult private func save(_ proposed: [CargoItem], bin: [Removed]? = nil) -> Bool {
        guard !locked else {message="暂存舱暂时只读";return false}
        do {
            let shelf = Shelf(items:proposed, removed:bin ?? removed, retentionDays:retentionDays)
            try JSONEncoder().encode(shelf).write(to:manifest, options:.atomic)
            if let bin { removed=bin }
            if !duplicateIDs.isEmpty {duplicateIDs.removeAll()}
            items=proposed
            return true
        } catch {
            message = "未能保存暂存舱，请检查可用空间和文件权限。"
            return false
        }
    }

    // A second drop can arrive while the first file is still being copied.
    func finishPendingWork() async {
        while let current=work {await current.value}
    }

    func ingest(_ input: [CargoInput], skipped: Int = 0) {
        guard !input.isEmpty else { message="没有可暂存的资料"; return }
        let base = root
        enqueue { [self] in
            message="正在收取 \(input.count) 项资料…"
            let result = await Task.detached(priority:.userInitiated) {
                CargoDisk.collect(input, root:base)
            }.value
            guard !result.items.isEmpty else {
                message=result.issue ?? "没有可暂存的资料"
                return
            }
            if save(result.items+items) {
                let failed = skipped + input.count-result.items.count
                message="已收好 \(result.items.count) 件" + (failed>0 ? "，另有 \(failed) 件未能收取" : "")
            } else {
                Task.detached { CargoDisk.discard(result.items, root:base) }
            }
        }
    }

    func reorder(_ ids: Set<UUID>, before next: UUID?) {
        guard !ids.isEmpty, next.map({!ids.contains($0)}) ?? true else {return}
        var list = items.filter {!ids.contains($0.id)}
        let location = next.flatMap {target in list.firstIndex {$0.id == target}} ?? list.count
        list.insert(contentsOf:items.filter {ids.contains($0.id)},at:location)
        if list != items {save(list)}
    }

    func pin(_ ids:Set<UUID>,_ pinned:Bool) {
        var list=items
        for i in list.indices where ids.contains(list[i].id) { list[i].pinned=pinned }
        if save(list) {message=pinned ? "已固定" : "已取消固定"}
    }

    func group(_ ids:Set<UUID>,name:String) {
        let label=String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(80))
        var list=items
        for i in list.indices where ids.contains(list[i].id) { list[i].group=label }
        if save(list) {message=label.isEmpty ? "已移出资料组" : "已保存到「\(label)」"}
    }

    func rename(_ ids:Set<UUID>,name:String) {
        guard canEdit(ids) else {return}
        guard !busy, !locked else {message="请等当前操作完成后再改名";return}
        let stem=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard CargoDisk.validName(stem), stem.utf8.count <= 180 else {message="请缩短名称并避开 / 和 :";return}
        var list=items
        let indices=list.indices.filter {ids.contains(list[$0].id)}
        var moved=[(from:URL,to:URL)]()
        do {
            for (n,i) in indices.enumerated() {
                let from=url(list[i])
                let ext=list[i].kind == .folder ? "" : from.pathExtension
                let suffix=ext.isEmpty ? "" : "."+ext
                var title=stem
                if !suffix.isEmpty && title.lowercased().hasSuffix(suffix.lowercased()) && title.count > suffix.count {
                    title.removeLast(suffix.count)
                }
                if indices.count>1 { title += String(format:" %02d",n+1) }
                list[i].name=title+suffix
                guard CargoDisk.validName(list[i].name) else {throw CargoIssue("名称过长")}
                let to=url(list[i])
                guard to != from else {continue}
                try FileManager.default.moveItem(at:from,to:to)
                moved.append((from,to))
            }
            guard save(list) else { throw CargoIssue(message) }
            message="已重命名 \(indices.count) 件资料"
        } catch {
            for pair in moved.reversed() {try? FileManager.default.moveItem(at:pair.to,to:pair.from)}
            message="改名失败，请检查资料是否可用及名称长度。"
        }
    }

    func updateText(_ id:UUID,text:String) {
        guard canEdit([id]) else {return}
        guard !busy, !locked, let index=items.firstIndex(where:{$0.id==id}),
              [.text,.link].contains(items[index].kind) else {return}
        let old=items[index]
        do {
            let value=try CargoDisk.textPayload(text,kind:old.kind)
            let file=url(old)
            let previous=try Data(contentsOf:file)
            try value.data.write(to:file,options:.atomic)
            var list=items
            list[index].text=value.value
            if save(list) {message="已保存"} else {try previous.write(to:file,options:.atomic)}
        } catch { message=error.localizedDescription }
    }

    private func moveToBin(_ ids:Set<UUID>, now:Date, expired:Bool) {
        let safe=ids.subtracting(inUseIDs)
        let bin=items.enumerated().compactMap { i,item in
            safe.contains(item.id) ? Removed(item:item,index:i,date:now) : nil
        }
        guard !bin.isEmpty else {
            if !expired {message="待办或任务预览正在使用这些资料，请先解除关联或关闭预览。"}
            return
        }
        if save(items.filter {!safe.contains($0.id)},bin:removed+bin) {
            message=(expired ? "已清理" : "已移除")+" \(bin.count) 件，可在 7 天内撤销"
            if safe.count<ids.count {message += " · 已保留正在使用的资料"}
        }
    }

    func remove(_ ids:Set<UUID>) {
        guard !busy else {message="请等当前操作完成后再移除";return}
        moveToBin(ids,now:Date(),expired:false)
    }

    func undoRemove() {
        guard let date=removed.last?.date else {return}
        var list=items
        for saved in removed where saved.date==date {
            var item=saved.item
            guard FileManager.default.fileExists(atPath:url(item).path) else {
                message="资料副本丢失，未能恢复";return
            }
            // Give an expired item a full new retention window on restore.
            if retentionDays>0, Date().timeIntervalSince(item.created)>=Double(retentionDays)*86400 {
                item.created=Date()
            }
            list.insert(item,at:min(list.count,max(0,saved.index)))
        }
        if save(list,bin:removed.filter {$0.date != date}) {message="已恢复资料"}
    }

    /// Expiry never touches user sources, groups, pinned items or linked tasks.
    func cleanExpired(now:Date = Date()) {
        guard !busy,!locked else {return}
        let keep=inUseIDs
        let obsolete=removed.filter {now.timeIntervalSince($0.date) >= 7*86400 && !keep.contains($0.item.id)}
        if !obsolete.isEmpty {
            let ids=Set(obsolete.map(\.item.id))
            if save(items,bin:removed.filter {!ids.contains($0.item.id)}) {
                let base=root
                Task.detached(priority:.utility) {CargoDisk.discard(obsolete.map(\.item),root:base)}
            }
        }
        guard retentionDays>0 else {return}
        let ids=items.filter {
            !$0.pinned && $0.group.isEmpty && now.timeIntervalSince($0.created)>=Double(retentionDays)*86400
        }.map(\.id)
        if !ids.isEmpty {moveToBin(Set(ids),now:now,expired:true)}
    }

    func checkDuplicates(_ ids:Set<UUID> = []) {
        enqueue { [self] in
            duplicateIDs=[]
            let selection=items.filter {ids.isEmpty || ids.contains($0.id)}
            let base=root
            message="正在比对文件内容…"
            let result=await Task.detached(priority:.utility) {
                CargoDisk.duplicates(selection,root:base)
            }.value
            duplicateIDs=result.matches
            let summary=duplicateIDs.isEmpty ? "没有发现重复文件" :
                "发现 \(duplicateIDs.count) 件重复文件，每组已保留第一件"
            message=summary+(result.skipped>0 ? " · 跳过 \(result.skipped) 件文件夹或不可读资料" : "")
        }
    }

    func export(_ ids:Set<UUID>,as format:CargoExport,to directory:URL) {
        guard !ids.isEmpty else {message="请先选择资料";return}
        enqueue { [self] in
            let selection=items.filter {ids.contains($0.id)}
            guard selection.count==ids.count else {message="部分资料已移除，请重新选择";return}
            message="正在处理 \(selection.count) 件资料…"
            let base=root
            do {
                let target=try await Task.detached(priority:.userInitiated) {
                    try CargoDisk.export(selection,format:format,to:directory,root:base)
                }.value
                message="已导出「\(target.lastPathComponent)」"
            } catch {message="导出失败 · "+error.localizedDescription}
        }
    }
}
