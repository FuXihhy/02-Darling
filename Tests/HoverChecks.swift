import AppKit

@MainActor func checkHover(_ app: DarlingApp) throws {
    let prefs = UserDefaults(suiteName: "local.darling.test."+app.directory.lastPathComponent)!
    let pet = app.pet, surface = app.panel.surface
    precondition(pet.hoverTalk && pet.hoverSchedule == .time)
    pet.hoverTalk = false
    pet.hoverSchedule = .off
    let reload = PetControls(prefs)
    precondition(!reload.hoverTalk && reload.hoverSchedule == .off)
    pet.hoverTalk = true
    pet.hoverSchedule = .time
    var h = HeadHover()
    let point = CGPoint(x: 60, y: 60)
    for n in 0..<8 {
        precondition(h.sample(.init(x: 10*n, y: 60), at: Double(n)*0.2) == .none)
    }
    precondition(h.sample(point, at: 1.6) == .none)
    precondition(h.sample(point, at: 2.36) == .none)
    precondition(h.sample(point, at: 2.4) == .show)
    precondition(h.sample(nil, at: 2.6) == .none && h.sample(point, at: 2.7) == .none)
    precondition(h.sample(point, at: 7.3) == .fade)
    precondition(h.sample(point, at: 30) == .none)
    precondition(h.sample(nil, at: 31) == .none && h.sample(nil, at: 31.2) == .none)
    precondition(h.sample(point, at: 31.3) == .none && h.sample(point, at: 32.1) == .show)
    precondition(h.cancel() == .dismiss && h.sample(point, at: 40) == .none)
    print("PASS hover preference round trip, movement, dwell, exit grace, expiry, one per stay, cancel")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 8*3600)!
    let now = calendar.date(from: DateComponents(year: 2027, month: 12, day: 31, hour: 23, minute: 40))!
    var event = PlannerEntry(title: "  一起 \n看流星  ", date: now.addingTimeInterval(-86400+2400), cycle: .day)
    event.finished.insert(event.key(event.date))
    let excluded = [
        PlannerEntry(title: "静音", date: now.addingTimeInterval(120), offsets: []),
        PlannerEntry(title: "已完成", date: now.addingTimeInterval(60), finished: ["once"]),
        PlannerEntry(title: "过期", date: now.addingTimeInterval(-60)),
        PlannerEntry(title: "全天", date: now, allDay: true),
        PlannerEntry(title: "太远", date: now.addingTimeInterval(7201)),
        PlannerEntry(title: "延后", date: now.addingTimeInterval(600), deferred: now.addingTimeInterval(10)),
        PlannerEntry(title: "待处理", date: now.addingTimeInterval(30), notices: [
            PlannerNotice(event: UUID(), occurrence: now.addingTimeInterval(30), trigger: now, snooze: now.addingTimeInterval(60))])
    ]
    precondition(HoverConversation.upcoming(excluded, at: now, calendar: calendar) == nil)
    let events = excluded + [PlannerEntry(title: "稍后", date: now.addingTimeInterval(6600)), event]
    var dialogue = HoverConversation()
    func line(_ mode: HoverSchedule, _ seconds: Double = 0) -> HoverLine {
        dialogue.next(at: now.addingTimeInterval(seconds), entries: events, schedule: mode,
                      edge: nil, music: false, focusing: false, calendar: calendar)
    }
    let safe = line(.time)
    precondition(safe.text.contains("明天 00:20") && !safe.text.contains("流星") && safe.detail == nil)
    let greeting = line(.time, 10)
    precondition(greeting.symbol != "calendar" && line(.title, 20) != greeting)
    precondition(line(.off, 905).symbol != "calendar")
    let named = line(.title, 910)
    precondition(named.detail == "一起 看流星" && named.text.contains("明天 00:20"))
    print("PASS tomorrow, year rollover, repeat instance, opt-out, dedup, title privacy, pending, muted, completed, expired")

    let before = app.planner.entries
    let size = surface.bounds.size
    let head = CGPoint(x: size.width/2, y: size.height*0.29)
    let time = ProcessInfo.processInfo.systemUptime + 10
    surface.pause(false)
    func sample(_ t: Double, _ p: CGPoint, hit: Bool = true, pressed: Bool = false) {
        surface.sampleHover(p, landmark: surface.landmark(p), at: time+t, pressed: pressed, hit: hit)
    }
    let torso = CGPoint(x: head.x, y: size.height*0.7)
    sample(0, torso); sample(1, torso)
    sample(2, head, hit: false); sample(3, head, hit: false)
    sample(4, head, pressed: true); sample(5, head, pressed: true)
    precondition(app.speaker.window == nil)
    sample(6, head); sample(6.81, head)
    guard let bubble = app.speaker.window, let card = bubble.contentView as? HoverBubble else {
        preconditionFailure("Missing speech bubble in real desktop view")
    }
    precondition(bubble.isVisible && bubble.ignoresMouseEvents && !bubble.canBecomeKey && !bubble.canBecomeMain)
    precondition(bubble.level == app.panel.level && bubble.collectionBehavior == app.panel.collectionBehavior)
    precondition(before.isEmpty || (card.line.detail == nil && card.line.symbol == "calendar"))
    sample(7, head, pressed: true)
    precondition(!bubble.isVisible && app.speaker.window == nil)
    sample(8, torso); sample(8.2, torso)
    sample(15, head); sample(16, head)
    precondition(app.speaker.window != nil)
    pet.play(.wink)
    pet.play(nil)
    precondition(app.speaker.window != nil)
    surface.cancelStroke()
    precondition(app.speaker.window == nil)
    sample(17, torso); sample(17.2, torso)
    pet.play(.sleepy)
    sample(24, head); sample(25, head)
    precondition(app.speaker.window == nil && pet.now == .sleepy)
    pet.play(nil)
    sample(27, torso); sample(27.2, torso)
    pet.hoverTalk = false
    sample(30, head); sample(31, head)
    precondition(app.speaker.window == nil)
    pet.hoverTalk = true
    sample(32, head); sample(33, head)
    precondition(app.speaker.window != nil)
    surface.pause(true)
    precondition(app.speaker.window == nil)
    surface.pause(false)
    precondition(before == app.planner.entries)
    print("PASS native pet view → speaker, click-through, cancel on press/stroke/pause, no sleep wake, planner unchanged")

    let original = app.panel.frame
    let screen = app.panel.screen!.visibleFrame
    for (i, edge) in PeekEdge.allCases.enumerated() {
        pet.edge = edge
        app.panel.setFrame(edge.frame(center: .init(x: screen.midX, y: screen.midY), height: pet.height, in: screen), display: false)
        surface.pause(false)
        let pose = surface.currentPose()
        let point = CGPoint(x: 520, y: 295).applying(edge.transform(surface.bounds, pose: pose))
        let image = Illustration.shared.frame(pose: pose, size: surface.bounds.size, scale: 2)!
        let hit = Illustration.hit(image, at: point, in: surface.bounds)
        precondition(hit)
        let t = 50.0 + Double(i)*10
        sample(t, .zero, hit: false); sample(t+0.2, .zero, hit: false)
        sample(t+1, point, hit: hit); sample(t+1.82, point, hit: hit)
        precondition(app.speaker.window?.isVisible == true)
        pet.pass = true
        precondition(app.speaker.window == nil)
        pet.pass = false
    }
    pet.edge = nil
    app.panel.setFrame(original, display: false)
    print("PASS all four peek head transforms, rendered alpha hit, real speech panel, pass-through dismissal")
    // A window can be ordered onscreen with alpha 0 for its entire lifetime.
    // Check actual opacity and removal independently of the synthetic clock.
    surface.pause(true)
    let speaker = HoverSpeaker()
    func send(_ change: HeadHover.Change) {
        speaker.respond(change, to: app.panel, planner: app.planner, jobs: app.jobs)
    }
    send(.show)
    let fading = speaker.window!
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.32))
    precondition(fading.isVisible && fading.alphaValue > 0.99)
    send(.fade)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.27))
    precondition(!fading.isVisible && fading.alphaValue < 0.01)
    send(.show)
    let interrupted = speaker.window!
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
    send(.dismiss)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
    precondition(!interrupted.isVisible && interrupted.alphaValue < 0.01)
    surface.pause(false)
    print("PASS actual AppKit window alpha reaches one, fades to zero, disappears, and stays hidden after interruption")
    var context = HoverConversation()
    let song = context.next(at: now, entries: [], schedule: .off, edge: nil, music: true, focusing: false)
    precondition(song.symbol == "music.note")
    let quiet = context.next(at: now, entries: [], schedule: .off, edge: nil, music: true, focusing: true)
    precondition(quiet.symbol != "music.note")
    let maxSize = HoverBubble(.init(symbol: "calendar", text: "明天 09:00", detail: String(repeating:"好",count:15))).bounds.size
    var tested = 0, blocked = 0
    for (area, panelHeight) in [(CGRect(x: -1536, y: -70, width: 1440, height: 840), 280.0),
                                 (CGRect(x: 0, y: 28, width: 1280, height: 690), 118.0),
                                 (CGRect(x: 0, y: 28, width: 1280, height: 690), 432.0)] {
        for height in [120.0, 192, 242, 520] {
            let fullSize = CGSize(width: 1220*height/1435, height: 1710*height/1435)
            for edge in [nil] + PeekEdge.allCases.map({Optional($0)}) {
                for x in [area.minX, area.midX, area.maxX] {
                    for y in [area.minY, area.midY, area.maxY] {
                        let center = CGPoint(x: x, y: y)
                        let full = CGRect(x: min(area.maxX-fullSize.width,max(area.minX,x-fullSize.width/2)),
                                          y: min(area.maxY-fullSize.height,max(area.minY,y-fullSize.height/2)),
                                          width: fullSize.width, height: fullSize.height)
                        let petBox = edge?.frame(center: center, height: height, in: area) ?? full
                        let work = JobStore.floatingFrame(size: CGSize(width: 316, height: panelHeight), in: area, anchor: petBox, dragged: nil)
                        let dot = JobBubblePlacement(pet: petBox, panel: work, workArea: area).frame
                        for blocks in [[], [dot], [dot, work]] {
                            let r = HoverPlacement(pet: petBox, edge: edge, size: maxSize, area: area, avoiding: blocks).frame
                            precondition(area.contains(r))
                            let face = edge == nil ? CGRect(x: petBox.minX + petBox.width*0.16,
                                  y: petBox.maxY-petBox.height*0.455,width:petBox.width*0.68,height:petBox.height*0.33) : petBox
                            if (blocks + [face]).contains(where: { r.insetBy(dx: 8, dy: 8).intersects($0) }) {
                                if blocked < 3 {print("Overlap:", edge as Any, petBox, blocks, r)}
                                blocked += 1
                            }
                            tested += 1
                        }
                    }
                }
            }
        }
    }
    print("Hover placement matrix",tested,"overlaps",blocked)
    let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Preview/20")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    try renderHover(.init(symbol:"heart.fill", text:"你一来，我就开心了。"), name: "hello", into: output)
    try renderHover(named, name: "calendar", into: output, dark: true)
    try renderHover(safe, name: "peek", into: output, edge: .left)
    try renderHover(song,name:"music",into:output,edge:.right,dark:true)
    precondition(blocked == 0)
}

@MainActor private func renderHover(_ line: HoverLine, name: String, into folder: URL,
                                    edge: PeekEdge? = nil, dark: Bool = false) throws {
    let canvas = CGRect(x: 0, y: 0, width: edge == nil ? 380 : 430, height: edge == nil ? 390 : 220)
    let pet = edge?.frame(center: CGPoint(x: 0, y: canvas.midY), height: 228, in: canvas) ??
        CGRect(x: canvas.midX-103, y: 10, width: 206, height: 289)
    let view = HoverBubble(line)
    let layout = HoverPlacement(pet: pet, edge: edge, size: view.bounds.size, area: canvas, avoiding: [])
    view.side = layout.side
    view.tail = layout.tail
    view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let context = CGContext(data:nil,width:Int(canvas.width)*2,height:Int(canvas.height)*2,bitsPerComponent:8,
                            bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x:2,y:2)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    NSGradient(starting: dark ? .init(white:0.13,alpha:1) : .init(srgbRed:0.98,green:0.94,blue:0.9,alpha:1),
               ending: dark ? .init(srgbRed:0.29,green:0.23,blue:0.32,alpha:1) :
                   .init(srgbRed:0.93,green:0.81,blue:0.83,alpha:1))!.draw(in: canvas, angle: 49)
    let pose = PetPose(time: 2, headset: name == "music", edge: edge)
    context.draw(Illustration.shared.frame(pose: pose, size: pet.size, scale: 2)!, in: pet)
    context.translateBy(x:layout.frame.minX, y:layout.frame.maxY)
    context.scaleBy(x:1, y:-1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:true)
    view.draw(view.bounds)
    NSGraphicsContext.restoreGraphicsState()
    let image = NSBitmapImageRep(cgImage:context.makeImage()!)
    try image.representation(using:.png, properties:[:])!.write(to:folder.appendingPathComponent(name+".png"))
}
