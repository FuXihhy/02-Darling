import AppKit
import ImageIO

@MainActor final class CargoThumbnails {
    private var inflight=Set<UUID>()
    private let cache=NSCache<NSUUID,NSImage>()
    private let queue=OperationQueue()
    init(){queue.maxConcurrentOperationCount=2;queue.qualityOfService = .utility;cache.countLimit=160}

    func thumbnail(_ item:CargoItem,url:URL,changed:@escaping ()->Void)->NSImage? {
        guard item.kind == .image || item.kind == .pdf || item.kind == .file else {return nil}
        let id=item.id
        if let ready=cache.object(forKey:id as NSUUID){return ready}
        if item.kind == .file {
            let icon=NSWorkspace.shared.icon(forFile:url.path)
            cache.setObject(icon,forKey:id as NSUUID)
            return icon
        }
        guard inflight.insert(id).inserted else {return nil}
        queue.addOperation { [weak self] in
            let image=Self.sample(url,pdf:item.kind == .pdf)
            DispatchQueue.main.async {
                guard let self else {return}
                let icon=image.map{NSImage(cgImage:$0,size:.zero)} ?? NSWorkspace.shared.icon(forFile:url.path)
                self.inflight.remove(id)
                self.cache.setObject(icon,forKey:id as NSUUID)
                changed()
            }
        }
        return nil
    }
    nonisolated private static func sample(_ source:URL,pdf:Bool)->CGImage? {
        if pdf {
            guard let page=CGPDFDocument(source as CFURL)?.page(at:1) else {return nil}
            let rect=page.getBoxRect(.cropBox)
            guard !rect.isEmpty,rect.width.isFinite,rect.height.isFinite else {return nil}
            let s=240/max(rect.width,rect.height)
            var w=Int((rect.width*s).rounded()),h=Int((rect.height*s).rounded())
            if page.rotationAngle % 180 != 0 {swap(&w,&h)}
            guard let context=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                                       space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
            let canvas=CGRect(x:0,y:0,width:w,height:h)
            context.setFillColor(gray:1,alpha:1);context.fill(canvas)
            context.concatenate(page.getDrawingTransform(.cropBox,rect:canvas,rotate:0,preserveAspectRatio:true))
            context.drawPDFPage(page)
            return context.makeImage()
        }
        let opts:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
                                 kCGImageSourceThumbnailMaxPixelSize:300,kCGImageSourceCreateThumbnailWithTransform:true]
        guard let src=CGImageSourceCreateWithURL(source as CFURL,nil) else {return nil}
        return CGImageSourceCreateThumbnailAtIndex(src,0,opts as CFDictionary)
    }
}

@MainActor enum CargoCard {
    static var dark:Bool {NSAppearance.currentDrawing().bestMatch(from:[.darkAqua,.aqua]) == .darkAqua}
    static var rose:NSColor {dark ? NSColor(red:1,green:0.48,blue:0.54,alpha:1):NSColor(red:0.78,green:0.21,blue:0.30,alpha:1)}

    static func paint(_ item:CargoItem,in rect:CGRect,preview:NSImage?,list:Bool,compact:Bool,selected:Bool){
        let trim=rect.insetBy(dx:0.7,dy:0.7)
        let radius:CGFloat=list ? 9:12
        let card=NSBezierPath(roundedRect:trim,xRadius:radius,yRadius:radius)
        (dark ? NSColor(white:0.19,alpha:1):NSColor.white).setFill();card.fill()
        if selected {rose.withAlphaComponent(0.095).setFill();card.fill()}
        (selected ? rose:NSColor.labelColor.withAlphaComponent(0.095)).setStroke()
        card.lineWidth=selected ? 1.55:0.8;card.stroke()
        let iconBox:CGRect
        if list {iconBox=CGRect(x:rect.minX+8,y:rect.minY+6,width:35,height:35)}
        else {
            iconBox=CGRect(x:rect.minX+7,y:rect.minY+7,width:rect.width-14,height:rect.height-(compact ? 34:40))
        }
        let name = item.kind == .link || item.kind == .text ? (item.name as NSString).deletingPathExtension:item.name
        let note=item.group.isEmpty ? label(item.kind):item.group
        if list {
            text(name,in:CGRect(x:iconBox.maxX+12,y:rect.midY-9,width:max(1,rect.width-210),height:18),
                 size:13,weight:.medium,align:.left)
            text(note,in:CGRect(x:rect.maxX-145,y:rect.midY-8,width:90,height:17),
                 size:11,color:.secondaryLabelColor,align:.right)
        } else {
            text(name,in:CGRect(x:rect.minX+6,y:iconBox.maxY+(compact ? 5:7),width:rect.width-12,height:18),
                 size:compact ? 11:12,weight:.medium)
        }
        let radius2:CGFloat=list ? 6:7
        let mask=NSBezierPath(roundedRect:iconBox,xRadius:radius2,yRadius:radius2)
        NSGraphicsContext.saveGraphicsState()
        mask.addClip()
        if let preview,preview.size.width>0,preview.size.height>0 {
            let scale=min(iconBox.width/preview.size.width,iconBox.height/preview.size.height)
            let w=round(preview.size.width*scale),h=round(preview.size.height*scale)
            preview.draw(in:CGRect(x:round(iconBox.midX-w*0.5),y:round(iconBox.midY-h*0.5),width:w,height:h),
                         from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        } else if item.kind == .text, !list {
            let tone=dark ? NSColor(red:0.84,green:0.85,blue:0.8,alpha:1):NSColor(red:0.35,green:0.33,blue:0.30,alpha:1)
            NSColor.systemOrange.withAlphaComponent(0.07).setFill();mask.fill()
            let sample=String((item.text ?? "").prefix(120))
            let para=NSMutableParagraphStyle();para.lineBreakMode = .byWordWrapping
            (sample as NSString).draw(with:iconBox.insetBy(dx:7,dy:6),options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine],
                                     attributes:[.font:NSFont.systemFont(ofSize:compact ? 10:11),.foregroundColor:tone,.paragraphStyle:para])
        } else {
            let (icon,color):(String,NSColor)
            switch item.kind {
            case .folder:(icon,color)=("folder.fill",.systemBlue)
            case .file:(icon,color)=("doc.fill",.secondaryLabelColor)
            case .link:(icon,color)=("globe.asia.australia.fill",.systemTeal)
            case .text:(icon,color)=("text.alignleft",.systemOrange)
            case .pdf:(icon,color)=("doc.richtext.fill",rose)
            case .image:(icon,color)=("photo",.systemGreen)
            }
            color.withAlphaComponent(0.065).setFill();mask.fill()
            symbol(icon,at:CGPoint(x:iconBox.midX,y:iconBox.midY),side:list ? 21:compact ? 31:41,color:color)
        }
        NSGraphicsContext.restoreGraphicsState()
        if item.kind == .pdf && !list {
            let chip=CGRect(x:iconBox.minX+2,y:iconBox.maxY-16,width:27,height:14)
            NSColor(red:0.79,green:0.20,blue:0.25,alpha:1).setFill()
            NSBezierPath(roundedRect:chip,xRadius:4,yRadius:4).fill()
            text("PDF",in:chip.offsetBy(dx:0,dy:1),size:9,weight:.bold,color:.white)
        }
        if selected || item.pinned {
            let center=CGPoint(x:rect.maxX-14,y:list ? rect.midY:rect.minY+14)
            let disk=NSBezierPath(ovalIn:CGRect(x:center.x-9,y:center.y-9,width:18,height:18))
            let color=NSColor(red:0.78,green:0.2,blue:0.29,alpha:1)
            if selected {color.setFill()} else {NSColor(white:1,alpha:0.93).setFill()}
            disk.fill()
            NSColor.white.setStroke();disk.lineWidth=1;disk.stroke()
            symbol(selected ? "checkmark":"pin.fill",at:center,side:11,color:selected ? .white:color)
        }
    }
    private static func text(_ string:String,in box:CGRect,size:CGFloat,weight:NSFont.Weight = .regular,
                             color:NSColor = .labelColor,align:NSTextAlignment = .center) {
        let para=NSMutableParagraphStyle();para.alignment=align;para.lineBreakMode = .byTruncatingMiddle
        (string as NSString).draw(in:box,withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:weight),
                                                       .foregroundColor:color,.paragraphStyle:para])
    }
    private static func symbol(_ name:String,at center:CGPoint,side:CGFloat,color:NSColor) {
        guard let image=NSImage(systemSymbolName:name,accessibilityDescription:nil)?
            .withSymbolConfiguration(.init(pointSize:side,weight:.medium).applying(.init(paletteColors:[color]))) else {return}
        let scale=side/max(image.size.width,image.size.height)
        let w=image.size.width*scale,h=image.size.height*scale
        image.draw(in:CGRect(x:center.x-w*0.5,y:center.y-h*0.5,width:w,height:h),from:.zero,operation:.sourceOver,
                   fraction:1,respectFlipped:true,hints:nil)
    }
    static func label(_ kind:CargoKind)->String {
        switch kind {case .image:"图片";case .pdf:"PDF";case .folder:"文件夹";case .file:"文档";case .link:"链接";case .text:"文字"}
    }
}
