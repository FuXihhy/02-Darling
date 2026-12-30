import SwiftUI
import AppKit

@MainActor func runChecks() throws {
    LoginTests.main()
    try checkCompanionMemory()
    try checkCompanion()
    let fm=FileManager.default
    let root=fm.temporaryDirectory.appendingPathComponent("02-QA-"+UUID().uuidString,isDirectory:true)
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    defer {try? fm.removeItem(at:root);UserDefaults.standard.removePersistentDomain(forName:"local.darling.test."+root.lastPathComponent)}
    let app=DarlingApp(directory:root,isolated:true)
    app.pet.visible=false
    app.pet.hideFullScreen=false
    app.connect()
    app.configureEditMenu()
    precondition(!app.ambient.soundActive && !app.jobs.enabled && app.planner.notes.isEmpty)
    let prefs=UserDefaults(suiteName:"local.darling.test."+root.lastPathComponent)!
    let icon=DarlingApp.menuIcon()
    precondition(icon.isTemplate && icon.size.height<=18 && icon.tiffRepresentation != nil)
    precondition(!app.pet.showMenuBarIcon && app.status == nil)
    app.pet.showMenuBarIcon=true
    guard let tray=app.status else {preconditionFailure("Missing menu item")}
    precondition(tray.button?.image?.isTemplate == true && tray.menu?.delegate === app)
    precondition(tray.menu?.items.contains{$0.title=="召回02"} == true)
    app.pet.showMenuBarIcon=true
    precondition(app.status === tray && PetControls(prefs).showMenuBarIcon)
    app.pet.showMenuBarIcon=false
    precondition(app.status == nil && !PetControls(prefs).showMenuBarIcon)
    print("PASS menu icon absent by default, opt-in, template, one item, menu actions and saved opt-out")
    precondition(app.pet.breathing)
    app.pet.breathing=false
    let off=PetControls(prefs)
    precondition(!off.breathing && off.track && off.pace == .natural)
    app.pet.breathing=true
    precondition(PetControls(prefs).breathing)
    print("PASS idle breathing on by default, saved off, saved on, tracking unaffected")
    prefs.set(["原地跑","鼓脸"],forKey:"favorites")
    let migrated=PetControls(prefs)
    precondition(migrated.favorites == [.run,.pout])
    migrated.favorites.insert(.runLeft)
    precondition(PetControls(prefs).favorites == [.run,.runLeft,.pout])
    prefs.removeObject(forKey:"favorites")
    print("PASS saved run favourite migration and independent left/right choices")
    let menu=app.menu()
    precondition(menu.items.contains{$0.title=="新建桌面便签"})
    precondition(menu.items.contains{$0.title=="找回桌宠并恢复交互"})
    precondition(menu.items.filter{!$0.isSeparatorItem}.count==6 && menu.items.allSatisfy{$0.submenu==nil})
    let win=app.buildWindow()
    precondition(win.level == .normal && !win.collectionBehavior.contains(.canJoinAllSpaces) && !win.collectionBehavior.contains(.moveToActiveSpace))
    let view=win.contentView!
    let output=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("Preview")
    try fm.createDirectory(at:output.appendingPathComponent("31"),withIntermediateDirectories:true)
    func rest(_ seconds:Double=0.23) { RunLoop.main.run(until:Date().addingTimeInterval(seconds)) }
    func capture(_ target:NSView,_ name:String) throws {
        target.layoutSubtreeIfNeeded()
        let bmp=target.bitmapImageRepForCachingDisplay(in:target.bounds)!
        target.cacheDisplay(in:target.bounds,to:bmp)
        try bmp.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name+".png"))
    }
    let demo=app.planner.newNote()
    app.planner.update(demo){ $0.text="雨天的播放列表\n\n找个安静的下午，整理喜欢的钢琴曲。";$0.favorite=true }
    app.planner.schedule(demo,for:Date().addingTimeInterval(5400))
    app.planner.addReminder(title:"完成当天的阅读计划",date:Date().addingTimeInterval(3700),link:nil)
    let note=app.planner.notes[0].id
    let expected=app.planner.entries.count
    app.jobs.onReminder?("检查运行结果",Date().addingTimeInterval(9100),URL(string:"codex://threads/local-test"),[17,60])
    precondition(app.planner.entries.count==expected+1)
    app.planner.flush()
    let copy=PlannerStore(directory:root)
    precondition(copy.entries.count==expected+1 && copy.linked(note) != nil)
    precondition(copy.entries.first { $0.link?.absoluteString=="codex://threads/local-test" }?.offsets == [17,60])
    print("PASS isolated project reminder, notes and calendar restore")
    app.panel.alphaValue=0
    app.pet.visible=true
    app.panel.sync()
    precondition(app.panel.isVisible && !app.panel.canBecomeKey)
    precondition(!app.panel.canHide && app.panel.collectionBehavior.contains(.stationary))
    precondition(app.panel.collectionBehavior.contains(.canJoinAllApplications))
    app.panel.orderOut(nil)
    app.setVisible(true)
    precondition(app.panel.isVisible && app.pet.visible && !app.trip.active)
    app.panel.orderOut(nil)
    NotificationCenter.default.post(name:NSApplication.didUnhideNotification,object:NSApp)
    rest(0.65)
    precondition(app.panel.isVisible && app.pet.visible)
    app.pet.visible=false
    NotificationCenter.default.post(name:NSApplication.didUnhideNotification,object:NSApp)
    rest(0.65)
    precondition(!app.panel.isVisible && !app.pet.visible)
    app.pet.visible=true
    app.pet.presenting=true
    NotificationCenter.default.post(name:NSApplication.didUnhideNotification,object:NSApp)
    rest(0.65)
    precondition(!app.panel.isVisible && app.pet.visible && app.pet.presenting)
    app.pet.presenting=false
    print("PASS desktop window survives application hide policy, delayed repair restores a lost window and respects explicit hide/presentation")
    try checkHover(app)
    try checkOrbit(app)
    try checkFlight(app)
    checkBoarding()
    for (theme,pages) in [("light",SectionID.allCases),("dark",[.pet,.planner,.notes])] {
        let scheme:NSAppearance.Name=theme=="light" ? .aqua:.darkAqua
        win.appearance=NSAppearance(named:scheme)
        if theme=="dark" {win.setContentSize(NSSize(width:850,height:565))}
        for page in pages {
            app.nav.tab=page
            win.layoutIfNeeded();rest()
            let name="\(theme)-\(page.symbol)"
            try capture(view,name)
            print("PASS render",name,view.bounds)
        }
    }
    precondition(app.panel.level == .floating && win.level == .normal)
    app.pet.inFront=false
    precondition(app.panel.level == .normal && win.level == .normal)
    app.pet.inFront=true
    precondition(app.panel.level == .floating && win.level == .normal)
    print("PASS normal dashboard level isolated from changing pet level and Spaces")
    let desktop=app.panel.surface
    let right=NSEvent.mouseEvent(with:.rightMouseDown,location:CGPoint(x:103,y:156),modifierFlags:[],timestamp:1,windowNumber:app.panel.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:1)!
    app.nav.tab = .notes
    desktop.rightMouseDown(with:right)
    precondition(app.orbit.isOpen && app.nav.tab == .notes)
    let home=app.panel.convertPoint(fromScreen:app.orbit.center(of:.home)!)
    desktop.rightMouseDragged(with:NSEvent.mouseEvent(with:.rightMouseDragged,location:home,modifierFlags:[],timestamp:1.3,windowNumber:app.panel.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:1)!)
    desktop.rightMouseUp(with:NSEvent.mouseEvent(with:.rightMouseUp,location:home,modifierFlags:[],timestamp:1.4,windowNumber:app.panel.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:0)!)
    precondition(!app.orbit.isOpen)
    precondition(app.nav.tab == .pet && win.isVisible && app.mainWindow === win)
    win.close()
    precondition(!win.isVisible && app.panel.isVisible)
    let ctrl=NSEvent.mouseEvent(with:.leftMouseDown,location:CGPoint(x:103,y:156),modifierFlags:[.control],timestamp:2,windowNumber:app.panel.windowNumber,context:nil,eventNumber:3,clickCount:1,pressure:1)!
    app.nav.tab = .planner
    desktop.mouseDown(with:ctrl)
    precondition(app.orbit.isOpen && app.nav.tab == .planner && !win.isVisible)
    desktop.mouseUp(with:ctrl)
    precondition(app.orbit.isOpen)
    app.orbit.release(at:app.orbit.center(of:.home)!)
    precondition(win.isVisible && app.mainWindow === win && app.nav.tab == .pet)
    win.orderOut(nil)
    print("PASS actual right-drag and Control-click open the ring, workbench reuses one normal window, tray remains flat")
    checkWorkAvatar(app,win)
    let edge=app.panel.frame.maxX
    for (input,expected) in [(20,120),(160,160),(242,242),(360,360),(480,480),(999,520),(160,160)] {
        app.pet.resize(Double(input))
        precondition(app.pet.height == Double(expected))
        let bounds=desktop.bounds
        let center=desktop.landmark(CGPoint(x:bounds.midX,y:bounds.midY))
        precondition(Illustration.shared.contains(center) && abs(app.panel.frame.maxX-edge)<1.01)
        precondition(abs(bounds.height-Double(expected)*1710/1435)<1.01)
    }
    let reload=PetControls(UserDefaults(suiteName:"local.darling.test."+root.lastPathComponent)!)
    precondition(reload.height==160)
    print("PASS preset sizing, clamping to 120–520, right-edge anchoring, resized hit test and reloaded preferences")
    app.pet.height=320;app.pet.pass=true
    precondition(app.panel.ignoresMouseEvents && abs(app.panel.frame.height-320.0*1710/1435)<1.01)
    app.nav.reset?()
    precondition(!app.pet.pass && app.pet.visible)
    let origin=PetPanel.clamp(CGRect(x:2300,y:-400,width:200,height:300),to:CGRect(x:0,y:0,width:1024,height:768),snap:20)
    precondition(origin.origin == CGPoint(x:824,y:0))
    let surface=app.panel.surface
    surface.updateLayer()
    precondition(surface.layer?.contents != nil)
    precondition(app.panel.collectionBehavior.contains(.fullScreenAuxiliary))
    print("PASS desktop layer has content; full screen opt-in behavior enabled")
    if ProcessInfo.processInfo.environment["DARLING_LONG_NAP"] == "1" {
        let base=ProcessInfo.processInfo.systemUptime
        var first=0.0,last=0.0, peak=0.0, frames=0
        app.pet.play(.sleepy,at:base)
        // Sample the isolated surface against wall time without relying on
        // the transparent test panel having a visible-window refresh timer.
        repeat {
            rest(0.05)
            let time=ProcessInfo.processInfo.systemUptime
            app.pet.tick(time)
            let p=surface.currentPose(), m=Motion(p)
            surface.updateLayer()
            precondition(surface.layer?.contents != nil)
            if app.pet.sleeping(at:time) {
                if first == 0 { first=time }
                precondition(m.lids==1 && m.otherLid==1 && m.lip==1 && m.yawn==0)
                last=time;frames+=1
            }
            peak=max(peak,m.yawn)
            precondition(time-base<Nap.duration+3)
        } while app.pet.now != nil
        precondition(last-first>=30 && peak>0.95)
        print("PASS real elapsed",ProcessInfo.processInfo.systemUptime-base,"sleep held",last-first,"seconds,",frames,"samples followed by yawn and recovery")
    }
    checkBedGesture(prefs)
    try checkGestures(app)
    try checkPull(app)
    let before = app.planner.notes
    let previousSelection = app.planner.selectedNote
    app.planner.testingPanel = true
    func doubleClick() {
        for n in [1, 2] {
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(with: type, location: CGPoint(x: 120, y: 127), modifierFlags: [],
                    timestamp: 0, windowNumber: app.panel.windowNumber, context: nil, eventNumber: 1, clickCount: n, pressure: 1)!
                if type == .leftMouseDown { surface.mouseDown(with: event) }
                else { surface.mouseUp(with: event) }
            }
        }
        rest(NSEvent.doubleClickInterval + 0.1)
    }
    doubleClick()
    let unused = app.planner.pinDraft!
    let emptyPanel = app.planner.panels[unused.id]!
    precondition(app.planner.notes == before && app.planner.selectedNote == previousSelection && app.pet.now == nil)
    precondition(emptyPanel.alphaValue == 0 && emptyPanel.ignoresMouseEvents)
    emptyPanel.performClose(nil)
    rest()
    app.planner.flush()
    precondition(app.planner.pinDraft == nil && app.planner.panels[unused.id] == nil)
    precondition(PlannerStore(directory: root).notes == before)
    doubleClick()
    let fresh = app.planner.pinDraft!
    let sticky = app.planner.panels[fresh.id]!
    precondition(sticky.collectionBehavior.contains(.canJoinAllSpaces) && sticky.level == .normal)
    precondition(!sticky.collectionBehavior.contains(.fullScreenNone))
    func noteEditor(_ view: NSView) -> NSTextView? {
        if let field = view as? NSTextView, !field.isFieldEditor { return field }
        return view.subviews.lazy.compactMap(noteEditor).first
    }
    let editor = noteEditor(sticky.contentView!)!
    precondition(sticky.makeFirstResponder(editor))
    editor.insertText("记得带伞。\n\n傍晚回家前去一趟书店。", replacementRange: editor.selectedRange())
    rest()
    precondition(app.planner.pinDraft == nil && app.planner.notes.count == before.count + 1)
    precondition(app.planner.panels[fresh.id] === sticky && noteEditor(sticky.contentView!) === editor)
    try capture(sticky.contentView!, "quick-note")
    app.planner.flush()
    let restored = PlannerStore(directory: root)
    precondition(restored.note(fresh.id)?.pinned == true && restored.note(fresh.id)?.frame == sticky.frame &&
                 restored.note(fresh.id)?.text.contains("带伞") == true)
    sticky.appearance=NSAppearance(named:.aqua)
    rest()
    try capture(sticky.contentView!, "31/quick-note")
    sticky.appearance=NSAppearance(named:.darkAqua)
    precondition(sticky.minSize == NSSize(width:265,height:205))
    sticky.setFrame(NSRect(origin:sticky.frame.origin,size:sticky.minSize), display:true)
    editor.insertText(String(repeating:"\n再多写一行",count:20)+"\n最后一行",replacementRange:editor.selectedRange())
    rest()
    editor.scrollToEndOfDocument(nil)
    rest()
    try capture(sticky.contentView!, "31/quick-note-compact")
    precondition(sticky.minSize == sticky.frame.size && editor.string.hasSuffix("最后一行") && editor.visibleRect.height > 20)
    app.planner.pin(fresh.id, false)
    app.planner.testingPanel = false
    print("PASS double-click, discard unused sticky without a record, first Chinese input saves the same editor and frame")
    app.pet.play(.sweet,at:100)
    app.pet.tick(104)
    precondition(app.pet.now==nil)
    app.pet.playAll()
    precondition(app.pet.playlist && app.pet.now != nil)
    app.pet.play(nil)
    app.pet.presenting=true
    precondition(!app.panel.isVisible && app.planner.hidden && app.jobs.suppressOverlay)
    app.pet.presenting=false
    precondition(app.panel.isVisible && !app.planner.hidden && !app.jobs.suppressOverlay)
    for state in ["normal","hidden","pass","presenting"] {
        win.close()
        app.nav.tab = .notes
        app.pet.visible = state != "hidden"
        app.pet.pass = state == "pass"
        app.pet.presenting = state == "presenting"
        precondition(app.applicationShouldHandleReopen(NSApp,hasVisibleWindows:app.panel.isVisible))
        precondition(app.nav.tab == (state=="normal" ? .notes : .pet) && win.isVisible && app.status == nil)
        precondition(app.pet.visible == (state != "hidden") && app.pet.pass == (state == "pass") && app.pet.presenting == (state == "presenting"))
    }
    app.pet.presenting=false
    print("PASS reopen without menu restores access, respects hidden, click-through and presentation states")
    win.close()
    precondition(app.panel.isVisible && !app.applicationShouldTerminateAfterLastWindowClosed(NSApp))
    app.pet.visible=false
    print("PASS non-activating desktop panel, size, recovery, double-click routing, playlist, presentation hide and restore")
}

@MainActor private func checkWorkAvatar(_ app:DarlingApp,_ home:NSWindow) {
    // Exercise the real host wiring with fixture cards and process-local clicks.
    // previewCards bypasses polling so no local Codex conversation is opened.
    let jobs=app.jobs
    func waitForOverlay(_ stage:String, _ ready:()->Bool) {
        let limit = Date(timeIntervalSinceNow:1.5)
        while !ready(), Date() < limit {
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.01))
        }
        precondition(ready(),"Timed out waiting for " + stage)
    }
    jobs.previewCards(showPanel:true)
    defer {jobs.stop();home.orderOut(nil)}
    waitForOverlay("first work layout") {
        jobs.testingPanel?.isVisible == true && jobs.testingBubble?.isVisible == true
    }
    guard let panel=jobs.testingPanel,let bubble=jobs.testingBubble else {fatalError("Missing isolated work overlay")}
    let expanded=panel.frame, dot=bubble.frame, cards=jobs.visibleCards.map(\.id)
    precondition(!home.isVisible && !cards.isEmpty && panel.isVisible && bubble.isVisible)
    // Open from a hidden window, then navigate home when already open on another tab.
    for tab:SectionID in [.notes,.jobs] {
        app.nav.tab=tab
        let point=CGPoint(x:27,y:panel.frame.height-27)
        let t=ProcessInfo.processInfo.systemUptime
        NSApp.postEvent(localClickEvent(.leftMouseUp,in:panel,at:point,time:t),atStart:true)
        panel.sendEvent(localClickEvent(.leftMouseDown,in:panel,at:point,time:t,queued:false))
        if let up=NSApp.nextEvent(matching:.leftMouseUp,until:.distantPast,inMode:.default,dequeue:true) {
            precondition(up.windowNumber == panel.windowNumber)
            panel.sendEvent(up)
        }
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.10))
        precondition(home.isVisible && home.level == .normal && app.mainWindow === home && app.nav.tab == .pet)
        precondition(!jobs.collapsed && jobs.testingPanel === panel && panel.isVisible && panel.frame == expanded)
        precondition(jobs.testingBubble === bubble && bubble.isVisible && bubble.frame == dot && jobs.visibleCards.map(\.id) == cards)
    }
    print("PASS work avatar reopens the same home and returns from another tab, preserving floating cards and bubble")
    home.orderOut(nil)
    let mood=app.pet.mood
    jobs.collapsed=true
    waitForOverlay("fully collapsed cards") {
        !panel.isVisible && jobs.testingOverlay.flight == nil && bubble.isVisible
    }
    let responder=HoverSpeaker()
    var activated=false
    for _ in 0..<110 {
        responder.interact(to:app.panel,planner:app.planner,jobs:jobs)
        if let view=responder.window?.contentView as? HoverBubble,view.line.opensWork {
            precondition(view.line.calendarDay==nil && view.accessibilityPerformPress())
            activated=true
            break
        }
    }
    precondition(activated && !jobs.collapsed && responder.window==nil)
    waitForOverlay("reopened cards") {
        panel.isVisible && jobs.testingOverlay.flight == nil && !jobs.collapsed
    }
    app.setVisible(false)
    app.trip.advance(at:ProcessInfo.processInfo.systemUptime+5)
    RunLoop.main.run(until:Date(timeIntervalSinceNow:0.18))
    precondition(!app.panel.isVisible && !bubble.isVisible && panel.isVisible && jobs.visibleCards.map(\.id)==cards)
    jobs.collapsed=true
    precondition(!panel.isVisible && !bubble.isVisible && jobs.testingOverlay.flight==nil)
    jobs.followPetIfNeeded()
    RunLoop.main.run(until:Date(timeIntervalSinceNow:0.15))
    precondition(!bubble.isVisible && jobs.collapsed && jobs.visibleCards.map(\.id)==cards)
    app.setVisible(true)
    if app.trip.active {
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.10))
        precondition(!bubble.isVisible)
    }
    app.trip.advance(at:ProcessInfo.processInfo.systemUptime+5)
    waitForOverlay("thought follows recall") {bubble.isVisible && !panel.isVisible}
    precondition(!bubble.canHide && bubble.collectionBehavior == app.panel.collectionBehavior)
    app.setVisible(false)
    precondition(!bubble.isVisible)
    app.trip.advance(at:ProcessInfo.processInfo.systemUptime+5)
    app.setVisible(true)
    app.trip.advance(at:ProcessInfo.processInfo.systemUptime+5)
    waitForOverlay("second recall") {bubble.isVisible && !panel.isVisible}
    NSWorkspace.shared.notificationCenter.post(name:NSWorkspace.screensDidSleepNotification,object:nil)
    precondition(!bubble.isVisible && app.panel.jobAnchor==nil && app.pet.visible)
    NSWorkspace.shared.notificationCenter.post(name:NSWorkspace.screensDidWakeNotification,object:nil)
    waitForOverlay("thought follows screen wake") {bubble.isVisible && !panel.isVisible}
    precondition(jobs.collapsed && jobs.visibleCards.map(\.id)==cards)
    print("PASS work thought follows two flights and a simulated screen sleep/wake with the same cards and fold choice")
    app.closeOverlay()
    app.pet.mood=mood
    print("PASS spoken shortcut expands existing work overlay, hiding the pilot preserves the cards")
}

// Render into a private, never-ordered panel. Strokes at the old forehead
// and duvet must do nothing. Only the head resting on the pillow wakes her.
@MainActor private func checkBedGesture(_ prefs:UserDefaults) {
    for height in [120.0,242.0,520.0] {
        let pet=PetControls(prefs,chooseGrumpy:{false},chooseBed:{1})
        let s=height/1435
        let rect=CGRect(x:0,y:0,width:1220*s,height:1710*s)
        let window=NSPanel(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
        let surface=PetSurface(pet:pet,desktop:true)
        window.contentView=surface
        let now=ProcessInfo.processInfo.systemUptime
        pet.play(.sleepy,at:now-7)
        surface.updateLayer()
        let shown=surface.currentPose()
        precondition(!window.isVisible && surface.layer?.contents != nil && Motion(shown).bed==1)
        var time=now
        func swipe(_ x:CGFloat,_ y:CGFloat) {
            time+=1
            for offset:CGFloat in [-120,-60,0,60,120,60,0,-60,-120] {
                surface.trace(CGPoint(x:(x+offset+108)*s,y:(y+225)*s),time:time,pressed:false,motion:true)
                time+=0.045
            }
        }
        swipe(515,249);swipe(729,1116)
        precondition(pet.now == .sleepy)
        swipe(196,1000)
        precondition(pet.now == .wake && pet.inBed)
        pet.tick(pet.start+Routine.wake.duration+0.01)
        precondition(pet.now == .pat && !pet.inBed)
        surface.pause(true)
        window.contentView=nil
    }
    print("PASS pillow head stroke at 120, 242, 520 pt, ignores old forehead and quilt, wakes then pats")
}

@MainActor private func checkGestures(_ app:DarlingApp) throws {
    let pet=app.pet, panel=app.panel!, surface=panel.surface
    let now=ProcessInfo.processInfo.systemUptime
    var time=now+1
    func sweep(_ xs:[Double],y:Double=220,pressed:Bool=false,step:Double=0.05) {
        time+=1
        for x in xs {
            let size=surface.bounds.size
            let factor=min(size.width/1220,size.height/1710)
            let point=CGPoint(x:size.width/2+(x-502)*factor,y:size.height/2+(y-630)*factor)
            surface.trace(point,time:time,pressed:pressed,motion:true)
            time+=step
        }
    }
    let brush=[340.0,455,570,675,570,455,340]
    for height in [120.0,242,520] {
        pet.resize(height)
        pet.play(nil)
        sweep([340,415,510,620,660])
        sweep([500,500,501,499,503,501])
        sweep(brush,y:800)
        sweep(brush,pressed:true)
        sweep(brush,step:0.8)
        pet.pass=true;sweep(brush);pet.pass=false
        precondition(pet.now==nil)
        sweep(brush);precondition(pet.now == .pat && pet.patSide==1)
        let start=pet.start
        sweep(brush)
        precondition(pet.start==start)
        pet.tick(start+1.52);precondition(pet.now==nil)
        time+=2
        sweep(brush.map{1040-$0})
        precondition(pet.now == .pat && pet.patSide == -1)
        pet.tick(pet.start+1.52)
        time+=2
    }
    print("PASS head rub at 120, 242, 520: left and right, reversal, cooldown and idle; excludes body, jitter, one-way, pause, pressed and pass-through")
    pet.play(.sleepy,at:time-6)
    sweep([310,435,575,710])
    precondition(pet.now == .sleepy)
    sweep(brush)
    precondition(pet.now?.isWake==true)
    pet.tick(pet.start+pet.now!.duration+0.02)
    precondition(pet.now == .pat)
    pet.play(nil)
    print("PASS one-way pass leaves sleep alone, stroke wakes, requested head pat follows")
    pet.resize(242)
    let box=panel.screen!.visibleFrame
    let inside=CGPoint(x:box.midX,y:box.midY)
    precondition(PeekEdge.destination(frame:panel.frame,box:box,delta:.zero,current:nil)==nil)
    for edge in PeekEdge.allCases {
        var frame=panel.frame
        frame.origin=CGPoint(x:box.midX-frame.width/2,y:box.midY-frame.height/2)
        let delta:CGPoint
        switch edge {
        case .left:frame.origin.x=box.minX;delta=CGPoint(x:-85,y:0)
        case .right:frame.origin.x=box.maxX-frame.width;delta=CGPoint(x:85,y:0)
        case .bottom:frame.origin.y=box.minY;delta=CGPoint(x:0,y:-85)
        case .top:frame.origin.y=box.maxY-frame.height;delta=CGPoint(x:0,y:85)
        }
        panel.setFrame(frame,display:false)
        panel.release(at:CGPoint(x:frame.midX,y:frame.midY),delta:delta)
        precondition(pet.edge==edge && box.insetBy(dx:-1,dy:-1).contains(panel.frame))
        precondition(abs(panel.frame.width-edge.designSize.width*242/1435)<1.01)
        let restored=PetControls(UserDefaults(suiteName:"local.darling.test."+app.directory.lastPathComponent)!)
        precondition(restored.edge==edge)
        pet.resize(320)
        precondition(pet.edge==edge)
        let center=CGPoint(x:520,y:230).applying(edge.transform(surface.bounds))
        precondition(Illustration.shared.contains(surface.landmark(center)))
        for off in [-19.0,0,19,0,-19] {
            time+=0.055
            surface.trace(CGPoint(x:center.x+off,y:center.y),time:time,pressed:false,motion:true)
        }
        precondition(pet.now == .pat)
        pet.play(nil);time+=3
        panel.release(at:inside,delta:.init(x:-delta.x,y:-delta.y))
        precondition(pet.edge==nil && abs(panel.frame.height-320*1710/1435)<1.01)
        pet.resize(242)
    }
    let corner=CGRect(x:box.minX,y:box.minY,width:130,height:190)
    precondition(PeekEdge.destination(frame:corner,box:box,delta:.init(x:-53,y:-18),current:nil) == .left)
    panel.setFrameOrigin(corner.origin)
    pet.peekEnabled=false
    panel.release(at:inside,delta:.init(x:-60,y:0))
    precondition(pet.edge==nil)
    pet.peekEnabled=true
    panel.release(at:inside,delta:.init(x:-60,y:0))
    precondition(pet.edge == .left)
    app.nav.reset?()
    precondition(pet.edge == nil)
    print("PASS 4 edges, tucked frame, saved edge, resizing and head rub in peek pose, pull-out, corner, toggle, recovery")
}

@MainActor private func checkPull(_ app:DarlingApp) throws {
    let pet=app.pet, panel=app.panel!, surface=panel.surface
    let box=panel.screen!.visibleFrame
    pet.resize(206);pet.play(nil)
    let oldBreathing=pet.breathing
    pet.breathing=false
    defer { pet.breathing=oldBreathing;pet.play(nil);panel.resetPosition() }
    func tucked(_ edge:PeekEdge) {
        panel.resetPosition()
        pet.play(nil)
        var frame=panel.frame
        let delta:CGPoint
        frame.origin=CGPoint(x:box.midX-frame.width/2,y:box.midY-frame.height/2)
        switch edge {
        case .left:frame.origin.x=box.minX;delta=CGPoint(x:-85,y:0)
        case .right:frame.origin.x=box.maxX-frame.width;delta=CGPoint(x:85,y:0)
        case .bottom:frame.origin.y=box.minY;delta=CGPoint(x:0,y:-85)
        case .top:frame.origin.y=box.maxY-frame.height;delta=CGPoint(x:0,y:85)
        }
        panel.setFrame(frame,display:false)
        panel.release(at:CGPoint(x:frame.midX,y:frame.midY),delta:delta)
        precondition(pet.edge==edge)
    }
    let cols=7, rows=4
    let tile=390
    func sheet()->CGContext {
        let cg=CGContext(data:nil,width:cols*tile,height:rows*tile,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        cg.setFillColor(CGColor(gray:0.39,alpha:1))
        cg.fill(CGRect(x:0,y:0,width:cols*tile,height:rows*tile))
        return cg
    }
    let exits=sheet(),entries=sheet()
    func encoded(_ cg:CGContext) -> Data {
        NSBitmapImageRep(cgImage:cg.makeImage()!).representation(using:.png,properties:[:])!
    }
    func capture(_ edge:PeekEdge,_ row:Int,_ column:Int,_ cursor:CGPoint,entering:Bool=false) {
        let cg=entering ? entries:exits
        let tileSize=CGFloat(tile)
        let area=CGRect(x:box.midX-tileSize/2,y:box.midY-tileSize/2,width:tileSize,height:tileSize)
        var left=area.minX,bottom=area.minY
        switch edge {
        case .left:left=box.minX;bottom=bottom-(entering ? 15:73)
        case .right:left=box.maxX-tileSize;bottom=bottom-(entering ? 15:73)
        case .bottom:bottom=box.minY
        case .top:bottom=box.maxY-tileSize
        }
        let cell=CGRect(x:column*tile,y:(rows-1-row)*tile,width:tile,height:tile)
        cg.saveGState()
        cg.clip(to:cell.insetBy(dx:2,dy:2))
        cg.setFillColor(CGColor(gray:row%2==0 ? 0.96:0.16,alpha:1));cg.fill(cell)
        cg.translateBy(x:cell.minX-left,y:cell.minY-bottom)
        cg.saveGState()
        cg.translateBy(x:panel.frame.minX,y:panel.frame.maxY)
        cg.scaleBy(x:1,y:-1)
        surface.layer!.render(in:cg)
        cg.restoreGState()
        cg.setFillColor(CGColor(red:0.05,green:0.72,blue:0.38,alpha:0.78))
        cg.fillEllipse(in:CGRect(x:cursor.x-3,y:cursor.y-3,width:6,height:6))
        cg.restoreGState()
    }
    for (row,edge) in PeekEdge.allCases.enumerated() {
        tucked(edge)
        let initial=EdgePlacement.tucked(edge,frame:panel.frame,pose:surface.currentPose())
        let grip=CGPoint(x:516,y:230)
        let start=initial.screen(grip)
        let origin=panel.frame.origin
        let time=ProcessInfo.processInfo.systemUptime
        var cursor=start
        capture(edge,row,0,cursor)
        pet.play(.lifted)
        func pull(_ distance:Double) -> CGPoint {
            switch edge {
            case .left:CGPoint(x:start.x+distance,y:start.y)
            case .right:CGPoint(x:start.x-distance,y:start.y)
            case .bottom:CGPoint(x:start.x,y:start.y+distance)
            case .top:CGPoint(x:start.x,y:start.y-distance)
            }
        }
        let span=edge == .top ? 142.0:105.0
        var previous=0.0
        for step in 0..<41 {
            cursor=pull(3+span*Double(step)/40)
            let t=time+Double(step)/60
            panel.drag(from:start,to:cursor,home:origin,at:t)
            let value=surface.placement!
            let local=CGPoint(x:cursor.x-panel.frame.minX,y:panel.frame.maxY-cursor.y)
            let hit=surface.landmark(local)
            if !surface.isIdle {precondition(value.open==0)} else if edge != .top || value.open==1 {
                precondition(hypot(hit.x-grip.x,hit.y-grip.y)<0.1)
            } else {
                precondition(value.angle==0 || value.angle==edge.turn)
            }
            precondition(value.open>=previous && value.open<=1)
            previous=value.open
            let samples=edge == .top ? [0,8,13,18,40]:[0,10,20,30,40]
            if let index=samples.firstIndex(of:step) {
                capture(edge,row,index+1,cursor)
            }
        }
        panel.release(at:cursor,delta:CGPoint(x:cursor.x-start.x,y:cursor.y-start.y),time:time+0.7)
        panel.advanceEdge(at:time+1.3)
        pet.play(nil)
        surface.updateLayer()
        capture(edge,row,6,cursor)
        precondition(pet.edge==nil && surface.placement==nil)
        precondition(box.insetBy(dx:-1,dy:-1).contains(panel.frame))
    }
    let png=URL(fileURLWithPath:"Preview/peek-drag.png")
    try encoded(exits).write(to:png)
    print("PASS side and bottom grip, upright top exit and 4 rendered drag paths")
    // Send AppKit events directly to the isolated test view. We do not post
    // anything to the window server or move the actual system cursor.
    func event(_ type:NSEvent.EventType,_ point:CGPoint) {
        let e=NSEvent.mouseEvent(with:type,location:panel.convertPoint(fromScreen:point),
            modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
            windowNumber:panel.windowNumber,context:nil,eventNumber:53,clickCount:1,pressure:1)!
        switch type {
        case .leftMouseDown: surface.mouseDown(with:e)
        case .leftMouseDragged: surface.mouseDragged(with:e)
        default: surface.mouseUp(with:e)
        }
    }
    func inward(_ point:CGPoint,_ distance:CGFloat,_ edge:PeekEdge)->CGPoint {
        switch edge {
        case .left:CGPoint(x:point.x+distance,y:point.y)
        case .right:CGPoint(x:point.x-distance,y:point.y)
        case .top:CGPoint(x:point.x,y:point.y-distance)
        case .bottom:CGPoint(x:point.x,y:point.y+distance)
        }
    }
    func finish() {
        panel.advanceEdge(at:ProcessInfo.processInfo.systemUptime+1)
        precondition(surface.placement==nil && box.insetBy(dx:-1,dy:-1).contains(panel.frame))
        precondition(pet.lastPosition == panel.frame.origin)
        pet.play(nil)
    }
    func handle(_ edge:PeekEdge)->CGPoint {
        EdgePlacement.tucked(edge,frame:panel.frame,pose:surface.currentPose()).screen(CGPoint(x:520,y:260))
    }
    func straight(_ edge:PeekEdge)->(CGPoint,CGPoint) {
        pet.play(nil)
        panel.resetPosition()
        let f=panel.frame
        panel.setFrameOrigin(.init(x:box.midX-f.width/2,y:box.midY-f.height/2))
        panel.settle()
        surface.updateLayer()
        let point=CGPoint(x:panel.frame.midX,y:panel.frame.midY)
        let distance=edge.clearance(frame:panel.frame,in:box)-6
        return (point,inward(point,-distance,edge))
    }
    if surface.isIdle {
        for direction in [-1.0,1.0] {
            _=straight(.right)
            let start=CGPoint(x:panel.frame.midX-9,y:panel.frame.midY+57)
            let down=surface.landmark(surface.convert(panel.convertPoint(fromScreen:start),from:nil))
            let to=CGPoint(x:start.x+direction*92,y:start.y)
            event(.leftMouseDown,start)
            event(.leftMouseDragged,to)
            RunLoop.main.run(until:.init(timeIntervalSinceNow:0.09))
            surface.updateLayer()
            let hanging=surface.currentPose().carry
            precondition(pet.now == .lifted && hanging.angle*direction>0.015)
            let caught=surface.landmark(surface.convert(panel.convertPoint(fromScreen:to),from:nil))
            precondition(hypot(down.x-caught.x,down.y-caught.y)<1.0)
            event(.leftMouseUp,to)
            precondition(pet.now == .land && surface.currentPose().carry.angle*direction>0)
            RunLoop.main.run(until:.init(timeIntervalSinceNow:0.35))
            precondition(surface.currentPose().carry.angle==0)
        }
        print("PASS AppKit off-centre lift, opposite body lag, fixed pointer and settled landing in both directions")
    }
    let (hand,nearSleep)=straight(.right)
    pet.play(.sleepy,at:ProcessInfo.processInfo.systemUptime-9)
    event(.leftMouseDown,hand)
    event(.leftMouseDragged,nearSleep)
    precondition(pet.now == .lifted && pet.carriedAsleep)
    panel.advanceEdge(at:ProcessInfo.processInfo.systemUptime+0.6)
    precondition(surface.placement?.open == 0)
    event(.leftMouseUp,nearSleep)
    panel.advanceEdge(at:ProcessInfo.processInfo.systemUptime+0.99)
    if surface.isIdle {
        precondition(pet.now == .land && pet.carriedAsleep)
        let motion=Motion(surface.currentPose())
        precondition(motion.lids==1 && motion.lip==1)
        pet.tick(pet.start+Routine.land.duration+0.02)
        precondition(pet.now?.isWake==true)
    }
    pet.play(nil)
    let tapPoint=straight(.left).0
    pet.play(.sleepy,at:ProcessInfo.processInfo.systemUptime-11)
    event(.leftMouseDown,tapPoint);event(.leftMouseUp,tapPoint)
    RunLoop.main.run(until:Date(timeIntervalSinceNow:NSEvent.doubleClickInterval+0.12))
    precondition(pet.now?.isWake==true)
    pet.tick(pet.start+pet.now!.duration+0.02)
    precondition(pet.now != nil && !(pet.now?.isWake ?? true))
    pet.play(nil)
    pet.play(.sleepy,at:ProcessInfo.processInfo.systemUptime-7)
    event(.leftMouseDown,tapPoint);event(.leftMouseUp,tapPoint)
    pet.play(nil)
    RunLoop.main.run(until:Date(timeIntervalSinceNow:NSEvent.doubleClickInterval+0.1))
    precondition(pet.now==nil)
    print("PASS held drag in sleep, edge before release, closed-mouth landing, single click, stop cancels stale click")
    var oldAnchor:CGRect?
    var movedCount=0
    let follow=panel.onMove
    panel.onMove={oldAnchor=panel.jobAnchor;movedCount+=1;follow?()}
    for height in [120.0,242,520] {
        pet.resize(height)
        for edge in PeekEdge.allCases {
            let (point,near)=straight(edge)
            let original=panel.frame
            event(.leftMouseDown,point)
            let preceding=inward(near,9,edge)
            event(.leftMouseDragged,preceding)
            precondition(surface.placement==nil)
            event(.leftMouseDragged,near)
            precondition(surface.placement?.edge==edge)
            panel.advanceEdge(at:ProcessInfo.processInfo.systemUptime+0.55)
            precondition(surface.placement?.open==0 && pet.now == .lifted)
            precondition(abs(edge.clearance(frame:panel.frame,in:box))<1.05)
            precondition(pet.edge == nil && pet.lastPosition==original.origin)
            precondition(oldAnchor != nil && oldAnchor!.width<original.width*1.4)
            let wobble=inward(near,12,edge)
            event(.leftMouseDragged,wobble)
            precondition(surface.placement?.open==0)
            let undo=inward(near,38,edge)
            event(.leftMouseDragged,undo)
            panel.advanceEdge(at:ProcessInfo.processInfo.systemUptime+0.6)
            precondition(surface.placement==nil && pet.now == .lifted)
            precondition(abs(edge.clearance(frame:panel.frame,in:box)-44)<1.1)
            event(.leftMouseDragged,near)
            panel.advanceEdge(at:ProcessInfo.processInfo.systemUptime+0.50)
            let docked=panel.frame
            precondition(surface.placement?.open==0 && pet.edge == nil)
            event(.leftMouseUp,near)
            finish()
            precondition(pet.edge==edge && panel.frame==docked)
        }
    }
    precondition(movedCount>60)
    panel.onMove=follow
    print("PASS before mouseUp on 4 edges × 3 sizes: entry, hold, jitter, live withdrawal, re-entry, job anchor, saved only on release")
    pet.resize(206)
    for (row,edge) in PeekEdge.allCases.enumerated() {
        let (point,near)=straight(edge)
        event(.leftMouseDown,point)
        event(.leftMouseDragged,inward(near,30,edge))
        surface.updateLayer()
        capture(edge,row,0,inward(near,30,edge),entering:true)
        event(.leftMouseDragged,near)
        let now=ProcessInfo.processInfo.systemUptime
        for (i,fraction) in [0.04,0.25,0.46,0.64,0.78,1.01].enumerated() {
            panel.advanceEdge(at:now+(edge == .top ? 0.335:0.225)*fraction)
            capture(edge,row,i+1,near,entering:true)
        }
        precondition(surface.placement?.open == 0 && pet.edge == nil)
        event(.leftMouseUp,near)
        finish()
    }
    let hold=encoded(entries)
    precondition(hold != encoded(exits))
    try hold.write(to:URL(fileURLWithPath:"Preview/peek-hold.png"))
    pet.resize(242)
    let (press,approach)=straight(.left)
    event(.leftMouseDown,press);event(.leftMouseDragged,approach)
    let waitUntil=Date(timeIntervalSinceNow:0.8)
    while surface.placement?.open != 0 && Date()<waitUntil {
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.015))
    }
    precondition(surface.placement?.open==0 && pet.now == .lifted && pet.edge==nil)
    let along=CGPoint(x:approach.x,y:approach.y-32)
    let y=panel.frame.minY
    event(.leftMouseDragged,along)
    precondition(abs(panel.frame.minY-y+32)<1.05 && surface.placement?.open==0)
    event(.leftMouseUp,along);finish()
    print("PASS real timer tucks while held without further events, moves along edge without a release")
    let (startFree,nearTop)=straight(.top)
    event(.leftMouseDown,startFree);event(.leftMouseDragged,nearTop)
    event(.leftMouseUp,nearTop);finish()
    precondition(pet.edge == .top)
    let (startOff,nearOff)=straight(.right)
    pet.peekEnabled=false
    event(.leftMouseDown,startOff);event(.leftMouseDragged,nearOff)
    precondition(surface.placement==nil)
    precondition(abs(panel.frame.maxX-box.maxX)<1.05)
    event(.leftMouseUp,nearOff);finish()
    precondition(pet.edge==nil)
    pet.peekEnabled=true
    let (startStill,nearStill)=straight(.left)
    pet.pace = .still
    event(.leftMouseDown,startStill);event(.leftMouseDragged,nearStill)
    precondition(surface.placement?.open==0)
    event(.leftMouseUp,nearStill);finish()
    pet.pace = .natural
    print("PASS live edge release before animation completes, plain snap while held and reduced motion")
    // A coalesced event can reach the opposite edge before the rotation is
    // finished. The timer must continue the journey into the new edge.
    if surface.isIdle {
        let from=handle(.left)
        let to=CGPoint(x:box.maxX-6,y:from.y)
        event(.leftMouseDown,from)
        event(.leftMouseDragged,to)
        let stamp=ProcessInfo.processInfo.systemUptime
        for n in 1...36 {panel.advanceEdge(at:stamp+Double(n)*0.02)}
        precondition(surface.placement?.edge == .right && surface.placement?.open==0)
        event(.leftMouseUp,to);finish()
        precondition(pet.edge == .right)
        print("PASS one continuous mouse press from left peek to right peek")
    }

    for height in [120.0,242,520] {
        pet.resize(height)
        for edge in PeekEdge.allCases {
            tucked(edge)
            let origin=panel.frame.origin, start=handle(edge)
            // Pull, reverse, and release before the detent.
            event(.leftMouseDown,start)
            event(.leftMouseDragged,inward(start,75,edge))
            panel.advanceEdge(at:ProcessInfo.processInfo.systemUptime+0.05)
            event(.leftMouseDragged,inward(start,8,edge))
            precondition(pet.lastPosition==origin)
            event(.leftMouseUp,inward(start,8,edge))
            finish()
            precondition(pet.edge==edge && hypot(panel.frame.minX-origin.x,panel.frame.minY-origin.y)<1.5)
            // Fast flick: no discontinuity across mouseUp. Settling catches up
            // independently of the input frequency.
            let pointer=inward(start,33,edge)
            event(.leftMouseDown,start)
            event(.leftMouseDragged,pointer)
            let before=surface.placement!
            event(.leftMouseUp,pointer)
            precondition(pet.edge==nil)
            if surface.isIdle {
                let after=surface.placement!
                precondition(before.focus==after.focus && before.angle==after.angle)
                let now=ProcessInfo.processInfo.systemUptime
                panel.advanceEdge(at:now+0.055)
                let step=surface.placement!
                precondition(step.open>before.open && step.open<1)
                if edge == .right {
                    // Re-grab before reaching the end pose.
                    let caught=step.screen(EdgePlacement.head)
                    event(.leftMouseDown,caught)
                    event(.leftMouseDragged,inward(caught,38,edge))
                    let moved=surface.placement!.screen(EdgePlacement.head)
                    precondition(hypot(moved.x-caught.x+38,moved.y-caught.y)<0.5)
                    event(.leftMouseUp,inward(caught,38,edge))
                }
            }
            finish()
            precondition(pet.edge==nil && abs(panel.frame.height-min(height,box.height*0.8)*1710/1435)<1.01)
        }
    }
    print("PASS AppKit down/drag/up, 4 edges × 3 sizes, reverse, fast flick, continuous release and second grab")
    pet.resize(242)
    tucked(.left)
    var start=handle(.left)
    event(.leftMouseDown,start);event(.leftMouseDragged,inward(start,50,.left))
    pet.resize(280)
    event(.leftMouseUp,inward(start,50,.left))
    precondition(pet.edge == .left && surface.placement == nil && pet.now == nil)
    precondition(abs(panel.frame.width-280*700/1435)<1.01 && pet.lastPosition==panel.frame.origin)
    start=handle(.left)
    pet.pace = .still
    event(.leftMouseDown,start);event(.leftMouseDragged,inward(start,60,.left))
    event(.leftMouseUp,inward(start,60,.left))
    precondition(pet.edge==nil && surface.placement==nil && pet.now==nil)
    pet.pace = .natural
    tucked(.left)
    start=handle(.left)
    event(.leftMouseDown,start);event(.leftMouseDragged,inward(start,60,.left))
    pet.peekEnabled=false
    event(.leftMouseUp,inward(start,60,.left))
    precondition(pet.edge==nil && surface.placement==nil && pet.now==nil)
    pet.peekEnabled=true
    print("PASS interrupted resize, reduced motion, edge disable and saved stable frame")

    // Finally let AppKit run the normal timer to completion. No synthetic
    // frame clock, no movement after mouseUp, and no application activation.
    pet.resize(242)
    tucked(.right)
    start=handle(.right)
    let target=inward(start,34,.right)
    event(.leftMouseDown,start)
    event(.leftMouseDragged,target)
    event(.leftMouseUp,target)
    let deadline=Date(timeIntervalSinceNow:1.25)
    while surface.placement != nil && Date()<deadline {
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02))
    }
    precondition(pet.edge==nil && surface.placement==nil && pet.lastPosition==panel.frame.origin)
    precondition(abs(panel.frame.height-242*1710/1435)<1.01)
    print("PASS AppKit timer reaches the full frame without further pointer events")
}
