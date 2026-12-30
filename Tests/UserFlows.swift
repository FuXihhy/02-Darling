import SwiftUI
import AppKit
@MainActor func runChecks() throws {
    NSApp.appearance=NSAppearance(named:.aqua)
    NSApp.finishLaunching()
    let fm=FileManager.default
    let root=fm.temporaryDirectory.appendingPathComponent("02-Flow-"+UUID().uuidString,isDirectory:true)
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    defer {try? fm.removeItem(at:root);UserDefaults.standard.removePersistentDomain(forName:"local.darling.test."+root.lastPathComponent)}
    // Deliver events to this process only, with a throwaway data directory.
    // The coordinates below are in AppKit points from the content top left.
    let app=DarlingApp(directory:root,isolated:true)
    app.pet.visible=false
    app.connect()
    app.configureEditMenu()
    let win=app.buildWindow()
    win.setContentSize(.init(width:850,height:565))
    win.alphaValue=0
    win.ignoresMouseEvents=true
    win.setFrameOrigin(.init(x:-5000,y:-5000))
    win.orderFrontRegardless()
    defer {win.close()}
    func wait(_ t:Double=0.3){RunLoop.main.run(until:.init(timeIntervalSinceNow:t))}
    func waitForSheet(_ open:Bool) {
        let limit=Date(timeIntervalSinceNow:1.5)
        while (win.attachedSheet != nil) != open && Date()<limit {wait(0.02)}
        wait(0.16)
    }
    let output=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/journey")
    func capture(_ view:NSView,_ name:String) throws {
        wait()
        view.layoutSubtreeIfNeeded()
        let bmp=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:bmp)
        if name == "editor", let context=NSGraphicsContext(bitmapImageRep:bmp) {
            let cg=context.cgContext
            cg.setBlendMode(.destinationOver)
            cg.setFillColor(NSColor(white:0.97,alpha:1).cgColor)
            cg.fill(view.bounds)
        }
        try bmp.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name+".png"))
    }
    func click(_ window:NSWindow, _ x:Double,_ y:Double,count:Int=1) {
        let v=window.contentView!
        let local=CGPoint(x:x,y:v.isFlipped ? y:v.bounds.height-y)
        let pt=v.convert(local,to:nil)
        let t=ProcessInfo.processInfo.systemUptime
        func event(_ type:NSEvent.EventType)->NSEvent {
            localClickEvent(type, in: window, at: pt, time: t, count: count, queued: type == .leftMouseUp)
        }
        NSApp.postEvent(event(.leftMouseUp),atStart:true)
        window.sendEvent(event(.leftMouseDown))
        while let e=NSApp.nextEvent(matching:.leftMouseUp,until:Date(timeIntervalSinceNow:0.03),inMode:.default,dequeue:true) {
            if e.windowNumber == window.windowNumber {window.sendEvent(e)}
        }
        wait(0.09)
    }
    win.makeKey()
    wait()
    let calendar=PlannerDates.calendar
    func date(_ year:Int,_ month:Int,_ day:Int)->Date {calendar.date(from:.init(year:year,month:month,day:day))!}
    func check(_ ok:Bool,_ label:String)throws {
        guard ok else {throw NSError(domain: "DarlingFlow", code: 1, userInfo: [NSLocalizedDescriptionKey: label])}
        print("PASS",label)
    }
    func chosen(_ d:Date)->Bool {calendar.isDate(app.planner.selectedDay,inSameDayAs:d)}
    // Exercise the actual two-column gallery, including a rapid handoff and
    // two different stop buttons. The desktop preview is a separate process.
    func exerciseGallery(left: Double, right: Double, first: Double, pitch: Double) throws {
        for (i,expected) in Routine.gallery.enumerated() {
            click(win, i.isMultiple(of: 2) ? left : right, first + Double(i/2) * pitch)
            try check(app.pet.now == expected && !app.pet.playlist,"gallery → "+expected.rawValue)
        }
    }
    win.setContentSize(.init(width:942,height:618))
    try capture(win.contentView!,"gallery")
    try exerciseGallery(left:635, right:812, first:120, pitch:40.6)
    win.setContentSize(.init(width:850,height:565))
    try capture(win.contentView!,"gallery-min")
    try check(win.contentView!.bounds.size == CGSize(width:850,height:565),"gallery fits minimum window")
    try exerciseGallery(left:577, right:728, first:117, pitch:34.75)
    click(win,728,221)
    let firstRun=app.pet.start
    click(win,728,221)
    try check(app.pet.now == .run && app.pet.start>firstRun,"restart running while already running")
    click(win,577,256)
    try check(app.pet.now == .sleepy,"interrupt run with sleepy")
    click(win,625,430)
    try check(app.pet.now == nil,"stop current action")
    app.pet.play(.sleepy,at:ProcessInfo.processInfo.systemUptime-9)
    click(win,728,221)
    try check(app.pet.now?.isWake == true,"click running during deep sleep starts wake first")
    app.pet.tick(app.pet.start+app.pet.now!.duration+0.02)
    try check(app.pet.now == .run,"running starts after wake")
    click(win,625,430)
    try check(app.pet.now == nil,"stop after wake")
    wait(0.3)
    win.contentView?.layoutSubtreeIfNeeded()
    click(win,653,117)
    click(win,810,221)
    click(win,810,395)
    click(win,803,83)
    try check(app.pet.showFavorites && app.pet.favorites == [.sweet,.run,.butterfly],"filter three favourites across first and last rows")
    click(win,548,199)
    try check(app.pet.playlist && app.pet.now == .sweet,"play filtered gallery")
    app.pet.tick(app.pet.start+Routine.sweet.duration+0.01)
    try check(app.pet.now == .run && app.pet.playlist,"advance to the second favourite")
    app.pet.tick(app.pet.start+Routine.run.duration+0.01)
    try check(app.pet.now == .butterfly && app.pet.playlist,"advance to the last new favourite")
    click(win,550,199)
    try check(!app.pet.playlist && app.pet.now == nil,"end playlist")
    click(win,803,83)
    try check(!app.pet.showFavorites,"back to full gallery")
    click(win,72,360)
    try check(app.nav.tab == .cargo,"sidebar → DropSpace")
    click(win,72,230)
    try check(app.nav.tab == .tasks,"sidebar → todo list")
    wait(0.2)
    try capture(win.contentView!,"section-tasks")
    let board=app.hub.todo
    click(win,323,76)
    try check(board.section == .agenda,"todo list → calendar agenda")
    click(win,439,76)
    try check(board.section == .wishes,"todo list → wish list")
    try capture(win.contentView!,"section-wishes")
    click(win,355,130)
    guard let wishField=win.firstResponder as? NSTextView else {throw NSError(domain:"Wish capture focus",code:3)}
    wishField.insertText("小面",replacementRange: wishField.selectedRange())
    wait(0.16)
    try check(board.wishes.draft=="小面","wish capture accepts Chinese characters")
    click(win,794,130)
    wait(0.2)
    try check(board.wishes.items.first?.title=="小面" && app.planner.entries.isEmpty && board.items.isEmpty,"wish saved without a due date, reminder or task")
    click(win,350,194)
    wait(0.2)
    try capture(win.contentView!,"section-edit")
    try check(board.wishes.editing==board.wishes.items.first?.id,"wish title opens notes inline")
    guard let noteEditor=win.firstResponder as? NSTextView else {throw NSError(domain:"Wish note focus",code:4)}
    noteEditor.insertText("巷子口的那家",replacementRange: noteEditor.selectedRange())
    wait(0.2)
    click(win,229,76)
    wait(0.2)
    try check(board.section == .tasks && board.wishes.items.first?.note=="巷子口的那家","switching tab saves inline notes")
    click(win,72,317)
    try check(app.nav.tab == .notes,"sidebar → notes")
    click(win,72,274)
    try check(app.nav.tab == .planner,"sidebar → calendar")
    app.planner.selectedDay=date(2054,12,22)
    wait()
    try capture(win.contentView!,"month")
    func openAndCancelNewEntry(x:Double, y:Double, expectedDay:Date, existing:Int, label:String) throws {
        click(win,x,y)
        waitForSheet(true)
        try check(win.attachedSheet != nil,label)
        let adding=win.attachedSheet!
        adding.alphaValue=0
        adding.ignoresMouseEvents=true
        adding.makeKey()
        click(adding,509,adding.contentView!.bounds.height-37)
        waitForSheet(false)
        try check(win.attachedSheet == nil && chosen(expectedDay) && app.planner.entries.count == existing,
                  "cancel addition keeps day and entries")
    }
    try openAndCancelNewEntry(x:705,y:390,expectedDay:date(2054,12,22),existing:0,label:"empty agenda → add")
    click(win,368,302)
    try check(chosen(date(2054,12,17)) && !app.planner.weekExpanded,"click near corner of December 17 cell")
    click(win,440,470)
    try check(chosen(date(2055,1,1)),"adjacent year cell → Jan 1")
    click(win,444,78)
    try check(chosen(.now),"today")
    app.planner.selectedDay=date(2054,12,22)
    wait()
    click(win,384,328)
    click(win,384,328,count:2)
    waitForSheet(true)
    try check(win.attachedSheet != nil,"double click → editor")
    let sheet=win.attachedSheet!
    sheet.alphaValue=0
    sheet.ignoresMouseEvents=true
    sheet.makeKey()
    func typeText(_ value:String,in window:NSWindow) throws {
        guard let editor=window.firstResponder as? NSTextView else {throw NSError(domain:"Flow field focus",code:2)}
        editor.selectAll(nil)
        editor.insertText(value,replacementRange:editor.selectedRange())
        wait(0.1)
    }
    try typeText("整理本周笔记",in:sheet)
    click(sheet,175,309)
    click(sheet,387,152)
    try typeText("1429",in:sheet)
    click(sheet,444,152)
    wait(0.18)
    click(sheet,430,202)
    wait(0.16)
    click(sheet,430,174)
    wait(0.18)
    try check((sheet.firstResponder as? NSTextView)?.string == "14:30","typed 14:29 → wheel +1 min → focused keyboard view at 14:30")
    click(sheet,437,305)
    click(sheet,86,449)
    try capture(sheet.contentView!,"editor")
    click(sheet,563,sheet.contentView!.bounds.height-37)
    waitForSheet(false)
    try capture(win.contentView!,"created")
    try check(win.attachedSheet == nil && app.planner.entries.count == 1,"save one new entry")
    let saved=app.planner.entries.first!
    try check(saved.title == "整理本周笔记" && chosen(date(2054,12,24)) && calendar.isDate(saved.date,inSameDayAs:app.planner.selectedDay) && PlannerDates.time(saved.date) == "14:30" && saved.offsets.contains(5),"saved title, December 24, 14:30 and reminder")
    try openAndCancelNewEntry(x:705,y:522,expectedDay:date(2054,12,24),existing:1,label:"occupied agenda → add")
    func openEntry() throws -> NSWindow {
        click(win,671,180)
        wait(0.4)
        try check(win.attachedSheet != nil, "agenda title opens event")
        let editor=win.attachedSheet!
        editor.alphaValue=0
        editor.ignoresMouseEvents=true
        editor.makeKey()
        return editor
    }
    let cancelled=try openEntry()
    click(cancelled,215,309)
    click(cancelled,563,152)
    click(cancelled,509,cancelled.contentView!.bounds.height-37)
    waitForSheet(false)
    try check(win.attachedSheet == nil && chosen(date(2054,12,24)) && app.planner.event(saved.id)?.date == saved.date,"cancel edit keeps original day and time")
    let changed=try openEntry()
    click(changed,215,309)
    click(changed,563,152)
    click(changed,565,changed.contentView!.bounds.height-37)
    waitForSheet(false)
    app.planner.flush()
    let reloaded=PlannerStore(directory:root)
    let next=saved.date.addingTimeInterval(24*60*60+15*60)
    try check(win.attachedSheet == nil && chosen(date(2054,12,25)) && reloaded.entries.count == 1 && reloaded.event(saved.id)?.date == next,"move to Dec 25 +15 min, persist, reload")
    click(win,607,167)
    try check(app.planner.event(saved.id)?.isDone(next) == true,"mark done from agenda")
    click(win,607,167)
    try check(app.planner.event(saved.id)?.isDone(next) == false,"restore from agenda")
    click(win,756,39)
    try check(app.planner.calendarMode == 1 && chosen(date(2054,12,25)),"week keeps selected day")
    click(win,335,175)
    try check(chosen(date(2054,12,22)),"choose Tuesday on week strip")
    click(win,795,39)
    try check(app.planner.calendarMode == 2 && chosen(date(2054,12,22)),"day keeps selected day")
    click(win,605,164)
    try check(chosen(date(2054,12,25)),"choose Friday in day view")
    try capture(win.contentView!,"day")
    click(win,715,39)
    try check(app.planner.calendarMode == 0 && chosen(date(2054,12,25)),"back to month keeps selection")
    click(win,774,80)
    try check(app.planner.weekExpanded,"explicitly expand selected week")
    click(win,774,80)
    try check(!app.planner.weekExpanded,"collapse selected week")
    // Dec 2054 has the Jan 1 cell on row 5. Its location in the January
    // grid is Jan 29. A double click must still create on the first.
    click(win,440,470)
    click(win,440,470,count:2)
    waitForSheet(true)
    try check(chosen(date(2055,1,1)) && win.attachedSheet != nil,"double click into adjacent month stays on January 1")
    let adjacent=win.attachedSheet!
    adjacent.alphaValue=0
    adjacent.ignoresMouseEvents=true
    adjacent.makeKey()
    try typeText("新年计划",in:adjacent)
    click(adjacent,563,adjacent.contentView!.bounds.height-37)
    waitForSheet(false)
    try check(win.attachedSheet == nil && app.planner.onDay(date(2055,1,1)).first?.title == "新年计划","saved January 1, not January 29")
}
