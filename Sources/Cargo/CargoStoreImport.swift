import AppKit
import UniformTypeIdentifiers
import ImageIO

enum CargoInput {
    case file(URL)
    case bytes(Data, name:String, source:URL? = nil)
    case string(String)
}

/// Only read the image bytes if the receiving application requests them.
/// Finder can use the URL alone for a batch drag.
private final class CargoFileProvider:NSObject,NSPasteboardItemDataProvider {
    let file:URL
    init(_ file:URL) {self.file=file}
    func pasteboard(_ pasteboard:NSPasteboard?,item:NSPasteboardItem,provideDataForType type:NSPasteboard.PasteboardType) {
        guard let data=try? Data(contentsOf:file,options:.mappedIfSafe) else {return}
        item.setData(data,forType:type)
    }
}

extension CargoStore {
    private static let textMarker=NSPasteboard.PasteboardType("local.darling.cargo-text")
    private static let imageTypes: [(NSPasteboard.PasteboardType,String)] = [
        (.png,"png"), (.init("public.jpeg"),"jpg"), (.init("com.compuserve.gif"),"gif"),
        (.init("public.heic"),"heic"), (.init("org.webmproject.webp"),"webp"), (.tiff,"tiff")
    ]
    static var acceptedTypes: [NSPasteboard.PasteboardType] {
        [.fileURL, .URL, .string, .pdf, .rtf] + imageTypes.map(\.0)
            + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) }
    }

    func add(_ urls: [URL]) {
        let values: [CargoInput] = urls.compactMap {
            if $0.isFileURL {return .file($0)}
            if CargoDisk.http($0.absoluteString) != nil {return .string($0.absoluteString)}
            return nil
        }
        ingest(values,skipped:urls.count-values.count)
    }

    func addText(_ value:String) {ingest([.string(value)])}

    /// Materialize the transfer while the source still owns the pasteboard.
    /// A single item often advertises a file URL, an image and its display name.
    @discardableResult func accept(_ pasteboard:NSPasteboard) -> Bool {
        guard acceptsDeposits else {message="暂存舱暂时只读";return false}
        let parts = pasteboard.pasteboardItems ?? []
        let direct=[NSPasteboard.PasteboardType.fileURL,.pdf]+Self.imageTypes.map(\.0)
        if pasteboard.name != .general, !parts.contains(where:{$0.availableType(from:direct) != nil}),
           let promises=pasteboard.readObjects(forClasses:[NSFilePromiseReceiver.self],options:nil) as? [NSFilePromiseReceiver],
           !promises.isEmpty {
            return acceptPromises(promises)
        }
        let input = parts.compactMap {item -> CargoInput? in
            if item.types.contains(Self.textMarker),let text=item.string(forType:.string) {return .string(text)}
            if let raw=item.string(forType:.fileURL),let file=URL(string:raw),file.isFileURL {
                return .file(file)
            }
            for (type, ext) in Self.imageTypes where item.types.contains(type) {
                if let data=item.data(forType:type), !data.isEmpty {
                    var source:URL?
                    if let raw=item.string(forType:.URL),let link=CargoDisk.http(raw),
                       var parts=URLComponents(url:link,resolvingAgainstBaseURL:false) {
                        parts.user=nil;parts.password=nil;parts.query=nil;parts.fragment=nil
                        source=parts.url
                    }
                    return .bytes(data,name:"图片."+ext,source:source)
                }
            }
            if let pdf=item.data(forType:.pdf),!pdf.isEmpty {return .bytes(pdf,name:"文档.pdf")}
            if let value=item.string(forType:.URL),CargoDisk.http(value) != nil {return .string(value)}
            if let value=item.string(forType:.string), !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                return .string(value)
            }
            if let d=item.data(forType:.rtf), let string=NSAttributedString(rtf:d,documentAttributes:nil)?.string,
               !string.isEmpty {return .string(string)}
            return nil
        }
        guard !input.isEmpty else {message="请放入文件、图片、网页或文字";return false}
        ingest(input,skipped:parts.count-input.count)
        return true
    }

    private func acceptPromises(_ receivers:[NSFilePromiseReceiver]) -> Bool {
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent("02-receive-"+UUID().uuidString,isDirectory:true)
        do {try CargoDisk.prepare(temp)} catch {message="无法接收文件";return false}
        let awaiting="等待来源应用准备文件…"
        message=awaiting
        let expected=receivers.reduce(0) { $0+max($1.fileTypes.count,1) }
        var remaining=expected
        // Some legacy sources never complete the promise. Don't report a
        // successful save until a file has actually arrived.
        DispatchQueue.main.asyncAfter(deadline:.now()+30) { [weak self] in
            if remaining>0,self?.message==awaiting {
                self?.message="来源应用仍未提供文件，也可以保存后再拖入"
            }
        }
        for receiver in receivers {
            receiver.receivePromisedFiles(atDestination:temp,options:[:],operationQueue:.main) { [weak self] url,error in
                Task { @MainActor in
                    guard let self else {return}
                    remaining-=1
                    let delivered=error==nil && url.deletingLastPathComponent().standardizedFileURL.path==temp.standardizedFileURL.path
                    if delivered {self.add([url])}
                    else {self.message="来源应用未能提供文件，请重试"}
                    self.enqueue {
                        if delivered {try? FileManager.default.removeItem(at:url)}
                        // All senders share a destination. rmdir cannot delete
                        // files that arrived from another outstanding promise.
                        if remaining<=0 {_ = rmdir(temp.path)}
                    }
                }
            }
        }
        return true
    }

    /// A Finder target receives files. Text and browser targets can instead
    /// request the original characters or URL without a path conversion.
    func pasteboardWriters(_ items:[CargoItem]) -> [NSPasteboardItem] {
        items.compactMap { item in
            let file=url(item)
            guard FileManager.default.fileExists(atPath:file.path) else {return nil}
            let writer=NSPasteboardItem()
            if let value=item.text {
                if item.kind == .link {writer.setString(value,forType:.URL)}
                writer.setString(value,forType:.string)
                writer.setString("1",forType:Self.textMarker)
            }
            writer.setString(file.absoluteString,forType:.fileURL)
            if item.kind == .image || item.kind == .pdf,
               let type=UTType(filenameExtension:file.pathExtension),type.conforms(to:.image) || type == .pdf {
                writer.setDataProvider(CargoFileProvider(file),forTypes:[.init(type.identifier)])
            }
            return writer
        }
    }
}

enum CargoDisk {
    static let fm=FileManager.default
    static func prepare(_ directory:URL) throws {
        try fm.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        guard try directory.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw CargoIssue("临时目录不能是符号链接")
        }
    }

    static func validName(_ name:String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && name.utf8.count<=255
        && name.rangeOfCharacter(from:CharacterSet(charactersIn:"/:").union(.controlCharacters))==nil
    }
    static func http(_ value:String) -> URL? {
        guard value.rangeOfCharacter(from:CharacterSet.whitespacesAndNewlines.union(.controlCharacters))==nil,
              let url=URL(string:value),["http","https"].contains(url.scheme?.lowercased() ?? ""),
              let host=url.host,!host.isEmpty else {return nil}
        return url
    }
    static func textPayload(_ value:String,kind:CargoKind) throws -> (value:String,data:Data) {
        let trimmed=value.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty else {throw CargoIssue("文字不能为空")}
        if kind == .link {
            guard let url=http(trimmed) else {throw CargoIssue("请填写完整的网页地址")}
            return (trimmed,try PropertyListSerialization.data(fromPropertyList:["URL":url.absoluteString],
                                                                 format:.xml,options:0))
        }
        return (value,Data(value.utf8))
    }

    /// Validate directory transfers before recursively copying. In particular
    /// do not follow a link into arbitrary files or copy the shelf into itself.
    static func validate(_ source: URL, excluding destination: URL) throws {
        let keys:Set<URLResourceKey>=[.isSymbolicLinkKey,.isDirectoryKey,.isRegularFileKey,.isAliasFileKey]
        func checkType(_ file:URL) throws -> Bool {
            let values=try file.resourceValues(forKeys:keys)
            guard values.isSymbolicLink != true,values.isAliasFile != true,
                  values.isDirectory==true || values.isRegularFile==true else {
                throw CargoIssue("暂不收取替身、符号链接或特殊文件")
            }
            return values.isDirectory==true
        }
        guard try checkType(source) else {return}
        let path=source.resolvingSymlinksInPath().standardizedFileURL.path
        let to=destination.resolvingSymlinksInPath().standardizedFileURL.path
        guard path != "/",path != to,!to.hasPrefix(path+"/") else {throw CargoIssue("不能将文件夹复制到自身")}
        var failed=false
        guard let entries=fm.enumerator(at:source,includingPropertiesForKeys:Array(keys),options:[],
                                        errorHandler:{_,_ in failed=true; return false}) else {
            throw CargoIssue("无法读取文件夹")
        }
        for case let file as URL in entries {
            _ = try checkType(file)
        }
        if failed {throw CargoIssue("部分文件不可访问")}
    }

    static func collect(_ input:[CargoInput], root:URL) -> (items:[CargoItem],issue:String?) {
        var items=[CargoItem]()
        var issue:String?
        for source in input {
            let id=UUID()
            let folder=root.appendingPathComponent(id.uuidString,isDirectory:true)
            do {
                try prepare(folder)
                let item=try autoreleasepool {try store(source,id:id,root:root)}
                items.append(item)
            } catch {
                try? fm.removeItem(at:folder)
                issue=(error as? CargoIssue)?.errorDescription ?? "资料不可访问，请确认文件存在并允许读取。"
            }
        }
        return (items,issue)
    }

    private static func store(_ source:CargoInput,id:UUID,root:URL) throws -> CargoItem {
        switch source {
        case .file(let file):
            let scope=file.startAccessingSecurityScopedResource()
            defer {if scope {file.stopAccessingSecurityScopedResource()}}
            guard file.isFileURL, file.host==nil || file.host=="" || file.host=="localhost",
                  validName(file.lastPathComponent) else {throw CargoIssue("无法识别此文件名或地址")}
            try validate(file,excluding:root)
            let details=try file.resourceValues(forKeys:[.isDirectoryKey,.contentTypeKey])
            let kind:CargoKind
            if details.isDirectory==true {kind = .folder}
            else if details.contentType?.conforms(to:.image)==true {kind = .image}
            else if details.contentType?.conforms(to:.pdf)==true {kind = .pdf}
            else {kind = .file}
            let item=CargoItem(id:id,name:file.lastPathComponent,kind:kind)
            try fm.copyItem(at:file,to:item.file(in:root))
            return item
        case .bytes(let data,let name,let source):
            let pdf=name.hasSuffix(".pdf")
            if !pdf {
                guard let parsed=CGImageSourceCreateWithData(data as CFData,nil), CGImageSourceGetCount(parsed)>0 else {
                    throw CargoIssue("图片数据不完整")
                }
            }
            let item=CargoItem(id:id,name:name,kind:pdf ? .pdf:.image,sourceURL:source)
            try data.write(to:item.file(in:root),options:.atomic)
            return item
        case .string(let value):
            let trimmed=value.trimmingCharacters(in:.whitespacesAndNewlines)
            let link=http(trimmed)
            let kind:CargoKind=link==nil ? .text:.link
            let payload=try textPayload(value,kind:kind)
            var title=String((link?.host ?? trimmed).prefix(36))
                .components(separatedBy:CharacterSet(charactersIn:"/:").union(.controlCharacters))
                .joined(separator:" ").trimmingCharacters(in:CharacterSet(charactersIn:".").union(.whitespacesAndNewlines))
            if title.isEmpty || title.utf8.count>200 {title=link==nil ? "文字":"网页"}
            let item=CargoItem(id:id,name:title+(link==nil ? ".txt":".webloc"),kind:kind,text:payload.value)
            try payload.data.write(to:item.file(in:root),options:.atomic)
            return item
        }
    }

    static func discard(_ items:[CargoItem],root:URL) {
        for item in items {try? fm.removeItem(at:root.appendingPathComponent(item.id.uuidString,isDirectory:true))}
    }
}
