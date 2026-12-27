import AppKit
import SwiftUI

@MainActor func checkCompanion() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("Darling-Checks-"+UUID().uuidString)
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    defer { try? fm.removeItem(at:root); UserDefaults.standard.removePersistentDomain(forName:"local.darling.test."+root.lastPathComponent) }
    let out = URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/v29/companion")
    try fm.createDirectory(at:out,withIntermediateDirectories:true)
    var calendar = Calendar(identifier:.gregorian)
    calendar.timeZone = TimeZone(identifier:"Asia/Shanghai")!
    let base = calendar.date(from:.init(year:2026,month:12,day:31,hour:10))!
    var options = CompanionOptions()
    options.local = true
    let memory = CompanionMemory(directory:root.appendingPathComponent("synthetic"))
    memory.configure(days:7,sources:[.codex,.antigravity],calendarEnabled:true,now:base.addingTimeInterval(-9000),calendar:calendar)
    func context(_ when:Date, _ items:[PlannerEntry] = [], _ work:[DarlingJob] = [], _ mode:HoverSchedule = .title) -> CompanionContext {
        CompanionContext(now:when,calendar:calendar,options:options,schedule:mode,entries:items,jobs:work)
    }
    func job(_ status:DarlingJobStatus, _ name:String = "02-Darling", _ n:Int = 1,
             when:Date? = nil, age:TimeInterval = 180, source:DarlingJobSource = .codex) -> DarlingJob {
        let stamp = when ?? base
        return DarlingJob(id:"thr_Example\(n)",turn:"turn_\(stamp.timeIntervalSince1970)",project:name,status:status,
                          updated:stamp,start:stamp.addingTimeInterval(-age),end:status.terminal ? stamp:nil,
                          duration:nil,conversation:"离线测试",source:source)
    }
    func answer(_ c:CompanionContext,_ cue:CompanionCue = .interact) -> CompanionReply? {
        var dialogue = CompanionDialogue()
        return dialogue.next(cue,context:c,memory:memory)
    }
    func test(_ expected:CompanionTopic,_ c:CompanionContext,_ cue:CompanionCue = .interact) -> CompanionReply {
        let result = answer(c,cue)
        precondition(result?.topic == expected,"expected \(expected), got \(String(describing:result?.topic))")
        return result!
    }
    var distinct = Set<String>()
    for topic in CompanionTopic.allCases {
        let variants = CompanionLines.options(topic)
        precondition(variants.count >= 5 && variants.filter{InteractionDialogue.face.contains($0.action)}.count >= 2)
        for phrase in variants {
            precondition(distinct.insert(phrase.text).inserted)
            precondition(!phrase.text.contains("API") && !phrase.text.contains("http"))
            for name in ["Darling",String(repeating:"嘻",count:10)] {
                let text = phrase.text.replacingOccurrences(of:"{time}",with:"23:59").replacingOccurrences(of:"{name}",with:name)
                let width = (text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:13.5,weight:.medium)]).width
                precondition(!text.contains("{") && width <= 211)
            }
        }
    }
    print("PASS \(CompanionTopic.allCases.count) local scenes and \(distinct.count) unique phrases, face-only gestures and short names")

    let event = PlannerEntry(title:"星图读书会",date:base.addingTimeInterval(35*60))
    let running = job(.running)
    let both = test(.beforeWorkEvent, context(base,[event],[running]))
    precondition(both.line.detail?.contains("星图读书会") == true && both.line.calendarDay == event.date)
    try renderHover(both.line,name:"both",into:out,action:both.action)
    let midnight = calendar.date(bySettingHour:23,minute:48,second:0,of:base)!
    var future = PlannerEntry(title:"新年讲座",date:midnight.addingTimeInterval(45*60))
    let tomorrow = test(.tomorrow,context(midnight,[future]))
    precondition(tomorrow.line.detail?.hasPrefix("明天 00:33") == true)
    try renderHover(tomorrow.line,name:"tomorrow",into:out,dark:true,action:tomorrow.action)
    let stripped = test(.soon,context(base,[event],[],.time))
    precondition(stripped.line.detail == "今天 10:35")
    future.link = URL(string:"codex://threads/thr_Fake")
    var privateEvent = context(midnight,[future])
    privateEvent.privateJobs = true
    precondition(test(.tomorrow,privateEvent).line.detail == "明天 00:33")
    var changed = CompanionDialogue()
    let original = context(base,[event])
    precondition(changed.next(.hover,context:original,memory:memory)?.line.calendarDay == event.date)
    precondition(changed.next(.hover,context:original,memory:memory)?.line.calendarDay == nil)
    var moved = event
    moved.date = moved.date.addingTimeInterval(1200)
    precondition(changed.next(.hover,context:context(base,[moved]),memory:memory)?.line.calendarDay == moved.date)
    var imminent = event
    imminent.date = base.addingTimeInterval(780)
    _ = test(.imminent,context(base,[imminent]),.proximity)
    imminent.offsets.insert(10)
    precondition(answer(context(base,[imminent]),.proximity) == nil)
    for n in 0..<6 {
        var avoid = event
        switch n {
        case 0: avoid.finished = [avoid.key(avoid.date)]
        case 1: avoid.offsets = []
        case 2: avoid.deferred = base
        case 3: avoid.notices = [.init(event:avoid.id,occurrence:avoid.date,trigger:base,snooze:base.addingTimeInterval(60))]
        case 4: avoid.delivered = ["once/0"]
        default: avoid.allDay = true
        }
        precondition(answer(context(base,[avoid]))?.line.calendarDay == nil)
    }
    var done = event
    done.finished = ["once"]
    let cleared = test(.allDone,context(base,[done]),.completion(done.id,done.date))
    try renderHover(cleared.line,name:"all-done",into:out,action:cleared.action)
    let task = PlannerEntry(title:"再看一页",date:base.addingTimeInterval(4500))
    _ = test(.completed,context(base,[done,task]),.completion(done.id,done.date))
    precondition(answer(context(base,[event]),.completion(done.id,done.date)) == nil)
    precondition(answer(context(base,[done],[],.off),.completion(done.id,done.date)) == nil)
    _ = test(.free,context(base))
    _ = test(.fullDay,context(base,(3...5).map{PlannerEntry(title:"小事",date:base.addingTimeInterval(Double($0)*3600))}))
    print("PASS year crossing, event/work link, time-only, hidden job title, snooze, upcoming alert, reschedule and completed/restored items")

    let ended = job(.ended,"星图",2)
    let mixed = test(.mixed,context(base,[],[ended,running]))
    precondition(mixed.line.detail == "1 轮结束 · 1 运行中" && mixed.line.opensWork && mixed.line.workID == nil)
    try renderHover(mixed.line,name:"mixed",into:out,edge:.right,dark:true,action:.wink)
    _ = test(.afterWork,context(base,[],[ended]))
    _ = test(.backToWork,context(base,[],[ended]),.arrival(base.addingTimeInterval(-60)))
    _ = test(.parallel,context(base,[],[running,job(.reviewing,"排版",3,source:.antigravity)]))
    let selfDev = test(.selfDev,context(base,[],[running]))
    precondition(selfDev.line.workID == running.id && selfDev.line.workSource == .codex)
    try renderHover(selfDev.line,name:"self",into:out,action:selfDev.action)
    _ = test(.math,context(base,[],[job(.thinking,"代数几何")]))
    _ = test(.writing,context(base,[],[job(.reviewing,"论文")]))
    _ = test(.coding,context(base,[],[job(.running,"Swift")]))
    _ = test(.failed,context(base,[],[job(.failed)]))
    _ = test(.waiting,context(base,[],[job(.waiting)]))
    _ = test(.ended,context(base,[],[ended,job(.unknown)]))
    var long = job(.running,"插画集",age:3901,source:.antigravity)
    _ = test(.longRun,context(base,[],[long]))
    long.observedTime = true
    _ = test(.working,context(base,[],[long]))
    var hidden = context(base,[],[running])
    hidden.privateJobs = true
    precondition(test(.working,hidden).line.detail == "Codex · 运行中")
    hidden.options.work = false
    precondition(answer(hidden)?.line.opensWork == false)
    precondition(answer(context(base,[],[job(.interrupted)]))?.line.opensWork == false)
    var events = CompanionDialogue()
    precondition(events.next(.job("running"),context:context(base,[],[running]),memory:memory) != nil)
    precondition(events.next(.job("waiting"),context:context(base.addingTimeInterval(24),[],[job(.waiting)]),memory:memory)?.topic == .waiting)
    print("PASS multi-source, work status, titles, quiet unknown/interrupted, trusted times only, self-dev and recall")

    memory.observe([running],now:base,calendar:calendar)
    memory.recordCompletion(done,occurrence:done.date,now:base,calendar:calendar)
    let day2 = calendar.date(byAdding:.day,value:1,to:base)!
    let day3 = calendar.date(byAdding:.day,value:2,to:base)!
    _ = test(.yesterdayDone,context(day2))
    _ = test(.lookingBack,context(day2,[],[job(.ended)]))
    _ = test(.earlierToday,context(base.addingTimeInterval(3600),[],[job(.ended)]))
    _ = test(.yesterday,context(day2,[],[job(.running,when:day2)]))
    _ = test(.changed,context(day2,[],[job(.running,"别的事",when:day2)]))
    _ = test(.revisit,context(day3,[],[job(.running,when:day3)]))
    memory.observe([job(.running,when:day2)],now:day2,calendar:calendar)
    let recalled = test(.familiar,context(day3,[],[job(.running,when:day3)]))
    try renderHover(recalled.line,name:"third-day",into:out,dark:true,action:recalled.action)
    memory.clear(now:day3)
    precondition(!memory.remembers(job(.ended),now:day3,calendar:calendar))
    print("PASS same-day, remembered completion, retrospective, changed project, revisit and familiar project")

    var chatter = CompanionDialogue()
    var bump = context(base)
    for want:CompanionTopic in [.free,.second,.third,.tease] {
        let choice = chatter.next(.interact,context:bump,memory:memory)
        precondition(choice?.topic == want)
    }
    bump.focus = true
    precondition(answer(bump,.idle) == nil && answer(bump,.hover) == nil)
    _ = test(.focus,bump,.interact)
    bump.focus = false
    bump.options.proactive = false
    precondition(answer(bump,.idle) == nil && answer(bump,.wake) == nil && answer(bump,.arrival(nil)) == nil)
    precondition(answer(bump,.interact) != nil)
    bump.options.local = false
    precondition(answer(bump,.interact) == nil)
    for personality in CompanionOptions.Personality.allCases {
        var consecutive = CompanionDialogue()
        var lastText:String?
        for i in 0..<140 {
            var input = context(base.addingTimeInterval(Double(i)),[],[],.off)
            input.options.personality = personality
            input.edge = PeekEdge.allCases[i%4]
            input.focus = i<30
            let reply = consecutive.next(.interact,context:input,memory:memory)!
            precondition(InteractionDialogue.face.contains(reply.action) && reply.line.text != lastText)
            lastText = reply.line.text
        }
    }
    var automatic = CompanionDialogue()
    precondition(automatic.next(.idle,context:context(base),memory:memory) != nil)
    precondition((1800...3600).contains(automatic.nextAside.timeIntervalSince(base)))
    precondition(automatic.next(.idle,context:context(base.addingTimeInterval(1780)),memory:memory) == nil)
    print("PASS four personalities, four edges, 560 repeated interactions, cooldown, focus, proactive opt-out, classic mode")
    try checkCompanionApp(root:root,out:out)
}

@MainActor private func checkCompanionApp(root:URL,out:URL) throws {
    let app = DarlingApp(directory:root,isolated:true)
    app.pet.visible = false
    app.connect()
    app.panel.alphaValue = 0
    app.pet.visible = true
    app.pet.hideFullScreen = false
    app.panel.sync()
    let c = app.companion
    let p = app.pet
    let win = app.buildWindow()
    win.alphaValue = 0
    win.ignoresMouseEvents = true
    app.show(.prefs)
    defer {app.closeOverlay(); app.panel.orderOut(nil); win.orderOut(nil); app.jobs.stop()}
    func wait(_ t:Double=0.31) {RunLoop.main.run(until:Date(timeIntervalSinceNow:t))}
    func grab(_ name:String) throws {
        wait()
        let view = win.contentView!
        view.layoutSubtreeIfNeeded()
        let bmp = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:bmp)
        try bmp.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name+".png"))
    }
    func click(_ x:Double,_ y:Double) {
        let v=win.contentView!
        let pt=v.convert(CGPoint(x:x,y:v.isFlipped ? y:v.bounds.height-y),to:nil)
        let t=ProcessInfo.processInfo.systemUptime
        func event(_ type:NSEvent.EventType)->NSEvent {
            localClickEvent(type,in:win,at:pt,time:t,count:1,queued:type == .leftMouseUp)
        }
        NSApp.postEvent(event(.leftMouseUp),atStart:true)
        win.sendEvent(event(.leftMouseDown))
        while let e=NSApp.nextEvent(matching:.leftMouseUp,until:Date(timeIntervalSinceNow:0.02),inMode:.default,dequeue:true) {
            if e.windowNumber == win.windowNumber {win.sendEvent(e)}
        }
        wait()
    }
    win.appearance = NSAppearance(named:.aqua)
    try grab("classic")
    precondition(!c.options.local && p.orbitScale == 0.70)
    precondition(!p.showMenuBarIcon && app.status == nil)
    click(884,406)
    precondition(p.showMenuBarIcon && app.status?.menu?.delegate === app)
    win.appearance = NSAppearance(named:.darkAqua)
    try grab("menu-bar-on-dark")
    click(884,406)
    precondition(!p.showMenuBarIcon && app.status == nil)
    win.appearance = NSAppearance(named:.aqua)
    wait()
    print("PASS Settings menu bar switch creates and removes the menu in light and dark appearances")
    click(766,148)
    precondition(c.options.mode == .model && c.chat.enabled)
    try grab("model")
    precondition(app.menu().items.contains(where: { $0.title == "和 02 聊天" }))
    app.orbit.onSelect?(.interact)
    wait()
    precondition(app.conversation?.isVisible == true && !c.chat.busy)
    click(558,148)
    precondition(c.options.mode == .local && !c.chat.enabled && app.conversation?.isVisible != true,"local mode button")
    try grab("local")
    c.options.nickname = "小糖"
    c.options.personality = .fond
    c.options.days = 3
    let newApp = DarlingApp(directory:root,isolated:true)
    precondition(newApp.companion.options == c.options)
    win.appearance = NSAppearance(named:.darkAqua)
    win.setContentSize(.init(width:850,height:565))
    try grab("local-dark")
    let now = Date()
    let note = PlannerEntry(title:"天文分享会",date:now.addingTimeInterval(3300))
    app.planner.save(note,now:now)
    p.hoverSchedule = .title
    var opened = 0
    app.planner.onShowCalendar = {opened += 1}
    func say() {app.speaker.interact(to:app.panel,planner:app.planner,jobs:app.jobs)}
    say()
    let line = app.speaker.window?.contentView as? HoverBubble
    precondition(line?.line.detail?.contains("天文分享会") == true)
    line?.activate?()
    precondition(opened == 1 && app.planner.selectedDay == note.date && app.planner.pending.isEmpty)
    p.play(nil)
    p.hoverSchedule = .off
    app.jobs.previewCards(showPanel:true)
    precondition(app.jobs.currentJobs(at:Date()).count == 4 && app.jobs.currentJobs(at:Date().addingTimeInterval(45)).isEmpty)
    say()
    precondition((app.speaker.window?.contentView as? HoverBubble)?.line.opensWork == true)
    app.jobs.hidden = true
    precondition(app.speaker.window == nil)
    p.play(.sleepy,at:ProcessInfo.processInfo.systemUptime-10)
    say()
    precondition(p.now?.isWake == true && app.speaker.window == nil)
    p.tick(p.start+p.now!.duration+0.001)
    precondition(app.speaker.window != nil)
    app.closeOverlay()
    app.jobs.stop()
    p.hoverSchedule = .time
    c.options.proactive = false
    app.planner.toggle(note.id,on:note.date)
    let file = root.appendingPathComponent("companion-memory-v1.json")
    precondition(FileManager.default.fileExists(atPath:file.path))
    c.forget()
    precondition(!FileManager.default.fileExists(atPath:file.path))
    app.planner.toggle(note.id,on:note.date)
    app.planner.toggle(note.id,on:note.date)
    precondition(FileManager.default.fileExists(atPath:file.path))
    click(300,147)
    precondition(!c.options.local && !FileManager.default.fileExists(atPath:file.path))
    precondition(app.planner.event(note.id)?.isDone(note.date) == true)
    print("PASS isolated SwiftUI mode selection, model window, saved options, linked date, job freshness, privacy, queued wake, memory clear, classic switch")
}
