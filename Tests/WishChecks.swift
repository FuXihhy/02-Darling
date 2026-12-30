import SwiftUI
import AppKit

@MainActor func checkWishes(_ dir: URL) async throws {
    let fm=FileManager.default
    let planner=PlannerStore(directory:dir)
    planner.hidden=true
    let tasks=TodoStore(planner:planner,directory:dir)
    let store=tasks.wishes,cargo=CargoStore(directory:dir)
    let file=dir.appendingPathComponent("wishes-v1.json")
    let now=Date.now
    func day(_ offset:Int, _ hour:Int, _ minute:Int=0) -> Date {
        let cal=PlannerDates.calendar
        let date=cal.date(byAdding:.day,value:offset,to:now)!
        return cal.date(bySettingHour:hour,minute:minute,second:0,of:date)!
    }
    func snapshot(_ name:String,width:CGFloat=730,dark:Bool=false) async throws {
        let height:CGFloat=550
        let host=NSHostingView(rootView:TodoView(store:tasks,cargo:cargo)
            .frame(width:width,height:height)
            .background(dark ? Color(red:0.112,green:0.105,blue:0.126):Color(red:0.998,green:0.994,blue:0.987))
            .environment(\.locale,Locale(identifier:"zh_CN")))
        host.frame=CGRect(x:0,y:0,width:width,height:height)
        let win=NSWindow(contentRect:host.frame,styleMask:.borderless,backing:.buffered,defer:false)
        win.isReleasedWhenClosed=false;win.ignoresMouseEvents=true;win.alphaValue=0
        win.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
        win.contentView=host;win.orderBack(nil)
        defer {win.close()}
        try await Task.sleep(for:.milliseconds(240))
        host.layoutSubtreeIfNeeded()
        precondition(host.fittingSize.width<=width+1)
        let bmp=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
        host.cacheDisplay(in:host.bounds,to:bmp)
        try bmp.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name+".png"))
        if name=="agenda" {
            // Interact with the first all-day event in this test window only.
            let first=planner.entries.first(where: {$0.allDay})!
            let occurrence=first.firstOccurrence()
            var destination:Date?
            tasks.onCalendar={destination=$0}
            func click(_ x:CGFloat,_ y:CGFloat) async throws {
                let point=host.convert(CGPoint(x:x,y:host.isFlipped ? y:height-y),to:nil)
                let t=ProcessInfo.processInfo.systemUptime
                let up=localClickEvent(.leftMouseUp,in:win,at:point,time:t)
                NSApp.postEvent(up,atStart:true)
                win.sendEvent(localClickEvent(.leftMouseDown,in:win,at:point,time:t,queued:false))
                while let event=NSApp.nextEvent(matching:.leftMouseUp,until:Date(timeIntervalSinceNow:0.03),inMode:.default,dequeue:true) {
                    if event.windowNumber==win.windowNumber {win.sendEvent(event)}
                }
                try await Task.sleep(for:.milliseconds(150))
            }
            win.makeKey()
            try await click(46,158)
            precondition(planner.event(first.id)?.isDone(occurrence)==true,"Agenda checkbox")
            try await click(46,158)
            precondition(planner.event(first.id)?.isDone(occurrence)==false,"Agenda restore")
            try await click(168,158)
            precondition(destination==occurrence,"Navigate to the exact calendar day")
            print("PASS rendered agenda controls mark, restore and open the original occurrence")
        }
    }

    tasks.section = .wishes
    store.draft="  \n";store.draftNote="还没决定"
    precondition(store.add()==nil && !fm.fileExists(atPath:file.path))
    store.draft="";store.draftNote=""
    try await snapshot("wishes-empty",width:655)
    store.draft="看一场露天电影"
    let film=store.add()!
    store.mark(film)
    store.draft="试试陶艺";let clay=store.add()!
    store.draft="北海道 ";store.draftNote="去小樽看雪，顺路找一家海边的咖啡店。"
    let trip=store.add()!
    store.draft=" 小面 ";let food=store.add()!
    precondition(store.items[0].title=="小面" && store.items[0].note.isEmpty)
    precondition(store.edit(food,title:"小面",note:"巷子口那家，多加一份豌豆。"))
    precondition(store.matching("豌豆").map(\.id)==[food] && store.matching("小樽").map(\.id)==[trip])
    precondition(planner.entries.isEmpty && tasks.items.isEmpty)
    try await snapshot("wishes")
    store.move(clay,to:food,matching:"")
    precondition(store.items.map(\.id)==[clay,food,trip,film])
    store.mark(clay)
    store.move(clay,to:trip,matching:"")
    precondition(store.items[0].id==clay)
    store.mark(clay);store.remove(trip);store.undoRemoval()
    let read=WishStore(directory:dir)
    precondition(read.items==store.items && read.items[2].id==trip)
    let disk=try String(contentsOf:file,encoding:.utf8)
    precondition(!["date","eventID","deadline","offsets","reminder","jobID"].contains{disk.contains($0)})
    store.showNote=true;store.draft="再看一次海";store.draftNote="带相机"
    try await snapshot("wishes-dark",width:655,dark:true)
    tasks.searchText="小面";tasks.section = .agenda
    precondition(tasks.searchText.isEmpty && tasks.wishQuery=="小面")
    let event=PlannerEntry(title:"设计讨论",date:day(0,14,30),category:2,offsets:[15])
    let earlier=PlannerEntry(title:"取咖啡豆",date:day(-1,11))
    let reminder=PlannerEntry(title:"整理阅读笔记",date:day(1,10),task:true,category:1)
    for entry in [earlier,event,reminder,PlannerEntry(title:"美术馆开放日",date:day(0,9),allDay:true),
                  PlannerEntry(title:"沿河散步",date:day(0,19),category:3,cycle:.week)] {planner.save(entry)}
    tasks.syncCalendar()
    try await snapshot("agenda")
    try await snapshot("agenda-dark",width:655,dark:true)
    tasks.section = .wishes
    precondition(tasks.searchText=="小面" && store.draft=="再看一次海" && store.draftNote=="带相机")
    tasks.create(from:[])
    precondition(tasks.section == .tasks && tasks.items.count==1 && store.items==read.items)
    print("PASS undated wishes, title-only capture, notes, search, reordering, fulfillment, restore, reboot and isolated drafts")
    let bytes=Data("broken".utf8)
    try bytes.write(to:file)
    let broken=WishStore(directory:dir)
    broken.draft="不能覆盖"
    let rejected=broken.add()==nil
    let kept=try Data(contentsOf:file)
    precondition(rejected && kept==bytes && broken.blocked)
    print("PASS corrupt wish archive preserved, independent planner records, light and dark agenda and wish board")
}
