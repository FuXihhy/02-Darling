import AppKit
import SwiftUI

@MainActor struct CargoBoardHost:NSViewRepresentable {
    let store:CargoStore
    let items:[CargoItem]
    let compact:Bool
    let list:Bool
    @Binding var selection:Set<UUID>
    @Binding var highlight:Bool
    @Binding var focus:UUID?
    let action:(CargoIntent)->Void
    let imported:()->Void

    func makeNSView(context:Context)->CargoScroll { CargoScroll(frame:.zero) }
    func updateNSView(_ scroll:CargoScroll,context:Context) {
        let board=scroll.board
        board.store=store
        board.action=action
        board.didPick={if selection != $0 {selection=$0}}
        board.didEnter={if highlight != $0 {highlight=$0}}
        board.imported=imported
        board.configure(items,compact:compact,list:list,selected:selection)
        if let id=focus {
            DispatchQueue.main.async {
                if focus == id {board.reveal(id);focus=nil}
            }
        }
    }
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:CargoScroll,context:Context)->CGSize? {
        guard let w=proposal.width,let h=proposal.height,w.isFinite,h.isFinite else {return nil}
        return CGSize(width:max(0,w),height:max(0,h))
    }
}

@MainActor final class CargoScroll:NSScrollView {
    let board=CargoBoard(frame:.zero)
    override init(frame frameRect:NSRect) {
        super.init(frame:frameRect)
        drawsBackground=false
        hasVerticalScroller=true
        hasHorizontalScroller=false
        autohidesScrollers=true
        verticalScrollElasticity = .allowed
        documentView=board
    }
    required init?(coder:NSCoder){nil}
    override func layout(){super.layout();board.resizeToViewport()}
}

/// A flipped document view gives mouse tracking and drag destination callbacks the
/// same coordinate space even while the user scrolls a long tray during selection.
@MainActor final class CargoBoard:NSView,NSDraggingSource {
    static let idsType=NSPasteboard.PasteboardType("local.darling.cargo-ids")
    weak var store:CargoStore?
    var didPick:((Set<UUID>)->Void)?
    var didEnter:((Bool)->Void)?
    var imported:(()->Void)?
    var action:((CargoIntent)->Void)?
    private(set) var compact=false
    private(set) var list=false
    private(set) var rows=[CargoItem]()
    private(set) var chosen=Set<UUID>()
    private(set) var frames=[CGRect]()
    private(set) var columns=1
    private(set) var marquee:CGRect?
    private(set) var indicator:CGRect?
    private var lead:UUID?
    private var anchor:UUID?
    private var start:CGPoint?
    private var pressed:UUID?
    private var base=Set<UUID>()
    private var menuMonitor:Any?
    private var insertion:Int?
    private var viewport=CGSize.zero
    private var cache=CargoThumbnails()
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {false}
    override var acceptsFirstResponder:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override init(frame frameRect:NSRect) {
        super.init(frame:frameRect)
        registerForDraggedTypes(CargoStore.acceptedTypes+[Self.idsType])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("暂存资料，拖入或按 Command V 粘贴，拖动空白处框选")
        setAccessibilityIdentifier("darling.cargo.board")
    }
    required init?(coder:NSCoder){nil}
    override func viewWillMove(toWindow newWindow:NSWindow?) {
        if let menuMonitor {NSEvent.removeMonitor(menuMonitor);self.menuMonitor=nil}
        super.viewWillMove(toWindow:newWindow)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil,menuMonitor == nil else {return}
        menuMonitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            let consumed=MainActor.assumeIsolated {self?.handleKey(event) == true}
            return consumed ? nil:event
        }
    }
    func configure(_ items:[CargoItem],compact:Bool,list:Bool,selected:Set<UUID>) {
        let idsChanged=rows.map(\.id) != items.map(\.id)
        let rebuild=self.compact != compact || self.list != list || idsChanged
        let changed=rebuild || rows != items || chosen != selected
        rows=items; self.compact=compact; self.list=list
        chosen=selected.intersection(items.map(\.id))
        if rebuild {
            viewport = .zero
            resizeToViewport()
            if let anchor,!rows.contains(where:{$0.id == anchor}) { self.anchor=nil }
            if let lead,!chosen.contains(lead) { self.lead=nil }
        }
        if changed {needsDisplay=true}
    }
    func resizeToViewport(){
        guard let clip=superview as? NSClipView,clip.bounds.width>0,clip.bounds.height>0,viewport != clip.bounds.size else {return}
        viewport=clip.bounds.size
        let gap:CGFloat=list ? 6:compact ? 9:13
        let pad:CGFloat=compact ? 11:15
        let unit:CGFloat=compact ? 76:114
        columns=list ? 1:max(1,Int((viewport.width-2*pad+gap)/(unit+gap)))
        let w=floor((viewport.width-2*pad+gap)/CGFloat(columns))-gap
        let h:CGFloat=list ? 47:compact ? 90:120
        let startX=round((viewport.width-(w+gap)*CGFloat(columns)+gap)/2)
        frames=rows.indices.map {i in
            CGRect(x:startX+CGFloat(i%columns)*(w+gap),y:pad+CGFloat(i/columns)*(h+gap),width:max(1,w),height:h)
        }
        let size=CGSize(width:viewport.width,height:max(viewport.height,(frames.last?.maxY ?? 0)+pad))
        if frame.size != size {setFrameSize(size)}
        removeAllToolTips()
        for rect in frames {addToolTip(rect,owner:self,userData:nil)}
        needsDisplay=true
    }
    func view(_ view:NSView,stringForToolTip tag:NSView.ToolTipTag,point:CGPoint,userData:UnsafeMutableRawPointer?)->String {
        guard let index=index(at:point) else {return ""}
        let item=rows[index]
        let parts=[item.name,item.group,item.kind == .link ? item.text ?? "":""]
        return parts.filter{!$0.isEmpty}.joined(separator:"\n")
    }
    func reveal(_ id:UUID) {
        resizeToViewport()
        guard let i=rows.firstIndex(where:{$0.id==id}),frames.indices.contains(i) else {return}
        scrollToVisible(frames[i].insetBy(dx:-4,dy:-5))
        lead=id;anchor=id
    }
    func index(at point:CGPoint)->Int? { frames.firstIndex{$0.contains(point)} }
    private func pick(_ values:Set<UUID>) {
        guard chosen != values else {return}
        chosen=values;didPick?(values);needsDisplay=true
        setAccessibilityValue("共 \(rows.count) 件，已选 \(values.count) 件")
    }
    private func range(to index:Int)->Set<UUID> {
        let from=anchor.flatMap{a in rows.firstIndex{$0.id==a}} ?? index
        return Set(rows[min(from,index)...max(from,index)].map(\.id))
    }
    func begin(at p:CGPoint, flags:NSEvent.ModifierFlags) {
        start=p;marquee=nil;pressed=nil
        base=flags.intersection([.command,.shift]).isEmpty ? []:chosen
        if let i=index(at:p) {
            let id=rows[i].id
            pressed=id
            if flags.contains(.shift) {
                let span=range(to:i)
                pick(flags.contains(.command) ? chosen.union(span):span)
            } else {
                anchor=id
                if flags.contains(.command) { pick(chosen.symmetricDifference([id])) }
                else if !chosen.contains(id) {pick([id])}
            }
            lead=id
        } else {pick(base);anchor=nil;lead=nil}
    }
    override func mouseDown(with event:NSEvent) {
        window?.makeFirstResponder(self)
        begin(at:convert(event.locationInWindow,from:nil),flags:event.modifierFlags)
        if event.clickCount==2,let id=pressed {
            pick([id]);start=nil;pressed=nil;action?(.open)
        }
    }
    func sweep(to end:CGPoint){
        guard let start,pressed==nil else {return}
        let rect=CGRect(x:min(start.x,end.x),y:min(start.y,end.y),width:abs(start.x-end.x),height:abs(start.y-end.y))
        marquee=rect
        let boxes=frames.indices.filter{frames[$0].intersects(rect)}
        pick(base.union(boxes.map{rows[$0].id}))
        needsDisplay=true
    }
    override func mouseDragged(with event:NSEvent){
        guard let origin=start else {return}
        let p=convert(event.locationInWindow,from:nil)
        guard hypot(p.x-origin.x,p.y-origin.y)>3 || marquee != nil else {return}
        if let pressed {
            guard chosen.contains(pressed) else {return}
            start=nil;self.pressed=nil
            startDrag(with:event,at:p)
        } else {
            autoscroll(with:event)
            sweep(to:convert(event.locationInWindow,from:nil))
        }
    }
    override func mouseUp(with event:NSEvent){
        if let id=pressed,event.modifierFlags.intersection([.command,.shift]).isEmpty {pick([id])}
        pressed=nil;start=nil;marquee=nil;needsDisplay=true
    }
    override func menu(for event:NSEvent)->NSMenu? {
        let menu=NSMenu()
        func option(_ intent:CargoIntent,_ name:String?=nil){
            let item=menu.addItem(withTitle:name ?? intent.rawValue,action:#selector(handleMenu(_:)),keyEquivalent:"")
            item.target=self;item.representedObject=intent
        }
        if let i=index(at:convert(event.locationInWindow,from:nil)) {
            let id=rows[i].id
            if !chosen.contains(id) {pick([id])}
            if chosen.count==1 {
                option(.preview);option(.open);if rows[i].kind == .text {option(.edit)}
            }
            option(.copy);option(.rename)
            option(.pin,rows.filter{chosen.contains($0.id)}.allSatisfy(\.pinned) ? "取消固定":nil)
            option(.group)
            menu.addItem(.separator()); option(.todo);option(.codex)
            menu.addItem(.separator());option(.remove)
        } else {
            option(.paste);option(.choose);option(.selectAll)
            if store?.canUndoRemove == true {option(.undo)}
        }
        return menu
    }
    @objc private func handleMenu(_ sender:NSMenuItem){
        if let intent=sender.representedObject as? CargoIntent {action?(intent)}
    }
    private func handleKey(_ event:NSEvent)->Bool {
        guard let window, window === event.window, window.isKeyWindow,
              !isHiddenOrHasHiddenAncestor, !visibleRect.isEmpty,
              window.attachedSheet == nil, !(window.firstResponder is NSTextView) else {return false}
        let flags=event.modifierFlags.intersection([.command,.option,.control,.shift])
        let key=event.keyCode
        if flags == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "v": if !event.isARepeat {action?(.paste)}
            case "a": pick(Set(rows.map(\.id)))
            case "c" where !chosen.isEmpty:action?(.copy)
            case "z" where store?.canUndoRemove == true: action?(.undo)
            case "o":action?(.choose)
            default:
                if key == 51 && !chosen.isEmpty {action?(.remove)}
                else if key == 126 || key == 125 {moveSelection(up:key==126)}
                else {return false}
            }
            return true
        }
        guard flags.isEmpty || flags == .shift else {return false}
        if key == 53 {action?(.dismiss);return true}
        if !chosen.isEmpty && flags.isEmpty {
            switch key {
            case 49:action?(.preview);return true
            case 36,76:action?(.open);return true
            case 51,117:if !event.isARepeat {action?(.remove)}; return true
            default:break
            }
        }
        guard (123...126).contains(key), !rows.isEmpty else {return false}
        let step=key == 123 ? -1:key == 124 ? 1:key == 126 ? -columns:columns
        let from=lead.flatMap{a in rows.firstIndex{$0.id == a}} ?? rows.firstIndex{chosen.contains($0.id)}
        let index=max(0,min(rows.count-1,from.map{$0+step} ?? 0))
        lead=rows[index].id
        if flags.contains(.shift),anchor != nil { pick(range(to:index)) }
        else {anchor=lead;pick([rows[index].id])}
        if frames.indices.contains(index) {scrollToVisible(frames[index])}
        return true
    }
    private func moveSelection(up:Bool) {
        let selected=rows.indices.filter{chosen.contains(rows[$0].id)}
        guard let first=selected.first,let last=selected.last else {return}
        let insertion=up ? first-1:last+2
        if insertion>=0 && insertion<=rows.count {
            store?.reorder(chosen,before:rows.indices.contains(insertion) ? rows[insertion].id:nil)
        }
    }

    func dragWriters()->[NSPasteboardItem] {
        let selection=rows.filter{chosen.contains($0.id)}
        guard let store,!selection.isEmpty,
              selection.allSatisfy({FileManager.default.fileExists(atPath:store.url($0).path)}) else {return []}
        let writers=store.pasteboardWriters(selection)
        let ids=selection.map{$0.id.uuidString}.joined(separator:",")
        writers.first?.setData(Data(ids.utf8),forType:Self.idsType)
        return writers
    }
    private func startDrag(with event:NSEvent,at point:CGPoint) {
        let writers=dragWriters()
        guard !writers.isEmpty else {store?.message="资料副本无法读取，请确认文件仍在。";return}
        var drag=[NSDraggingItem]()
        for (i,writer) in writers.enumerated(){
            guard let text=writer.string(forType:.fileURL),let path=URL(string:text)?.path else {continue}
            let offset=CGFloat(min(3,i))*3
            let rect=CGRect(x:point.x-22+offset,y:point.y-22+offset,width:44,height:44)
            let item=NSDraggingItem(pasteboardWriter:writer)
            item.setDraggingFrame(rect,contents:NSWorkspace.shared.icon(forFile:path))
            drag.append(item)
        }
        guard !drag.isEmpty else {return}
        let session=beginDraggingSession(with:drag,event:event,source:self)
        session.draggingFormation = .pile
    }
    func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext)->NSDragOperation {
        context == .withinApplication ? [.move,.copy]:.copy
    }
    func draggingSession(_ session:NSDraggingSession,endedAt screenPoint:NSPoint,operation:NSDragOperation){clearDrag()}
    private func internalIDs(_ sender:NSDraggingInfo)->Set<UUID>? {
        guard sender.draggingSource is CargoBoard,
              let data=sender.draggingPasteboard.data(forType:Self.idsType) else {return nil}
        return Set(String(decoding:data,as:UTF8.self).split(separator:",").compactMap{UUID(uuidString:String($0))})
    }
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation {draggingUpdated(sender)}
    override func draggingUpdated(_ sender:NSDraggingInfo)->NSDragOperation {
        if let event=NSApp.currentEvent,event.window === window {autoscroll(with:event)}
        if sender.draggingSource is CargoBoard {
            markInsertion(at:convert(sender.draggingLocation,from:nil))
            return .move
        }
        didEnter?(true)
        return .copy
    }
    func markInsertion(at point:CGPoint) {
        var index=frames.count
        for (i,rect) in frames.enumerated() {
            if point.y<rect.minY || (point.y<=rect.maxY && (list ? point.y<rect.midY:point.x<rect.midX)) {
                index=i;break
            }
        }
        insertion=index
        if let box=frames.indices.contains(index) ? frames[index]:frames.last {
            let end=index == frames.count
            if list {
                indicator=CGRect(x:box.minX,y:end ? box.maxY+2:box.minY-4,width:box.width,height:2)
            } else {
                indicator=CGRect(x:end ? box.maxX+3:box.minX-5,y:box.minY,width:2,height:box.height)
            }
        }
        needsDisplay=true
    }
    private func clearDrag(){
        didEnter?(false);indicator=nil;insertion=nil;needsDisplay=true
    }
    override func draggingExited(_ sender:NSDraggingInfo?) {clearDrag()}
    override func draggingEnded(_ sender:NSDraggingInfo) {clearDrag()}
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
        defer {clearDrag()}
        if let values=internalIDs(sender),let i=insertion {
            let next=rows.dropFirst(i).first{!values.contains($0.id)}?.id
            store?.reorder(values,before:next)
            pick(values);return true
        }
        guard !(sender.draggingSource is CargoBoard) else {return false}
        return receive(sender.draggingPasteboard)
    }
    func receive(_ pasteboard:NSPasteboard)->Bool {
        guard store?.accept(pasteboard) == true else {return false}
        imported?()
        return true
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let store else {return}
        for i in frames.indices where frames[i].intersects(dirtyRect) {
            let item=rows[i]
            let thumb=cache.thumbnail(item,url:store.url(item)) { [weak self] in self?.needsDisplay=true }
            CargoCard.paint(item,in:frames[i],preview:thumb,list:list,compact:compact,selected:chosen.contains(item.id))
        }
        if let rect=marquee {
            let path=NSBezierPath(roundedRect:rect,xRadius:3,yRadius:3)
            CargoCard.rose.withAlphaComponent(0.13).setFill();path.fill()
            CargoCard.rose.setStroke();path.lineWidth=1;path.stroke()
        }
        if let rect=indicator {CargoCard.rose.setFill();rect.fill()}
    }
}
