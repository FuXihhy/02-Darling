import AppKit
import SwiftUI

private final class SimulatedDrop:NSObject,NSDraggingInfo {
    var draggingDestinationWindow:NSWindow?
    var draggingSourceOperationMask:NSDragOperation { .copy }
    var draggingLocation = NSPoint(x:10,y:10)
    var draggedImageLocation:NSPoint { .zero }
    var draggedImage:NSImage? {nil}
    let draggingPasteboard:NSPasteboard
    var draggingSource:Any? {nil}
    var draggingSequenceNumber:Int {33}
    var draggingFormation:NSDraggingFormation = .none
    var animatesToDestination=false
    var numberOfValidItemsForDrop=1
    var springLoadingHighlight:NSSpringLoadingHighlight { .none }
    init(_ pb:NSPasteboard) {draggingPasteboard=pb}
    func resetSpringLoading() {}
    func slideDraggedImage(to screenPoint:NSPoint) {}
    func enumerateDraggingItems(options enumOpts:NSDraggingItemEnumerationOptions = [],for view:NSView?,classes classArray:[AnyClass],searchOptions:[NSPasteboard.ReadingOptionKey:Any] = [:],using block:(NSDraggingItem,Int,UnsafeMutablePointer<ObjCBool>)->Void) {}
}

private actor ThreadSignal {
    var id:String?
    func record(_ job:String){id=job}
}

@MainActor func runChecks() throws {
    NSApp.finishLaunching()
    let fm=FileManager.default
    let root=fm.temporaryDirectory.appendingPathComponent("shelf-fixture-"+UUID().uuidString,isDirectory:true)
    let out=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/drop-qa")
    let domain="local.darling.test."+root.lastPathComponent
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    defer {try? fm.removeItem(at:root);UserDefaults.standard.removePersistentDomain(forName:domain)}
    var pending=true
    var failure:Error?
    Task { @MainActor in
        defer {pending=false}
        do {
            try await checkPinch(root.appendingPathComponent("pinch-"+UUID().uuidString))
            try await integrated(root,out:out)
            try await checkCargoStore(root.appendingPathComponent("storage"))
            for (folder,test) in [("views",checkCargoView),("tasks",checkTodo),("agenda",checkAgenda),("wishes",checkWishes)] {
                let dir=root.appendingPathComponent(folder)
                try fm.createDirectory(at:dir,withIntermediateDirectories:true)
                try await test(dir)
                for url in try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil) where url.pathExtension=="png" {
                    try Data(contentsOf:url).write(to:out.appendingPathComponent(url.lastPathComponent),options:.atomic)
                }
            }
        } catch {failure=error}
    }
    let deadline=Date(timeIntervalSinceNow:120)
    while pending && Date()<deadline {RunLoop.main.run(until:Date(timeIntervalSinceNow:0.01))}
    precondition(!pending,"DropSpace tests exceeded time limit")
    if let failure {throw failure}
}

@MainActor private func integrated(_ dir:URL,out:URL) async throws {
    let app=DarlingApp(directory:dir,isolated:true)
    app.pet.visible=false;app.pet.hideFullScreen=false;app.connect();app.configureEditMenu()
    let panel=app.panel!,view=panel.surface,hub=app.hub,shelf=hub.store
    panel.alphaValue=0;app.pet.visible=true;panel.sync()
    defer {hub.stop();hub.transfer.window?.close();app.mainWindow?.close();panel.orderOut(nil);app.jobs.stop()}
    func ready(_ condition:()->Bool) async throws {
        for _ in 0..<500 {
            if condition(){return}
            try await Task.sleep(for:.milliseconds(12))
        }
        preconditionFailure("Timeout")
    }
    func picture(_ w:NSWindow,_ name:String) async throws {
        try await Task.sleep(for:.milliseconds(220))
        let v=w.contentView!
        v.layoutSubtreeIfNeeded()
        guard let bmp=v.bitmapImageRepForCachingDisplay(in:v.bounds) else {preconditionFailure()}
        v.cacheDisplay(in:v.bounds,to:bmp)
        try bmp.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name+".png"))
    }
    let height=app.pet.height
    view.magnification(0.04,phase:.began,option:false)
    view.magnification(0.03,phase:.changed,option:false)
    view.magnification(0,phase:.cancelled,option:false)
    precondition(hub.window==nil && app.pet.height==height)
    view.magnification(0.06,phase:.began,option:false)
    view.magnification(0.07,phase:.changed,option:false)
    let drawer=hub.window!
    precondition(drawer.isVisible && drawer.level == .normal && drawer.frame.size == CGSize(width:408,height:364))
    drawer.collapseGesture(-0.05,phase:.began)
    precondition(drawer.isVisible)
    drawer.collapseGesture(-0.12,phase:.changed)
    drawer.collapseGesture(0,phase:.ended)
    precondition(!drawer.isVisible)
    view.magnification(0.15,phase:.changed,option:false)
    view.magnification(0,phase:.ended,option:false)
    precondition(!drawer.isVisible && height==app.pet.height)
    view.magnification(0.18,phase:.began,option:true)
    view.magnification(0,phase:.ended,option:true)
    precondition(app.pet.height>height && !drawer.isVisible)
    app.pet.height=height
    hub.magnifyOpens=false
    view.magnification(-0.16,phase:.began,option:false)
    view.magnification(0,phase:.ended,option:false)
    precondition(app.pet.height<height)
    hub.magnifyOpens=true
    let area=CGRect(x:-1440,y:50,width:1440,height:852)
    for edge in [PeekEdge.left,.right,.top,.bottom] {
        let box=edge.frame(center:CGPoint(x:area.midX,y:area.midY),height:height,in:area)
        let frame=CargoHub.frame(for:box,in:area,avoiding:[],size:drawer.frame.size)
        precondition(area.contains(frame) && !box.intersects(frame))
    }
    print("PASS pet magnification threshold, cancellation, once per gesture, option resize, original mode, edge fit")
    let pb=NSPasteboard.withUniqueName()
    defer {pb.releaseGlobally()}
    pb.setString("核对第三张图的坐标轴",forType:.string)
    let drag=SimulatedDrop(pb)
    precondition(view.draggingEntered(drag) == .copy && view.performDragOperation(drag))
    try await ready{!shelf.busy}
    precondition(app.applicationShouldTerminate(NSApp) == .terminateNow)
    let first=shelf.items[0]
    precondition(first.kind == .text && first.text=="核对第三张图的坐标轴")
    hub.open();hub.pinned=true
    precondition(drawer.level == .floating)
    func board(_ v:NSView)->CargoBoard? {
        if let b=v as? CargoBoard {return b}
        for child in v.subviews {if let b=board(child){return b}}
        return nil
    }
    try await ready{board(drawer.contentView!) != nil}
    let target=board(drawer.contentView!)!
    for sample in ["https://example.org/draft","- 补齐图注\n- 整理参考资料"] {
        pb.clearContents();pb.setString(sample,forType:.string)
        drag.draggingDestinationWindow=drawer
        precondition(target.draggingEntered(drag) == .copy && target.performDragOperation(drag))
        try await ready{!shelf.busy}
    }
    precondition(shelf.items.count==3 && shelf.items.contains{$0.kind == .link})
    try await picture(drawer,"small-hold")
    let ids=shelf.items.map(\.id)
    hub.actions(compact:true).makeTodo(ids)
    let tasks=hub.todo
    precondition(tasks.draftCargo==ids && app.nav.tab == .tasks)
    tasks.draft="校对本周的读书笔记"
    let task=tasks.addDraft()!
    precondition(hub.todo.protectedIDs.isSuperset(of:ids))
    shelf.remove([first.id])
    precondition(shelf.items.count==3)
    let note=app.planner.newNote()
    app.planner.selectedNote=nil
    tasks.onNote?(note)
    precondition(app.nav.tab == .notes && app.planner.selectedNote==note)
    let date=Date().addingTimeInterval(7200)
    tasks.onCalendar?(date)
    precondition(app.nav.tab == .planner && app.planner.selectedDay==date)
    tasks.onCargo?(ids)
    precondition(app.nav.tab == .cargo && app.nav.cargoSpotlight==ids)
    try await picture(app.mainWindow!,"workbench-cargo")
    let lines=CargoHub.taskLines("- 补充正文\n\n1. 调整公式\n☐ 整理图片\n- [ ] 校对")
    precondition(lines==["补充正文","调整公式","整理图片","校对"])
    tasks.importLines(lines)
    app.show(.tasks)
    try await picture(app.mainWindow!,"workbench-todo")
    app.pet.presenting=true
    precondition(!drawer.isVisible)
    hub.open();precondition(!drawer.isVisible)
    app.pet.presenting=false
    print("PASS simulated pet drop, two direct drops in open panel, shared shelf, pinning, presentation, tasks, references, text extraction")
    let selected=shelf.items.filter{$0.id==first.id}
    let title="检查图注是否准确"
    tasks.onHandoff?([first.id],title,task)
    let transfer=hub.transfer
    try await ready{!transfer.working}
    precondition(transfer.text==title && transfer.brief?.parts.count==1 && !transfer.canSubmit)
    try await picture(transfer.window!,"handoff")
    transfer.text="修改过的任务"
    transfer.window?.close()
    tasks.onHandoff?([first.id],title,task)
    try await ready{!transfer.working}
    precondition(transfer.text=="修改过的任务")
    let brief=try CargoBrief.prepare(selected,root:shelf.root)
    let prompt=brief.prompt(title)
    precondition(prompt.contains(title) && prompt.contains(first.text!) && !prompt.contains("example.org"))
    precondition(CargoBrief.sensitive("https://test.invalid/path?token=sample") && !CargoBrief.sensitive(title))
    let folder=try CargoBrief.export(selected,root:shelf.root,task:title,directory:dir)
    let contents=try String(contentsOf:folder.appendingPathComponent("任务说明.md"),encoding:.utf8)
    precondition(!contents.contains(dir.path) && contents.contains(title) && !contents.contains("example.org"))
    let tool=dir.appendingPathComponent("codex")
    let program = #"""
    #!/bin/sh
    set -eu
    case "$*" in *--ephemeral*|*检查图注*|*核对第三*) exit 2 ;; esac
    case "$*" in *"exec"*"--sandbox read-only"*"--json"*"--disable shell_tool"*) ;; *) exit 3 ;; esac
    input=$(cat)
    case "$input" in *检查图注*核对第三*) ;; *) exit 4 ;; esac
    echo '{"type":"thread.started","thread_id":"00000000-0000-4000-8000-000000000033"}'
    echo '{"type":"item.completed","item":{"type":"agent_message","text":"已核对"}}'
    echo '{"type":"turn.completed"}'
    """#
    try program.write(to:tool,atomically:true,encoding:.utf8)
    try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:tool.path)
    let signal=ThreadSignal()
    let reply=try await brief.send(task:title,tool:tool,project:nil){ id in Task {await signal.record(id)}}
    try await Task.sleep(for:.milliseconds(50))
    let id=await signal.id
    precondition(reply=="已核对" && id=="00000000-0000-4000-8000-000000000033")
    transfer.didStart?(task,id!)
    precondition(tasks.item(task)?.jobID==id && !tasks.item(task)!.completed)
    print("PASS immutable selected-only preview, retained draft, task bundle, private stdin, fake CLI thread and no automatic task completion")
    shelf.addText("第一份");shelf.addText("第二份")
    precondition(shelf.busy)
    await shelf.finishPendingWork()
    precondition(!shelf.busy && shelf.items.prefix(2).compactMap(\.text) == ["第二份","第一份"])
    print("PASS reverse pinch over small panel and pending file queue drained in order before exit")
}
