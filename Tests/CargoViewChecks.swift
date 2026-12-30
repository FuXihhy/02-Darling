import SwiftUI
import AppKit

private final class CargoTestDrag:NSObject, NSDraggingInfo {
    var draggingDestinationWindow:NSWindow?
    var draggingSourceOperationMask:NSDragOperation = [.copy,.move]
    var draggingLocation:CGPoint = .zero
    var draggedImageLocation:CGPoint = .zero
    var draggedImage:NSImage? {nil}
    let draggingPasteboard:NSPasteboard
    var draggingSource:Any?
    var draggingSequenceNumber=1
    var draggingFormation:NSDraggingFormation = .none
    var animatesToDestination=false
    var numberOfValidItemsForDrop=0
    var springLoadingHighlight:NSSpringLoadingHighlight = .none
    init(_ board:CargoBoard,_ paper:NSPasteboard,_ point:CGPoint,inside:Bool=false) {
        draggingDestinationWindow=board.window
        draggingPasteboard=paper
        draggingLocation=board.convert(point,to:nil)
        draggingSource=inside ? board:nil
        super.init()
    }
    func slideDraggedImage(to screenPoint:CGPoint) {}
    func enumerateDraggingItems(options:NSDraggingItemEnumerationOptions,for view:NSView?,classes:[AnyClass],
        searchOptions:[NSPasteboard.ReadingOptionKey:Any],using block:(NSDraggingItem,Int,UnsafeMutablePointer<ObjCBool>)->Void) {}
    func resetSpringLoading(){}
}

/// The views receive private pasteboards, never the user's general clipboard.
/// All captures are off-screen, with synthetic material.
@MainActor func checkCargoView(_ dir:URL) async throws {
    let fm=FileManager.default
    try fm.createDirectory(at:dir,withIntermediateDirectories:true)
    let data=dir.appendingPathComponent("samples-"+UUID().uuidString)
    try fm.createDirectory(at:data,withIntermediateDirectories:true)
    defer {try? fm.removeItem(at:data)}
    let store=CargoStore(directory:data)
    let paper=NSPasteboard.withUniqueName()
    defer {paper.releaseGlobally()}
    var todo=[UUID](),handoff=[UUID]()
    func locate(_ view:NSView)->CargoBoard? {
        if let board=view as? CargoBoard {return board}
        for child in view.subviews {
            if let board=locate(child) {return board}
        }
        return nil
    }
    let win=NSPanel(contentRect:CGRect(x:-2100,y:0,width:408,height:364),
                    styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    win.isReleasedWhenClosed=false;win.isOpaque=false;win.alphaValue=0;win.ignoresMouseEvents=true
    win.backgroundColor = .clear
    defer {win.orderOut(nil);win.contentView=nil}
    func wait() async throws {
        for _ in 0..<500 where store.busy { try await Task.sleep(for:.milliseconds(12)) }
        precondition(!store.busy)
        try await Task.sleep(for:.milliseconds(110))
    }
    func draw(_ file:String) throws {
        guard let v=win.contentView else {preconditionFailure()}
        v.layoutSubtreeIfNeeded()
        guard let bitmap=v.bitmapImageRepForCachingDisplay(in:v.bounds) else {preconditionFailure()}
        v.cacheDisplay(in:v.bounds,to:bitmap)
        try bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(file+".png"))
    }
    func open(_ compact:Bool,_ size:CGSize,_ dark:Bool=false,_ focus:[UUID]=[]) async throws ->CargoBoard {
        let actions=CargoActions(openFull:{},togglePin:{},isPinned:false,makeTodo:{todo=$0},
                                handoff:{handoff=$0},close:{},spotlight:focus)
        let view=CargoView(store:store,compact:compact,actions:actions)
            .background(compact ? Color.clear:(dark ? Color(white:0.11):Color.white))
        let host=NSHostingView(rootView:view)
        host.sizingOptions=[]
        win.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
        win.contentView=host;win.setContentSize(size)
        win.orderBack(nil);host.layoutSubtreeIfNeeded()
        try await wait()
        guard let board=locate(host) else {preconditionFailure("Drop destination missing")}
        precondition(board.frame.width>size.width*0.8 && board.frame.height>size.height*0.5)
        precondition(board.registeredDraggedTypes.contains(.fileURL))
        return board
    }
    let small=CGSize(width:408,height:364)
    let full=CGSize(width:754,height:618)
    let mini=try await open(true,small)
    try draw("cargo-empty")
    let items=["最后一页要补上实验误差和参考文献。","https://example.org/course","请核对第 3 张图的坐标轴。"]
    for sample in items {
        paper.clearContents()
        paper.setString(sample,forType:.string)
        let incoming=CargoTestDrag(mini,paper,.init(x:20,y:20))
        precondition(mini.draggingEntered(incoming) == .copy)
        precondition(mini.performDragOperation(incoming))
        try await wait()
    }
    let folder=data.appendingPathComponent("设计参考",isDirectory:true)
    try fm.createDirectory(at:folder,withIntermediateDirectories:true)
    let shot=data.appendingPathComponent("樱色海岸.png")
    let art=NSImage(size:CGSize(width:240,height:160),flipped:true) {_ in
        NSColor(red:0.98,green:0.85,blue:0.80,alpha:1).setFill()
        CGRect(x:0,y:0,width:240,height:160).fill()
        NSColor(red:1,green:0.95,blue:0.91,alpha:1).setFill()
        NSBezierPath(ovalIn:CGRect(x:124,y:26,width:54,height:54)).fill()
        for i in 0...2 {
            NSColor(red:0.88-CGFloat(i)*0.14,green:0.5-CGFloat(i)*0.09,blue:0.5,alpha:1).setFill()
            NSBezierPath(ovalIn:CGRect(x:i%2==0 ? -120:24,y:70+i*24,width:420,height:180)).fill()
        }
        return true
    }
    let render=NSBitmapImageRep(data:art.tiffRepresentation!)!
    try render.representation(using:.png,properties:[:])!.write(to:shot)
    let doc=data.appendingPathComponent("第 2 章.pdf")
    let label=NSTextField(labelWithString:"CHAPTER 02\n\n   Orbital Research\n\n   01   Introduction\n   02   Observation\n   03   Appendix")
    label.frame=CGRect(x:0,y:0,width:175,height:230)
    try label.dataWithPDF(inside:label.bounds).write(to:doc)
    paper.clearContents()
    paper.writeObjects([shot,folder,doc].map{$0 as NSURL})
    let files=CargoTestDrag(mini,paper,.init(x:37,y:44))
    precondition(mini.draggingEntered(files) == .copy && mini.performDragOperation(files))
    try await wait()
    precondition(store.items.count==6 && mini.frames.count==6)
    precondition(mini.rows.contains{$0.kind == .link})
    func send(_ board:CargoBoard,_ type:NSEvent.EventType,_ point:CGPoint,_ modifiers:NSEvent.ModifierFlags=[]) {
        let event=NSEvent.mouseEvent(with:type,location:board.convert(point,to:nil),modifierFlags:modifiers,
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,
            context:nil,eventNumber:7,clickCount:1,pressure:1)!
        switch type {
        case .leftMouseDown:board.mouseDown(with:event)
        case .leftMouseDragged:board.mouseDragged(with:event)
        case .leftMouseUp:board.mouseUp(with:event)
        default:break
        }
    }
    func click(_ board:CargoBoard,_ i:Int,_ flags:NSEvent.ModifierFlags=[]) {
        let f=board.frames[i],point=CGPoint(x:f.midX,y:f.midY)
        send(board,.leftMouseDown,point,flags);send(board,.leftMouseUp,point,flags)
    }
    click(mini,0);click(mini,1,.command)
    precondition(mini.chosen.count==2)
    click(mini,3,.shift)
    precondition(mini.chosen==Set(store.items[1...3].map(\.id)))
    let second=mini.frames[1]
    let p=CGPoint(x:second.midX,y:second.midY)
    send(mini,.leftMouseDown,CGPoint(x:2,y:2))
    send(mini,.leftMouseDragged,p)
    precondition(mini.marquee != nil && mini.chosen==Set(store.items.prefix(2).map(\.id)))
    try draw("cargo-marquee")
    send(mini,.leftMouseUp,p)
    precondition(mini.marquee==nil)
    let outbound=mini.dragWriters()
    precondition(outbound.count==2 && outbound.allSatisfy{$0.types.contains(.fileURL)})
    let passed=String(decoding:outbound[0].data(forType:CargoBoard.idsType)!,as:UTF8.self)
    precondition(passed==store.items.prefix(2).map{$0.id.uuidString}.joined(separator:","))
    mini.action?(.todo);mini.action?(.codex)
    precondition(todo==store.items.prefix(2).map(\.id) && handoff==todo)
    store.message=""
    let smallBoard=try await open(true,small)
    click(smallBoard,1)
    try await wait();try draw("cargo-mini")
    let active=[store.items[0].id,store.items[2].id]
    let big=try await open(false,full,false,active)
    precondition(big.chosen==Set(active))
    try await wait();try draw("cargo-full")
    let dark=try await open(false,CGSize(width:670,height:525),true)
    click(dark,0)
    try await wait();try draw("cargo-dark")
    let tiny=try await open(true,CGSize(width:360,height:310),true)
    click(tiny,1);click(tiny,2,.command)
    try await wait();try draw("cargo-small")
    paper.clearContents()
    let original=store.items.map(\.id)
    let moving=Array(original[1...2])
    precondition(paper.writeObjects(tiny.dragWriters()))
    let drag=CargoTestDrag(tiny,paper,.init(x:3,y:25),inside:true)
    precondition(tiny.draggingEntered(drag) == .move && tiny.indicator != nil)
    precondition(tiny.performDragOperation(drag))
    precondition(store.items.map(\.id) == moving+original.filter{!moving.contains($0)})
    try await wait()
    tiny.configure(store.items,compact:false,list:true,selected:[])
    precondition(tiny.columns==1 && tiny.frames.count==store.items.count)
    precondition(tiny.frames[0].maxY<tiny.frames[1].minY)
    print("PASS mini and workbench, repeated private drops over empty and filled areas, marquee, Cmd/Shift, native multi-drag and reorder, task and handoff order, spotlight, list, dark/minimum sizes")
}
