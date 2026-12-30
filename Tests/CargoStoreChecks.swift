import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Self-contained fixtures only. Never read the general pasteboard or a real
/// user's shelf. The caller supplies an empty, disposable directory.
@MainActor func checkCargoStore(_ dir:URL) async throws {
    let fm=FileManager.default
    let home=dir.appendingPathComponent("Local",isDirectory:true)
    let source=dir.appendingPathComponent("Incoming",isDirectory:true)
    let target=dir.appendingPathComponent("Exports",isDirectory:true)
    for d in [home,source,target] {try fm.createDirectory(at:d,withIntermediateDirectories:true)}
    let shelf=CargoStore(directory:home)
    func idle() async throws {
        let start=ProcessInfo.processInfo.systemUptime
        while shelf.busy {
            try await Task.sleep(for:.milliseconds(15))
            precondition(ProcessInfo.processInfo.systemUptime-start<25,"Cargo operation timed out")
        }
    }
    func names(_ dir:URL) throws -> [String] {
        try fm.contentsOfDirectory(atPath:dir.path).sorted()
    }
    let paste=NSPasteboard.withUniqueName()
    defer {paste.releaseGlobally()}
    let file=source.appendingPathComponent("test.md")
    let original=Data("Original".utf8)
    try original.write(to:file)
    let duplicate=source.appendingPathComponent("Folder/test.md")
    try fm.createDirectory(at:duplicate.deletingLastPathComponent(),withIntermediateDirectories:true)
    try Data("Another".utf8).write(to:duplicate)
    func picture(_ width:Int,_ height:Int) -> Data {
        let ctx=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red:0.8,green:0.1,blue:0.2,alpha:1))
        ctx.fill(CGRect(x:0,y:0,width:width,height:height))
        let output=NSMutableData()
        let encoder=CGImageDestinationCreateWithData(output,UTType.png.identifier as CFString,1,nil)!
        CGImageDestinationAddImage(encoder,ctx.makeImage()!,nil)
        precondition(CGImageDestinationFinalize(encoder))
        return output as Data
    }
    let a=NSPasteboardItem(),b=NSPasteboardItem(),c=NSPasteboardItem(),d=NSPasteboardItem()
    a.setString(file.absoluteString,forType:.fileURL)
    a.setString("shadow text",forType:.string)
    b.setString("https://example.invalid/help",forType:.URL)
    c.setString("  第一行\n第二行\n",forType:.string)
    d.setData(picture(31,19),forType:.png)
    d.setString("https://example.invalid/image?temporary=1#details",forType:.URL)
    paste.clearContents()
    precondition(paste.writeObjects([a,b,c,d]))
    precondition(shelf.accept(paste))
    // Rapid drops must not overwrite each other or reorder the original batch.
    shelf.add([duplicate,duplicate.deletingLastPathComponent()])
    shelf.addText("追加文字")
    try await idle()
    precondition(shelf.items.map(\.kind)==[.text,.file,.folder,.file,.link,.text,.image],shelf.message)
    let first=shelf.items[0],folder=shelf.items[2],copied=shelf.items[3]
    let url=shelf.items[4],note=shelf.items[5],image=shelf.items[6]
    precondition(shelf.url(copied) != file)
    let data=try Data(contentsOf:shelf.url(copied))
    precondition(data==original)
    let nested=try Data(contentsOf:shelf.url(folder).appendingPathComponent("test.md"))
    precondition(nested != original)
    let link=try PropertyListSerialization.propertyList(from:Data(contentsOf:shelf.url(url)),format:nil) as? [String:String]
    precondition(link?["URL"]=="https://example.invalid/help")
    precondition(note.text=="  第一行\n第二行\n")
    precondition(image.sourceURL?.absoluteString=="https://example.invalid/image")
    let writers=shelf.pasteboardWriters([url,note,image])
    precondition(writers.count==3 && writers[0].string(forType:.URL)==url.text)
    precondition(writers[1].string(forType:.string)==note.text)
    precondition(writers[2].string(forType:.fileURL)==shelf.url(image).absoluteString)
    paste.clearContents()
    precondition(paste.writeObjects(writers))
    let bytes=try Data(contentsOf:shelf.url(image))
    precondition(paste.pasteboardItems?.last?.data(forType:.png)==bytes)
    let other=CargoStore(directory:dir.appendingPathComponent("RoundTrip"))
    precondition(other.accept(paste))
    while other.busy {try await Task.sleep(for:.milliseconds(10))}
    precondition(other.items.map(\.kind)==[.link,.text,.image])
    print("PASS cargo mixed pasteboard, one representation per item, rapid deposits, nested copies and outbound URL/text/file")
    shelf.updateText(note.id,text:"Revised")
    let revised=try String(contentsOf:shelf.url(note),encoding:.utf8)
    precondition(revised=="Revised")
    shelf.updateText(url.id,text:"file:///etc")
    precondition(shelf.items.first(where:{$0.id==url.id})?.text==url.text)
    shelf.reorder([url.id,note.id],before:first.id)
    precondition(shelf.items.prefix(2).map(\.id)==[url.id,note.id])
    let both=Set(shelf.items.filter {$0.kind == .file}.map(\.id))
    shelf.export(both,as:.copies,to:target)
    shelf.export(both,as:.copies,to:target)
    try await idle()
    let batches=try names(target)
    let filenames=try names(target.appendingPathComponent("暂存资料"))
    precondition(batches.count==2 && filenames==["test (2).md","test.md"],shelf.message)
    shelf.rename(both,name:"材料")
    precondition(shelf.items.filter {$0.kind == .file}.map(\.name)==["材料 01.md","材料 02.md"])
    shelf.rename([url.id],name:"../oops")
    precondition(shelf.items[0].name==url.name)
    shelf.group([first.id],name:"资料组")
    shelf.pin([folder.id],true)
    shelf.protectedIDs = {[copied.id]}
    let previous=shelf.items
    shelf.remove([url.id,copied.id,folder.id])
    precondition(shelf.items.count==previous.count-2 && shelf.items.contains {$0.id==copied.id})
    let restored=CargoStore(directory:home)
    precondition(restored.canUndoRemove)
    restored.undoRemove()
    precondition(restored.items==previous)
    shelf.undoRemove()
    precondition(shelf.items==previous)
    print("PASS cargo persistent undo, manual ordering, protected references, edits, safe batch rename and name collisions")
    var all=Set(shelf.items.map(\.id))
    shelf.export(all,as:.organized,to:target)
    shelf.export(all,as:.zip,to:target)
    shelf.export([url.id,note.id],as:.markdown,to:target)
    shelf.export([image.id],as:.png,to:target)
    shelf.export([image.id],as:.jpeg,to:target)
    shelf.export([image.id],as:.pdf,to:target)
    try await idle()
    let archive=try Data(contentsOf:target.appendingPathComponent("暂存资料.zip"))
    precondition(archive.prefix(2)==Data("PK".utf8))
    let groups=try names(target.appendingPathComponent("已整理资料"))
    precondition(Set(groups)==["文件","网页","文件夹","图片","文字"])
    let md=try String(contentsOf:target.appendingPathComponent("资料清单.md"),encoding:.utf8)
    precondition(md.contains("Revised") && md.contains("https://example.invalid/help"))
    for f in ["PNG 图片/图片.png","JPEG 图片/图片.jpg"] {
        let output=CGImageSourceCreateWithURL(target.appendingPathComponent(f) as CFURL,nil)!
        let pixels=CGImageSourceCreateImageAtIndex(output,0,nil)
        precondition(pixels?.width==31 && pixels?.height==19)
    }
    let extra=source.appendingPathComponent("second.png")
    try picture(27,18).write(to:extra)
    shelf.add([extra,target.appendingPathComponent("合并资料.pdf")])
    try await idle()
    precondition(shelf.items.prefix(2).map(\.kind)==[.image,.pdf])
    shelf.export([shelf.items[0].id,shelf.items[1].id,image.id],as:.pdf,to:target)
    try await idle()
    let combined=CGPDFDocument(target.appendingPathComponent("合并资料 (2).pdf") as CFURL)
    precondition(combined?.numberOfPages==3,shelf.message)
    precondition(combined?.page(at:1)?.getBoxRect(.mediaBox).size==CGSize(width:27,height:18))
    precondition(combined?.page(at:2)?.getBoxRect(.mediaBox).size==CGSize(width:31,height:19))
    let set:Set<UUID>=[shelf.items[0].id,image.id]
    shelf.export(set,as:.horizontal,to:target)
    shelf.export(set,as:.vertical,to:target)
    let many=target.appendingPathComponent("合并资料 (2).pdf")
    let large=source.appendingPathComponent("large.png")
    try picture(3200,120).write(to:large)
    shelf.add([many,large,file])
    try await idle()
    let later=shelf.items[2]
    precondition(later.name=="test.md")
    shelf.export([shelf.items[0].id],as:.split,to:target)
    shelf.export([shelf.items[1].id],as:.smaller,to:target)
    shelf.checkDuplicates()
    try await idle()
    precondition(shelf.duplicateIDs==[copied.id],shelf.message)
    for (path,w,h) in [("横向拼接.png",58,19),("纵向拼接.png",31,37),("缩小图片/large.png",1600,60)] {
        let output=CGImageSourceCreateWithURL(target.appendingPathComponent(path) as CFURL,nil)!
        let result=CGImageSourceCreateImageAtIndex(output,0,nil)
        precondition(result?.width==w && result?.height==h)
    }
    let split=target.appendingPathComponent("拆分页")
    let pages=try names(split)
    precondition(pages.count==3)
    for name in pages {
        precondition(CGPDFDocument(split.appendingPathComponent(name) as CFURL)?.numberOfPages==1)
    }
    let imageBrief=try CargoBrief.prepare([shelf.items[1],url],root:shelf.root)
    let imageSource=CGImageSourceCreateWithData(imageBrief.parts[0].image! as CFData,nil)!
    let reduced=CGImageSourceCreateImageAtIndex(imageSource,0,nil)!
    precondition(reduced.width==2048 && imageBrief.imageCount==1 && imageBrief.parts[1].body==url.text)
    let blocked=try CargoBrief.prepare([folder,shelf.items[0]],root:shelf.root)
    precondition(blocked.blocked && blocked.parts[0].body.isEmpty && blocked.parts[1].body.isEmpty)
    print("PASS resized Codex attachment, URL text only, blocked directory and image-only PDF")
    let sample=source.appendingPathComponent("ocr.png")
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1100,pixelsHigh:220,bitsPerSample:8,
        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
    NSColor.white.setFill()
    NSRect(x:0,y:0,width:1100,height:220).fill()
    "WELCOME HOME".draw(at:NSPoint(x:56,y:54),withAttributes:[.font:NSFont.systemFont(ofSize:89,weight:.semibold),.foregroundColor:NSColor.black])
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using:.png,properties:[:])!.write(to:sample)
    shelf.add([sample])
    try await idle()
    shelf.export([shelf.items[0].id],as:.ocr,to:target)
    try await idle()
    let result=try String(contentsOf:target.appendingPathComponent("图片文字.txt"),encoding:.utf8)
    precondition(result.uppercased().contains("WELCOME"))
    print("PASS local Vision OCR on rendered sample")
    print("PASS cargo PDF split, horizontal and vertical stitch, 1600 px resize, content-based duplicates")
    let before=try names(target)
    shelf.export([image.id,url.id],as:.pdf,to:target)
    try await idle()
    let after=try names(target)
    precondition(before==after && shelf.message.hasPrefix("导出失败"))
    print("PASS cargo organized export, ZIP, Markdown, PNG/JPEG, mixed image/PDF page order, failed export cleanup")
    let parent=source.appendingPathComponent("NotAllowed")
    try fm.createDirectory(at:parent,withIntermediateDirectories:true)
    try fm.createSymbolicLink(at:parent.appendingPathComponent("alias"),withDestinationURL:file)
    all=Set(shelf.items.map(\.id))
    shelf.add([parent,home,source.appendingPathComponent("missing")])
    try await idle()
    precondition(Set(shelf.items.map(\.id))==all)
    shelf.retentionDays=1
    let future=Date().addingTimeInterval(2*86400)
    shelf.cleanExpired(now:future)
    precondition(Set(shelf.items.map(\.id))==[first.id,folder.id,copied.id])
    let reload=CargoStore(directory:home)
    precondition(reload.items==shelf.items && reload.retentionDays==1)
    shelf.undoRemove()
    precondition(Set(shelf.items.map(\.id))==all)
    let untouched=try Data(contentsOf:file)
    precondition(untouched==original)
    print("PASS cargo rejects unsafe folder transfers, opt-in expiry protects tasks, groups, pins and originals")
    let bytesOnDisk=try String(contentsOf:shelf.root.appendingPathComponent("index.json"),encoding:.utf8)
    precondition(!bytesOnDisk.contains(source.lastPathComponent) && !bytesOnDisk.contains("temporary=1"))
    let brokenFile=other.root.appendingPathComponent("index.json")
    let brokenBytes=Data("invalid".utf8)
    try brokenBytes.write(to:brokenFile)
    let broken=CargoStore(directory:dir.appendingPathComponent("RoundTrip"))
    precondition(!broken.acceptsDeposits && !broken.accept(paste))
    broken.add([file])
    let persisted=try Data(contentsOf:brokenFile)
    precondition(persisted==brokenBytes && !broken.busy)
    print("PASS cargo no stored source path, scrubbed image source URL, malformed manifest preserved")
}
