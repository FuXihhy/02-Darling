import Foundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics
import Vision
import PDFKit
import CryptoKit

extension CargoDisk {
    /// First group regular files by length. Stream only the possible matches,
    /// verifying exact contents before offering to select a duplicate.
    static func duplicates(_ items:[CargoItem],root:URL) -> (matches:Set<UUID>,skipped:Int) {
        var sizes=[Int:[CargoItem]]()
        var skipped=0
        for item in items {
            let file=item.file(in:root)
            guard item.kind != .folder,
                  let values=try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
                  values.isRegularFile==true, values.isSymbolicLink != true,
                  let size=values.fileSize else {skipped+=1;continue}
            sizes[size,default:[]].append(item)
        }
        var result=Set<UUID>()
        for group in sizes.values where group.count>1 {
            var first=[SHA256Digest:URL]()
            for item in group {
                let file=item.file(in:root)
                do {
                    let handle=try FileHandle(forReadingFrom:file)
                    defer {try? handle.close()}
                    var hash=SHA256()
                    while let data=try autoreleasepool(invoking:{try handle.read(upToCount:1_048_576)}),!data.isEmpty {
                        hash.update(data:data)
                    }
                    let key=hash.finalize()
                    if let original=first[key],fm.contentsEqual(atPath:original.path,andPath:file.path) {
                        result.insert(item.id)
                    } else {first[key]=file}
                } catch {skipped+=1}
            }
        }
        return (result,skipped)
    }

    private static func unique(_ name:String,in directory:URL) -> URL {
        var path=directory.appendingPathComponent(name)
        let ext=path.pathExtension
        let stem=path.deletingPathExtension().lastPathComponent
        var n=2
        while fm.fileExists(atPath:path.path) {
            let suffix=ext.isEmpty ? "" : "."+ext
            path=directory.appendingPathComponent("\(stem) (\(n))"+suffix)
            n+=1
        }
        return path
    }

    /// Only expose the finished result in Finder. Errors at any point leave
    /// existing files intact and remove the temporary export, including ZIPs.
    static func export(_ items:[CargoItem], format:CargoExport,to directory:URL,root:URL) throws -> URL {
        let scope=directory.startAccessingSecurityScopedResource()
        defer {if scope {directory.stopAccessingSecurityScopedResource()}}
        guard directory.isFileURL, !items.isEmpty else {throw CargoIssue("未选择资料或目录")}
        let destination=directory.resolvingSymlinksInPath().standardizedFileURL.path
        let base=root.resolvingSymlinksInPath().standardizedFileURL.path
        guard destination != base, !destination.hasPrefix(base+"/") else {
            throw CargoIssue("请选择暂存舱之外的导出位置")
        }
        let stage=directory.appendingPathComponent(".02-"+UUID().uuidString,isDirectory:true)
        try prepare(stage)
        defer {try? fm.removeItem(at:stage)}
        for item in items {try validate(item.file(in:root),excluding:stage)}
        let result:URL
        switch format {
        case .copies,.organized,.zip:
            let batch=stage.appendingPathComponent(format == .organized ? "已整理资料":"暂存资料",isDirectory:true)
            try prepare(batch)
            for item in items {
                var target=batch
                if format == .organized {
                    let folder:String
                    switch item.kind {
                    case .image:folder="图片"
                    case .pdf:folder="PDF"
                    case .text:folder="文字"
                    case .link:folder="网页"
                    case .file:folder="文件"
                    case .folder:folder="文件夹"
                    }
                    target=batch.appendingPathComponent(folder,isDirectory:true)
                    try prepare(target)
                }
                try fm.copyItem(at:item.file(in:root),to:unique(item.name,in:target))
            }
            if format == .zip {
                result=stage.appendingPathComponent("暂存资料.zip")
                let archiver=Process()
                archiver.executableURL=URL(fileURLWithPath:"/usr/bin/ditto")
                archiver.arguments=["-c","-k","--norsrc","--noextattr",batch.path,result.path]
                archiver.standardOutput=FileHandle.nullDevice
                archiver.standardError=FileHandle.nullDevice
                try archiver.run()
                archiver.waitUntilExit()
                guard archiver.terminationStatus==0 else {throw CargoIssue("压缩失败，请检查磁盘空间")}
            } else {
                result=batch
            }
        case .pdf:
            result=stage.appendingPathComponent("合并资料.pdf")
            try merge(items,root:root,to:result)
        case .split:
            result=stage.appendingPathComponent("拆分页",isDirectory:true)
            try prepare(result)
            for item in items {
                let source=item.file(in:root)
                guard item.kind == .pdf,let doc=PDFDocument(url:source),!doc.isLocked,doc.allowsCopying,doc.pageCount>0 else {
                    throw CargoIssue("请检查 PDF 是否能读取和复制")
                }
                let stem=source.deletingPathExtension().lastPathComponent
                for i in 0..<doc.pageCount {
                    try autoreleasepool {
                        guard let page=doc.page(at:i)?.copy() as? PDFPage else {throw CargoIssue("页面读取失败")}
                        let part=PDFDocument()
                        part.insert(page,at:0)
                        let file=unique(stem+String(format:"-%03d.pdf",i+1),in:result)
                        guard part.write(to:file) else {throw CargoIssue("页面导出失败")}
                    }
                }
            }
        case .horizontal,.vertical:
            let across=format == .horizontal
            result=stage.appendingPathComponent(across ? "横向拼接.png":"纵向拼接.png")
            try stitch(items,root:root,across:across,to:result)
        case .png,.jpeg,.smaller:
            let png=format != .jpeg
            let title=format == .smaller ? "缩小图片" : (png ? "PNG 图片":"JPEG 图片")
            result=stage.appendingPathComponent(title,isDirectory:true)
            try prepare(result)
            for item in items {
                try autoreleasepool {
                    let input=item.file(in:root)
                    let image=try loadImage(item,root:root,maxSize:format == .smaller ? 1600:nil)
                    let name=input.deletingPathExtension().lastPathComponent+(png ? ".png":".jpg")
                    let file=unique(name,in:result)
                    try writeImage(image,to:file,png:png)
                }
            }
        case .ocr:
            var sections=[String]()
            for item in items {
                let body=try autoreleasepool { () throws -> String in
                    let image=try loadImage(item,root:root)
                    let request=VNRecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    request.recognitionLanguages=["zh-Hans","en-US"]
                    try VNImageRequestHandler(cgImage:image,options:[:]).perform([request])
                    return request.results?.compactMap {$0.topCandidates(1).first?.string}.joined(separator:"\n") ?? ""
                }
                sections.append(item.name+"\n"+(body.isEmpty ? "未识别到文字" : body))
            }
            result=stage.appendingPathComponent("图片文字.txt")
            try sections.joined(separator:"\n\n").write(to:result,atomically:true,encoding:.utf8)
        case .markdown:
            result=stage.appendingPathComponent("资料清单.md")
            let body=items.enumerated().map {index,item in
                var block="## \(index+1). \(item.name)"
                if let text=item.text {block += "\n\n"+text}
                return block
            }.joined(separator:"\n\n")
            try body.write(to:result,atomically:true,encoding:.utf8)
        }
        let final=unique(result.lastPathComponent,in:directory)
        try fm.moveItem(at:result,to:final)
        return final
    }

    private static func writeImage(_ image:CGImage,to file:URL,png:Bool) throws {
        guard let encoder=CGImageDestinationCreateWithURL(file as CFURL,(png ? UTType.png:UTType.jpeg).identifier as CFString,1,nil) else {
            throw CargoIssue("无法生成图片")
        }
        let config:[CFString:Any]=[kCGImageDestinationLossyCompressionQuality:0.90,
                                   kCGImageDestinationBackgroundColor:CGColor(gray:1,alpha:1)]
        CGImageDestinationAddImage(encoder,image,config as CFDictionary)
        guard CGImageDestinationFinalize(encoder) else {throw CargoIssue("图片转换失败")}
    }

    private static func imageSource(_ item:CargoItem,root:URL) throws -> (source:CGImageSource,w:Int,h:Int) {
        let url=item.file(in:root)
        guard item.kind == .image,let source=CGImageSourceCreateWithURL(url as CFURL,nil),
              let metadata=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w=metadata[kCGImagePropertyPixelWidth] as? Int,
              let h=metadata[kCGImagePropertyPixelHeight] as? Int,
              w>0,h>0 else {throw CargoIssue("请选择可读取的图片")}
        guard max(w,h)<=32768 && w*h<=80_000_000 else {throw CargoIssue("图片尺寸过大，请先缩小后重试")}
        let orientation=metadata[kCGImagePropertyOrientation] as? Int ?? 1
        return (5...8).contains(orientation) ? (source,h,w) : (source,w,h)
    }

    /// Decode oriented pixels without importing file location or camera tags
    /// into a re-encoded output. Avoid implicitly reducing an enormous image.
    private static func loadImage(_ item:CargoItem,root:URL,maxSize:Int?=nil) throws -> CGImage {
        let (source,w,h)=try imageSource(item,root:root)
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
                                     kCGImageSourceCreateThumbnailWithTransform:true,
                                     kCGImageSourceThumbnailMaxPixelSize:min(maxSize ?? Int.max,max(w,h))]
        guard let image=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else {
            throw CargoIssue("无法解码图片")
        }
        return image
    }

    /// Read dimensions before allocating the output. Never retain the full
    /// collection of bitmaps and keep distinct source pixel densities intact.
    private static func stitch(_ items:[CargoItem],root:URL,across:Bool,to file:URL) throws {
        var width=0,height=0
        for item in items {
            try autoreleasepool {
                let (_,w,h)=try imageSource(item,root:root)
                width=across ? width+w : max(width,w)
                height=across ? max(height,h) : height+h
                guard max(width,height)<=32768,width*height<=40_000_000 else {
                    throw CargoIssue("拼图过大，请减少图片或先缩小")
                }
            }
        }
        guard let g=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else {throw CargoIssue("拼图画布过大，请先缩小")}
        var offset=0
        for item in items {
            try autoreleasepool {
                let image=try loadImage(item,root:root)
                let x=across ? offset : (width-image.width)/2
                let y=across ? (height-image.height)/2 : height-offset-image.height
                g.draw(image,in:CGRect(x:x,y:y,width:image.width,height:image.height))
                offset += across ? image.width:image.height
            }
        }
        guard let out=g.makeImage() else {throw CargoIssue("未能生成拼图")}
        try writeImage(out,to:file,png:true)
    }

    /// Draw PDF pages as vectors in their own crop boxes. The per-image
    /// autorelease pool avoids retaining a whole batch of decoded pixels.
    private static func merge(_ items:[CargoItem],root:URL,to file:URL) throws {
        guard let context=CGContext(file as CFURL,mediaBox:nil,nil) else {throw CargoIssue("无法写入 PDF")}
        var count=0
        func beginPage(_ size:CGSize) throws -> CGRect {
            guard size.width>0,size.height>0 else {throw CargoIssue("页面尺寸无效")}
            var box=CGRect(origin:.zero,size:size)
            let data=Data(bytes:&box,count:MemoryLayout<CGRect>.size)
            context.beginPDFPage([kCGPDFContextMediaBox:data] as CFDictionary)
            count+=1
            return box
        }
        for item in items {
            try autoreleasepool {
                switch item.kind {
                case .image:
                    let image=try loadImage(item,root:root)
                    let bounds=try beginPage(CGSize(width:image.width,height:image.height))
                    context.draw(image,in:bounds)
                    context.endPDFPage()
                case .pdf:
                    guard let doc=CGPDFDocument(item.file(in:root) as CFURL),
                          doc.isUnlocked,doc.allowsCopying,doc.numberOfPages>0 else {
                        throw CargoIssue("PDF 无法读取或不允许复制")
                    }
                    for i in 1...doc.numberOfPages {
                        guard let page=doc.page(at:i) else {throw CargoIssue("无法读取 PDF 页面")}
                        var size=page.getBoxRect(.cropBox).size
                        if page.rotationAngle % 180 != 0 {size=CGSize(width:size.height,height:size.width)}
                        let bounds=try beginPage(size)
                        context.saveGState()
                        context.concatenate(page.getDrawingTransform(.cropBox,rect:bounds,rotate:0,preserveAspectRatio:true))
                        context.drawPDFPage(page)
                        context.restoreGState()
                        context.endPDFPage()
                    }
                default: throw CargoIssue("仅支持合并图片和 PDF")
                }
            }
        }
        context.closePDF()
        guard let actual=CGPDFDocument(file as CFURL),actual.numberOfPages==count else {
            throw CargoIssue("PDF 写入失败，请检查可用空间")
        }
    }
}
