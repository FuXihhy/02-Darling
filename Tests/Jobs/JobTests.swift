import Foundation
import SQLite3
import AppKit
import SwiftUI

func exec(_ file: URL, _ sql: String) {
    var db: OpaquePointer?
    precondition(sqlite3_open(file.path, &db) == SQLITE_OK)
    defer { sqlite3_close(db) }
    if sqlite3_exec(db,sql,nil,nil,nil) != SQLITE_OK { fatalError(String(cString: sqlite3_errmsg(db))) }
}

@main
private struct JobTests {
    @MainActor static func main() {
        // Use the AppKit run loop while awaiting the actor. This lets the
        // offscreen control test pump the application's private event queue.
        setbuf(stdout, nil)
        Task { @MainActor in
            do { try await run(); exit(0) }
            catch { print("Failed to verify project activity"); exit(1) }
        }
        while true { RunLoop.main.run(until:Date().addingTimeInterval(0.2)) }
    }

    @MainActor static func run() async throws {
        if CommandLine.arguments.contains("--antigravity-summary") {
            let rows = try AntigravityJobIndex.local.snapshot()
            print("Antigravity read-only • rows", rows.count,
                  "named", rows.filter { $0.conversation != nil }.count,
                  "with workspace", rows.filter { $0.project != "未分组" }.count,
                  "running", rows.filter { $0.status.active }.count,
                  "ended", rows.filter { $0.status == .ended }.count)
            return
        }
        if CommandLine.arguments.contains("--local-summary") {
            let rows = try DarlingJobIndex.local.snapshot()
            let named = rows.filter { $0.conversation != nil && $0.label(hidden: false) == $0.conversation }.count
            print("Local read-only index • rows", rows.count, "conversation names", named,
                  "project or work folder", rows.filter { $0.project != "未分组" }.count)
            return
        }
        checkWorkSignals()
        let ui = CommandLine.arguments.contains("--ui-test")
        if ui {
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.prohibited)
            NSApp.appearance = NSAppearance(named: .aqua)
            NSApp.finishLaunching()
            checkCountInk()
        }
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("darling-job-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:base, withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:base) }
        let index = DarlingJobIndex(home:base)
        let state = base.appendingPathComponent("state_5.sqlite")
        let hist = base.appendingPathComponent("thread_history_1.sqlite")
        let now = Date()
        let t = Int(now.timeIntervalSince1970)
        let a = "01aaa111-0000-4000-b000-123451234567"
        let b = "thr_pending_test1"
        let c = "thr_incomplete"
        let d = "thr_old_job"
        let e = "thr_ended"
        let f = "thr_failed"
        let g = "thr_interrupted"
        let h = "thr_empty"
        let labels = [a,b,c,d,e,f,g,h]
        do { _ = try index.snapshot(); fatalError("missing files should never be created") }
        catch DarlingJobIndexError.absent { }
        let empty = try FileManager.default.contentsOfDirectory(atPath:base.path)
        precondition(empty.isEmpty)
        let bad = ["new","../settings","foo/?bar","thr_foo?foo=bar","thr_ 12","thr_x\n","thr_x%2f"]
        precondition(bad.allSatisfy { !DarlingJob.validID($0) })
        exec(state, """
            CREATE TABLE threads(id TEXT PRIMARY KEY, archived INTEGER, updated_at INTEGER, project_id TEXT, attached_thread_parent_id TEXT);
            CREATE TABLE projects(id TEXT PRIMARY KEY, name TEXT);
            CREATE TABLE thread_spawn_edges(child_thread_id TEXT PRIMARY KEY);
            INSERT INTO projects VALUES ('p1','本地资料'), ('p2','临时项目');
            INSERT INTO threads VALUES ('thr_archived',1,\(t),'p1',NULL), ('thr_child',0,\(t),'p1','\(a)'),
                ('thr_agent',0,\(t),'p2',NULL), ('new',0,\(t),'p2',NULL);
            INSERT INTO thread_spawn_edges VALUES ('thr_agent');
            """ + labels.enumerated().map { i, id in
              "INSERT INTO threads VALUES ('\(id)',0,\(t),'p\(i%2+1)',NULL);"
            }.joined())
        exec(hist,"""
            CREATE TABLE thread_turns(thread_id TEXT, turn_id TEXT, status TEXT, rollout_ordinal INT, started_at INT, completed_at INT, duration_ms INT);
            CREATE UNIQUE INDEX timeline ON thread_turns(thread_id,rollout_ordinal);
            CREATE TABLE thread_items(thread_id TEXT, turn_id TEXT, item_type TEXT, rollout_ordinal INT, created_at_ms INT, completed_at_ms INT);
            INSERT INTO thread_turns VALUES
             ('\(a)','past','failed',9,\(t-41),\(t-20),21000),
             ('\(a)','current','inProgress',10,\(t-14),NULL,NULL),
             ('\(b)','pending','inProgress',1,\(t-120),NULL,NULL),
             ('\(c)','unsupported','invented',1,\(t-10),NULL,NULL),
             ('\(d)','stale','inProgress',1,\(t-2000),NULL,NULL),
             ('\(e)','done','completed',1,\(t-60),\(t),60000),
             ('\(f)','error','failed',1,\(t-600),\(t-500),100000),
             ('\(g)','halting','interrupted',1,\(t-140),\(t-100),NULL);
            INSERT INTO thread_items VALUES
             ('\(a)','current','reasoning',11,\((t-5)*1000),NULL),
             ('\(b)','pending','requestUserInput',1,\((t-45)*1000),NULL);
            """)
        // Old project-only schema, then metadata-only fallback, then renamed conversations.
        let legacy = try index.snapshot(now: now)
        precondition(legacy.allSatisfy { $0.conversation == nil && !$0.label(hidden:false).contains($0.id.suffix(6)) })
        let sessionIndex = base.appendingPathComponent("session_index.jsonl")
        try """
        {"id":"\(b)","thread_name":"旧标题"}
        {"id":"\(a)","thread_name":"旧名称"}
        {"id":"\(b)","thread_name":"确认下一次发布时间"}
        {"id":"\(b)","thread_name":
        """.write(to:sessionIndex, atomically:true, encoding:.utf8)
        let fallback = try index.snapshot(now:now)
        precondition(fallback.first { $0.id == b }?.conversation == "确认下一次发布时间")
        exec(state,"""
            ALTER TABLE threads ADD COLUMN name TEXT;
            ALTER TABLE threads ADD COLUMN title TEXT DEFAULT '不应作为标题的聊天正文';
            ALTER TABLE threads ADD COLUMN cwd TEXT DEFAULT '/Users/demo/Desktop/项目空间';
            UPDATE threads SET name='  检查周末活动  的提醒时间  ' WHERE id='\(a)';
            UPDATE threads SET name='  ',project_id=NULL WHERE id='\(b)';
            UPDATE threads SET name='\(c)',cwd='/Users/demo',project_id=NULL WHERE id='\(c)';
            UPDATE threads SET name='整理本周的阅读笔记' WHERE id='\(e)';
            UPDATE threads SET name='核对活动海报文案' WHERE id='\(g)';
            UPDATE threads SET name='预览图与桌面便签，验证长名称在小窗口中能保留足够的可读信息并通过悬停查看完整标题' WHERE id='\(f)';
            """)
        let before = try [state,hist].map { try Data(contentsOf:$0) }
        let jobs = try index.snapshot(now:now)
        let after = try [state,hist].map { try Data(contentsOf:$0) }
        precondition(before == after)
        precondition(jobs.count == labels.count)
        precondition(jobs.first { $0.id == a }?.label(hidden:false) == "检查周末活动 的提醒时间")
        precondition(jobs.first { $0.id == b }?.projectName(hidden:false) == "项目空间")
        precondition(jobs.first { $0.id == c }?.label(hidden:false) == "未命名对话")
        precondition(jobs.first { $0.id == d }?.label(hidden:false) == "临时项目 · 未命名对话")
        for item in jobs {
            precondition(item.source == .codex && item.openTitle == "返回 Codex 会话")
            precondition(item.projectName(hidden:true) == nil && item.help(hidden:true) == "已隐藏的对话 · 打开 Codex 会话")
            precondition(!item.help(hidden:false).contains("聊天正文") && !item.help(hidden:false).contains("/Users/"))
            precondition(!item.help(hidden:false).contains(item.id.suffix(6)))
        }
        print("PASS SQLite conversation names, session index fallback, project/folder fallback, no transcript or identifier labels")
        precondition(jobs.first(where: { $0.id==a })?.status == .thinking)
        precondition(jobs.first(where: { $0.id==b })?.status == .waiting)
        precondition(jobs.first(where: { $0.id==a })?.link?.absoluteString == "codex://threads/\(a)")
        precondition(jobs.first(where: { $0.id==e })?.elapsed(now:now) == "01:00")
        precondition(jobs.first(where: { $0.id==g })?.elapsed(now:now) == "00:40")
        precondition(jobs.filter { $0.status == .unknown }.count == 3)
        var changes = DarlingJobChanges()
        precondition(changes.receive(jobs,now:now) == nil)
        precondition(changes.receive(jobs,now:now) == nil)
        let store = JobStore(directory:base,index:index)
        precondition(!store.enabled && store.jobs.isEmpty && !store.hidden && store.floating && store.retention == 5)
        let oldDir=base.appendingPathComponent("oldDir")
        try FileManager.default.createDirectory(at:oldDir,withIntermediateDirectories:true)
        try Data(#"{"enabled":false,"hidden":false,"floating":true,"retention":5}"#.utf8)
            .write(to:oldDir.appendingPathComponent("job-display-v1.json"))
        let old=JobStore(directory:oldDir,index:index)
        precondition(!old.collapsed && !old.anyEnabled && !old.antigravityEnabled && old.floating && !old.hidden)
        precondition(WorkSignal(jobs.filter{$0.status == .failed}) == .failed)
        precondition(WorkSignal(jobs.filter{$0.status == .interrupted}) == .paused)
        let prefs = base.appendingPathComponent("job-display-v1.json")
        precondition(!FileManager.default.fileExists(atPath:prefs.path))
        store.suppressOverlay = !ui
        var events = [String]()
        var reminders = [(String,Date,URL?,Set<Int>)]()
        store.onEvent = { events.append($0) }
        store.onReminder = { reminders.append(($0,$1,$2,$3)) }
        store.enabled = true
        for _ in 0..<100 where store.updated == nil { try await Task.sleep(for:.milliseconds(20)) }
        precondition(store.activeCount == 1 && store.waitingCount == 1)
        precondition(store.foreground.map(\.id) == [b,e,g,a] && store.completedCount == 1)
        let instant = Date(timeIntervalSince1970:TimeInterval(t))
        precondition(store.remainingSeconds(for:store.foreground[1],at:instant) == 300)
        precondition(store.remainingSeconds(for:store.foreground[2],at:instant) == 200)
        precondition(store.remainingSeconds(for:store.foreground[2],at:instant.addingTimeInterval(201)) == 0)
        precondition(store.remainingSeconds(for:store.foreground[1],at:instant.addingTimeInterval(201)) == 99)
        store.retention = 0
        precondition(store.foreground.map(\.id) == [b,a])
        store.retention = 5
        precondition(store.foreground.map(\.id) == [b,e,g,a])
        print("PASS waiting first, pinned cards sorted by end time, independent expiry and immediate reordering")
        precondition(events.isEmpty)
        store.remind(store.jobs.first { $0.id == e }!,.later)
        precondition(reminders.first?.2?.absoluteString == "codex://threads/\(e)")
        precondition(reminders.first!.0 == "查看「整理本周的阅读笔记」")
        precondition(reminders.first!.3 == [0])
        precondition(abs(reminders.first!.1.timeIntervalSinceNow-1800) < 3)
        let ended = store.jobs.first { $0.id == e }!
        precondition(!store.remind(ended, .later) && reminders.count == 1)
        precondition(!store.remind(ended, at: now.addingTimeInterval(-60)) && reminders.count == 1)
        store.canAddReminder = { false }
        let manual = now.addingTimeInterval(7200)
        precondition(!store.remind(ended, at: manual) && reminders.count == 1)
        store.canAddReminder = { true }
        store.hidden = true
        for invalid: Set<Int> in [[], [-1], [120], [0, 1440]] {
            precondition(!store.remind(ended, at: manual, offsets: invalid) && reminders.count == 1)
        }
        precondition(store.remind(ended, at: manual, offsets: [17,60]) && reminders.count == 2)
        precondition(reminders.last?.3 == [17,60])
        precondition(reminders.last?.1 == manual && reminders.last?.2 == ended.link)
        precondition(!reminders.last!.0.contains("阅读笔记") && !reminders.last!.0.contains("本地资料"))
        store.hidden = false
        precondition(store.jobs.filter(DarlingJobFilter.active.includes).map(\.id) == [a])
        precondition(store.jobs.filter(DarlingJobFilter.waiting.includes).map(\.id) == [b])
        precondition(store.jobs.filter(DarlingJobFilter.ended.includes).count == 3)
        precondition(DarlingJobFilter.all.apply(to: jobs, project:nil, query:" 阅读笔记 ", hidden:false).map(\.id) == [e])
        precondition(DarlingJobFilter.waiting.apply(to: jobs, project:nil, query:"项目空间", hidden:false).map(\.id) == [b])
        precondition(DarlingJobFilter.all.apply(to: jobs, project:"临时项目", query:"阅读笔记", hidden:false).isEmpty)
        precondition(DarlingJobFilter.all.apply(to: jobs, project:"临时项目", query:"阅读笔记", hidden:true).count == jobs.count)
        print("PASS separate pending and running filters, default and custom reminders, empty, past, blocked and repeated taps")
        if ui {
            try await panelChecks(store)
            let pendingStore = JobStore(directory:base.appendingPathComponent("pending-questions"),index:index)
            pendingStore.petFrame = { CGRect(x:400,y:180,width:200,height:280) }
            pendingStore.previewCards(showPanel:true, pendingQuestions:2)
            try await observe("parallel questions, running and finished") {
                pendingStore.testingBubble?.isVisible == true && pendingStore.testingPanel?.isVisible == true
            }
            let pendingSignals = WorkSignals(pendingStore.foreground)
            precondition(pendingSignals.active == 2 && pendingSignals.ended == 2 && pendingSignals.waiting == 2)
            precondition(pendingStore.visibleCards.first?.pendingQuestions == 2)
            precondition(pendingStore.activeCount == 2 && pendingStore.waitingCount == 2 && pendingStore.completedCount == 2)
            precondition(pendingStore.testingBubble?.frame.size == CGSize(width:64,height:49))
            try export(pendingStore.testingBubble!,as:"jobs-bubble-async")
            try export(pendingStore.testingPanel!,as:"jobs-panel-async")
            let dest=ProcessInfo.processInfo.environment["DARLING_TEST_EXPORT"]
            if let out = ProcessInfo.processInfo.environment["DARLING_TEST_PANEL"] ?? dest.map({ $0+"/jobs-panel.png" }) {
                let preview = JobStore(directory:base.appendingPathComponent("panel"),index:index)
                let visible=NSScreen.main!.visibleFrame
                preview.petFrame = { CGRect(x:visible.midX-100,y:visible.midY-140,width:200,height:280) }
                preview.previewCards(showPanel:true)
                try await Task.sleep(for:.milliseconds(300))
                guard let panel = preview.testingPanel, let content = panel.contentView else {
                    throw NSError(domain:"Missing preview panel",code:1)
                }
                try exportThought(preview)
                try export(preview.testingBubble!,as:"jobs-bubble-mixed")
                precondition(WorkSignals(preview.foreground).showsDone)
                precondition(WorkSignal(preview.foreground) == .working)
                content.layoutSubtreeIfNeeded()
                let bitmap = content.bitmapImageRepForCachingDisplay(in:content.bounds)!
                content.cacheDisplay(in:content.bounds,to:bitmap)
                let file = URL(fileURLWithPath:out)
                try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
                try bitmap.representation(using:.png,properties:[:])!.write(to:file)
                print("PASS exported transparent panel",content.bounds.size)
                preview.stop()
            }
            if let out = ProcessInfo.processInfo.environment["DARLING_TEST_EXPORT"] {
                let target = URL(fileURLWithPath:out, isDirectory:true)
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                func capture<V:View>(_ content: V, _ width:CGFloat, _ height:CGFloat, _ name:String) throws {
                    let frame = NSRect(x:0,y:0,width:width,height:height)
                    let win = NSWindow(contentRect:frame,styleMask:.borderless,backing:.buffered,defer:false)
                    win.isReleasedWhenClosed = false
                    let view = NSHostingView(rootView:content.frame(width:width,height:height).background(Color(nsColor:.windowBackgroundColor)))
                    win.contentView = view
                    win.setContentSize(frame.size)
                    view.layoutSubtreeIfNeeded()
                    view.displayIfNeeded()
                    let body = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
                    view.cacheDisplay(in:view.bounds,to:body)
                    try body.representation(using:.png,properties:[:])!.write(to:target.appendingPathComponent(name+".png"))
                    win.contentView = nil
                    win.close()
                }
                try capture(JobsView(store:pendingStore),650,500,"jobs-page-async")
                try capture(JobsView(store:store),650,500,"jobs-on")
                let fresh = JobStore(directory:base.appendingPathComponent("fresh"),index:index)
                try capture(JobsView(store:fresh),650,500,"jobs-off")
                store.hidden = true
                try capture(JobsView(store:store),650,500,"jobs-private")
                store.hidden = false
                let editor=JobReminderEditor(store:store,job:ended)
                let size=NSHostingView(rootView:editor).fittingSize
                precondition(size.width <= 311 && size.height <= 580)
                try capture(editor,size.width,size.height,"jobs-reminder")
            }
            pendingStore.stop()
            let view = NSHostingView(rootView:JobsView(store:store).frame(width:650,height:500))
            view.frame = NSRect(x:0,y:0,width:650,height:500)
            view.layoutSubtreeIfNeeded()
            precondition(view.fittingSize.width <= 651)
            try await pageChecks(store)
        }
        exec(state,"UPDATE threads SET name='已改名的阅读笔记' WHERE id='\(e)';")
        store.refresh()
        for _ in 0..<100 where store.jobs.first(where: { $0.id == e })?.conversation != "已改名的阅读笔记" {
            try await Task.sleep(for:.milliseconds(20))
        }
        precondition(store.jobs.first(where: { $0.id == e })?.conversation == "已改名的阅读笔记" && events.isEmpty)
        print("PASS conversation rename reflected without spurious event")
        exec(hist,"UPDATE thread_turns SET status='completed',completed_at=\(Int(Date().timeIntervalSince1970)) WHERE turn_id='current';")
        let second = try index.snapshot()
        precondition(changes.receive(second,now:now) == "completed")
        precondition(changes.receive(second,now:now) == nil)
        store.refresh()
        for _ in 0..<100 where events.isEmpty { try await Task.sleep(for:.milliseconds(20)) }
        precondition(events == ["completed"])
        store.refresh()
        store.enabled = false
        try await Task.sleep(for:.milliseconds(100))
        precondition(store.jobs.isEmpty && store.updated == nil && store.notice == nil)
        let disabled = JobStore(directory:base,index:index)
        precondition(!disabled.enabled && !disabled.hidden && disabled.floating)
        disabled.suppressOverlay = !ui
        disabled.enabled = true
        disabled.hidden = true
        disabled.floating = false
        disabled.collapsed = true
        disabled.retention = 1
        disabled.stop()
        let saved = try JSONSerialization.jsonObject(with:Data(contentsOf:prefs)) as! [String:Any]
        precondition(Set(saved.keys) == ["enabled","antigravityEnabled","hidden","floating","retention","collapsed"])
        precondition(saved["antigravityEnabled"] as? Bool == false)
        let restored = JobStore(directory:base,index:index)
        precondition(restored.enabled && restored.hidden && !restored.floating && restored.retention == 1 && restored.collapsed)
        restored.collapsed = false
        for _ in 0..<100 where restored.updated == nil { try await Task.sleep(for:.milliseconds(20)) }
        precondition(restored.jobs.count == labels.count)
        restored.suppressOverlay = !ui
        restored.hidden = false
        restored.floating = true
        if ui { try await expiryChecks(restored, history: hist) }
        restored.enabled = false
        let fresh = JobStore(directory:base,index:index)
        precondition(!fresh.enabled && !fresh.hidden && fresh.floating)
        print("PASS old defaults, restored opt-in and display toggles, only settings serialized, explicit disconnect persists")
        exec(hist,"DROP TABLE thread_turns;")
        do { _ = try index.snapshot(); fatalError("unsupported schema") }
        catch DarlingJobIndexError.incompatible { }
        store.enabled = true
        for _ in 0..<100 where store.issue == nil { try await Task.sleep(for:.milliseconds(20)) }
        precondition(store.issue != nil && store.jobs.isEmpty && events.count == 1)
        store.stop()
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT:0)!
        let atNight = calendar.date(from:DateComponents(year:2026,month:12,day:31,hour:22))!
        precondition(DarlingJobDelay.evening.date(now:atNight,calendar:calendar) == nil)
        let next = DarlingJobDelay.tomorrow.date(now:atNight,calendar:calendar)!
        precondition(calendar.component(.year, from:next) == 2027 && calendar.component(.hour,from:next) == 9)
        try await AntigravityTests.run(in: base.appendingPathComponent("both-sources"))
        try CodexFamilyTests.run(in: base.appendingPathComponent("codex-families"))
        print("Jobs OK • isolated SQLite, projection status, history filtering, links, reminders, closure and deduplication")
    }

    @MainActor
    private static func click(_ window:NSWindow,x:CGFloat,y:CGFloat) {
        let p=CGPoint(x:x,y:window.frame.height-y)
        let t=ProcessInfo.processInfo.systemUptime
        NSApp.postEvent(localClickEvent(.leftMouseUp,in:window,at:p,time:t),atStart:true)
        window.sendEvent(localClickEvent(.leftMouseDown,in:window,at:p,time:t,queued:false))
        while let e=NSApp.nextEvent(matching:.leftMouseUp,until:.distantPast,inMode:.default,dequeue:true) {
            if e.windowNumber==window.windowNumber {window.sendEvent(e)}
        }
    }

    @MainActor private static func export(_ win:NSWindow,as name:String) throws {
        guard let dest=ProcessInfo.processInfo.environment["DARLING_TEST_EXPORT"],
              let view=win.contentView else {return}
        view.layoutSubtreeIfNeeded()
        let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:rep)
        let dir=URL(fileURLWithPath:dest,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name+".png"))
    }

    /// Composite our own offscreen views over the *current* ArtCheck preview.
    /// Use the same screen geometry and timed trajectory as the two live panels.
    /// Never sample the user's screen or a real conversation.
    @MainActor private static func exportThought(_ store:JobStore) throws {
        guard let path=ProcessInfo.processInfo.environment["DARLING_TEST_EXPORT"],
              let panel=store.testingPanel, let dot=store.testingBubble,
              let portrait=NSImage(contentsOfFile:"Preview/pet.png") else {return}
        let output=URL(fileURLWithPath:path,isDirectory:true)
        func capture(_ window:NSWindow) -> NSImage {
            let view=window.contentView!
            view.layoutSubtreeIfNeeded()
            let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:bitmap)
            let image=NSImage(size:view.bounds.size)
            image.addRepresentation(bitmap)
            return image
        }
        let work=capture(panel),thought=capture(dot)
        let sample=NSSize(width:580,height:434)
        let area=CGRect(origin:.zero,size:sample)
        let player=CGRect(x:22,y:105,width:206,height:289)
        let destination=JobStore.floatingFrame(size:work.size,in:area,anchor:player,dragged:nil)
        let source=JobBubblePlacement(pet:player,panel:destination,workArea:area)
        precondition(!destination.intersects(source.frame) && source.tail.left && !source.tail.up)
        func grid(name:String,ms:[Int],cols:Int,scale:CGFloat) throws {
            let rows=ms.count/cols
            let width=sample.width*CGFloat(cols),height=sample.height*CGFloat(rows)
            let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(width*scale),pixelsHigh:Int(height*scale),
                                     bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
                                     colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            rep.size=NSSize(width:width,height:height)
            let ctx=NSGraphicsContext(bitmapImageRep:rep)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current=ctx
            ctx.imageInterpolation = .high
            let bg=NSGradient(starting:NSColor(srgbRed:0.99,green:0.953,blue:0.94,alpha:1),
                              ending:NSColor(srgbRed:0.925,green:0.89,blue:0.90,alpha:1))!
            for (i,time) in ms.enumerated() {
                NSGraphicsContext.saveGraphicsState()
                ctx.cgContext.translateBy(x:sample.width*CGFloat(i%cols),y:sample.height*CGFloat(rows-1-i/cols))
                bg.draw(in:area.insetBy(dx:2,dy:2),angle:35)
                let step=JobFold(cards:destination,bubble:source.frame,progress:1-Double(time)/265)
                portrait.draw(in:player)
                thought.draw(in:source.frame)
                work.draw(in:step.frame,from:.zero,operation:.sourceOver,fraction:step.opacity)
                if rows>1 {
                    let label=String(format:"%03d ms",time) as NSString
                    label.draw(at:CGPoint(x:38,y:35),withAttributes:[
                        .font:NSFont.monospacedDigitSystemFont(ofSize:17,weight:.medium),
                        .foregroundColor:NSColor(srgbRed:0.43,green:0.31,blue:0.37,alpha:1)])
                }
                NSGraphicsContext.restoreGraphicsState()
            }
            NSGraphicsContext.restoreGraphicsState()
            try rep.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name+".png"))
        }
        try grid(name:"jobs-work",ms:[0],cols:1,scale:2)
        try grid(name:"jobs-fold",ms:[0,65,112,152,190,265],cols:3,scale:1)
        print("PASS exported thought, work panel and fold trajectory beside the current ArtCheck pet")
    }

    // Snapshotting starts on a later pass. Check the actual animation phase
    // rather than assuming that the click and first frame are simultaneous.
    @MainActor static func observe(_ stage:String, within limit:Double = 1.25, _ ready:() -> Bool) async throws {
        let start = ProcessInfo.processInfo.systemUptime
        while !ready() && ProcessInfo.processInfo.systemUptime - start < limit {
            try await Task.sleep(for:.milliseconds(8))
        }
        precondition(ready(), "Missing work panel state " + stage)
        print("Observed",stage,"after",Int((ProcessInfo.processInfo.systemUptime - start)*1000),"ms")
    }

    @MainActor static func panelChecks(_ store: JobStore) async throws {
        let area=NSScreen.main!.visibleFrame
        var anchor:CGRect?=CGRect(x:area.midX-102,y:area.midY-145,width:205,height:288)
        var level:NSWindow.Level = .normal
        store.petFrame={anchor}
        store.petLevel={level}
        store.testingOverlay.reduceMotion=false
        store.followPetIfNeeded()
        try await Task.sleep(for:.milliseconds(220))
        guard let panel=store.testingPanel,let dot=store.testingBubble else {fatalError("no project window")}
        let expanded=panel.frame
        print("Expanded",expanded.size,"bubble",dot.frame.size)
        precondition(expanded.width==316 && expanded.height <= 500)
        precondition(panel.title=="02の仕事" && panel.isVisible && panel.alphaValue==0 && panel.ignoresMouseEvents)
        precondition(!panel.canBecomeMain && !panel.canBecomeKey && panel.level == .floating)
        precondition(dot.isVisible && dot.level == .normal && !dot.canBecomeKey && !dot.canBecomeMain)
        precondition(dot.frame.size==JobBubblePlacement.size && !panel.frame.intersects(dot.frame))
        precondition(WorkSignal(store.foreground) == .waiting)
        precondition(WorkSignals(store.foreground).showsDone)
        try export(dot,as:"jobs-bubble-waiting")
        click(panel,x:264,y:27)
        try await observe("fold in progress") {
            guard let view=store.testingOverlay.flight else {return false}
            return (0.05...0.94).contains(store.testingOverlay.testProgress) &&
                view.frame.width < expanded.width && view.frame.width>24
        }
        precondition(store.collapsed && !panel.isVisible && dot.isVisible)
        guard let flight=store.testingOverlay.flight else {fatalError("missing transition")}
        precondition(flight.ignoresMouseEvents && flight.frame.width < expanded.width && flight.frame.width>24)
        try await observe("fold complete") {store.testingOverlay.flight==nil && !panel.isVisible}
        precondition(!panel.isVisible && dot.isVisible && store.testingOverlay.flight==nil)
        click(dot,x:32,y:20)
        try await observe("unfold complete") {store.testingOverlay.flight==nil && panel.isVisible}
        precondition(!store.collapsed && panel.isVisible && panel.frame==expanded)
        print("PASS click the header to fold into a 64 × 49 thought, click thought to expand, detached nonblocking flight")
        click(dot,x:32,y:20)
        try await observe("intermediate fold before reversal") {
            store.testingOverlay.flight != nil && (0.25...0.72).contains(store.testingOverlay.testProgress)
        }
        let before=store.testingOverlay.testProgress
        guard let preview=store.testingOverlay.flight else {fatalError("missing reverse flight")}
        click(dot,x:32,y:20)
        try await observe("reversed motion") {
            store.testingOverlay.flight === preview && store.testingOverlay.testProgress>before
        }
        precondition(store.testingOverlay.flight === preview && store.testingOverlay.testProgress>before)
        try await observe("reversal complete") {store.testingOverlay.flight==nil && panel.isVisible}
        precondition(panel.isVisible && !store.collapsed && dot.isVisible && store.testingOverlay.flight==nil)
        print("PASS second tap reverses the same in-flight view and restores live cards")
        store.testingOverlay.reduceMotion=true
        let previousHome=store.onShowHome
        var visits=0
        store.onShowHome={visits+=1}
        // These events stay inside the transparent QA panel. The system
        // move loop is disabled there, so check the resulting follow mode.
        func stroke(from x:CGFloat, via dx:CGFloat, releaseAt end:CGFloat) {
            let t=ProcessInfo.processInfo.systemUptime
            func send(_ kind:NSEvent.EventType,_ offset:CGFloat,_ dt:Double) {
                let point=CGPoint(x:x+offset,y:panel.frame.height-27)
                panel.sendEvent(localClickEvent(kind,in:panel,at:point,time:t+dt,queued:false))
            }
            let before=visits
            send(.leftMouseDown,0,0)
            send(.leftMouseDragged,dx,0.01)
            if end != dx {send(.leftMouseDragged,end,0.02)}
            precondition(visits==before)
            send(.leftMouseUp,end,0.03)
        }
        stroke(from:27,via:3,releaseAt:3)
        precondition(visits==1 && !store.collapsed && panel.frame==expanded)
        let movedOrigin=CGPoint(x:area.minX+12,y:area.minY+10)
        panel.setFrameOrigin(movedOrigin)
        store.followPetIfNeeded()
        try await Task.sleep(for:.milliseconds(80))
        precondition(panel.frame==expanded)
        stroke(from:27,via:4,releaseAt:0)
        precondition(visits==1 && !store.collapsed)
        panel.setFrameOrigin(movedOrigin)
        let detached=panel.frame
        store.followPetIfNeeded()
        try await Task.sleep(for:.milliseconds(80))
        precondition(detached != expanded && panel.frame==detached)
        store.reposition()
        try await Task.sleep(for:.milliseconds(80))
        precondition(panel.frame==expanded)
        stroke(from:84,via:16,releaseAt:0)
        precondition(visits==1 && !store.collapsed)
        store.onShowHome=previousHome
        print("PASS avatar 3 pt click, 4 pt drag and return without opening, title drag without triggering home")
        panel.setFrameOrigin(movedOrigin)
        let dragged=panel.frame
        store.collapsed=true
        try await Task.sleep(for:.milliseconds(60))
        precondition(!panel.isVisible && store.testingOverlay.flight==nil)
        let start=dot.frame
        level = .floating
        anchor?.origin.x += 60
        store.followPetIfNeeded()
        try await Task.sleep(for:.milliseconds(80))
        precondition(dot.frame.minX-start.minX==60 && dot.level == level)
        store.collapsed=false
        try await Task.sleep(for:.milliseconds(80))
        precondition(panel.isVisible && panel.frame==dragged && store.testingOverlay.flight==nil)
        store.reposition()
        try await Task.sleep(for:.milliseconds(120))
        precondition(panel.frame != dragged)
        print("PASS reduced motion, follow pet level and position while folded, preserve separately dragged card position")
        let restoredAnchor=anchor
        anchor=nil
        store.followPetIfNeeded()
        precondition(!dot.isVisible && panel.isVisible)
        store.collapsed=true
        try await Task.sleep(for:.milliseconds(100))
        precondition(!dot.isVisible && !panel.isVisible && store.collapsed)
        anchor=restoredAnchor
        store.followPetIfNeeded()
        try await observe("restore thought with pilot") {dot.isVisible && !panel.isVisible}
        click(dot,x:32,y:20)
        try await observe("expanded cards after recovery") {panel.isVisible && dot.isVisible}
        print("PASS hidden pilot removes thought, preserves expanded cards and restores folded state")
        store.testingOverlay.reduceMotion=false
        store.collapsed=true
        try await observe("fold before pilot hides") {store.testingOverlay.flight != nil}
        anchor=nil
        store.followPetIfNeeded()
        precondition(store.testingOverlay.flight==nil && !dot.isVisible && !panel.isVisible)
        anchor=restoredAnchor
        store.followPetIfNeeded()
        try await observe("restore after interrupted fold") {dot.isVisible && !panel.isVisible}
        store.collapsed=false
        try await observe("unfold before presentation") {store.testingOverlay.flight != nil}
        store.suppressOverlay=true
        precondition(!panel.isVisible && !dot.isVisible && store.testingOverlay.flight==nil)
        store.collapsed=false
        store.suppressOverlay=false
        try await Task.sleep(for:.milliseconds(140))
        precondition(panel.isVisible)
        store.floating=false
        precondition(!panel.isVisible && !dot.isVisible)
        store.floating=true
        try await Task.sleep(for:.milliseconds(140))
        precondition(panel.isVisible)
        let screen=CGRect(x:-1000,y:-100,width:850,height:650)
        var samples=0
        for h in [120.0,242.0,520.0] {
            let scale=h/1435
            let sizes=[CGSize(width:1220*scale,height:1710*scale),
                       CGSize(width:700*scale,height:1030*scale),
                       CGSize(width:1030*scale,height:700*scale)]
            for size in sizes {
                for fx in [0.0,0.5,1.0] {
                    for fy in [0.0,0.5,1.0] {
                        let a=CGRect(x:screen.minX+(screen.width-size.width)*fx,
                                     y:screen.minY+(screen.height-size.height)*fy,
                                     width:size.width,height:size.height)
                        let f=JobStore.floatingFrame(size:expanded.size,in:screen,anchor:a,dragged:nil)
                        let b=JobBubblePlacement(pet:a,panel:f,workArea:screen)
                        precondition(screen.contains(b.frame) && screen.contains(f))
                        if fx != 0.5 {precondition(!f.intersects(a))}
                        precondition(!f.intersects(b.frame))
                        var prev:CGFloat=0
                        for i in 0...18 {
                            let step=JobFold(cards:f,bubble:b.frame,progress:CGFloat(i)/18)
                            precondition(step.frame.width>prev && step.opacity>=0 && step.opacity<=1)
                            prev=step.frame.width
                            samples += 1
                        }
                    }
                }
            }
        }
        print("PASS presentation interrupt, reveal, overlay disable, 81 edge placements and",samples,"transition samples")
    }

    private static func signal(_ states:[DarlingJobStatus]) -> WorkSignals {
        let cards=states.enumerated().map { index,status in
            DarlingJob(id:String(index),turn:"1",project:"project",status:status,
                       updated:.now,start:nil,end:status.terminal ? .now:nil,duration:nil)
        }
        return WorkSignals(cards)
    }

    @MainActor private static func checkCountInk() {
        // Compare the rendered numerals independently of the animated dots,
        // checkmark and attention badge. Keep the number of digits constant
        // within each comparison so a moving icon cannot pass this test.
        func digits(_ live:Int, _ done:Int, running:Bool) -> [Bool] {
            let model=signal(Array(repeating:.running,count:live)+Array(repeating:.ended,count:done))
            precondition(model.leadingCount == (live>0 ? live:done) && model.ended == done)
            let renderer=ImageRenderer(content:WorkThought(signals:model,tail:.init(left:true,up:false),hover:false))
            renderer.scale=2
            let image=NSBitmapImageRep(cgImage:renderer.cgImage!)
            precondition(image.pixelsWide == 128 && image.pixelsHigh == 98)
            let range = !model.showsDone ? 67..<102 : (running ? 35..<65 : 87..<116)
            var ink=[Bool]()
            for x in range {
                for y in 29..<53 {
                    let c=image.colorAt(x:x,y:y)!.usingColorSpace(.sRGB)!
                    let delta=c.redComponent-c.greenComponent
                    ink.append(running ? delta>0.32 : delta < -0.22)
                }
            }
            precondition(ink.filter{$0}.count > 10)
            return ink
        }
        for (a,b) in [(1,9),(10,80)] {
            precondition(digits(a,0,running:true) != digits(b,0,running:true))
            precondition(digits(0,a,running:false) != digits(0,b,running:false))
        }
        for (a,b) in [(1,9),(10,68)] {
            precondition(digits(a,12,running:true) != digits(b,12,running:true))
            precondition(digits(12,a,running:false) != digits(12,b,running:false))
        }
        func badgePixels(_ n:Int, flipped:Bool) -> [Bool] {
            let model = WorkSignals([asyncExample(n),asyncExample(0,.ended)])
            let renderer=ImageRenderer(content:WorkThought(signals:model,tail:.init(left:!flipped,up:flipped),hover:false))
            renderer.scale=2
            let image=NSBitmapImageRep(cgImage:renderer.cgImage!)
            precondition(image.pixelsWide == 128 && image.pixelsHigh == 98)
            var orange=0, green=0, red=0
            var digits=[Bool]()
            let trailingX = flipped ? (n < 10 ? 40 : 52) : 124
            for x in 0..<image.pixelsWide {
                for y in 0..<image.pixelsHigh {
                    guard let c=image.colorAt(x:x,y:y)?.usingColorSpace(.sRGB), c.alphaComponent>0.8 else {continue}
                    let r=c.redComponent, g=c.greenComponent, b=c.blueComponent
                    if r>0.65 && g>0.22 && g<0.55 && b<0.18 { orange+=1 }
                    if g-r>0.22 { green+=1 }
                    if r-g>0.3 && b>0.23 { red+=1 }
                    if (3..<18).contains(trailingX-x) && (flipped ? 21..<39:6..<24).contains(y) {
                        digits.append(r>0.9 && g>0.9 && b>0.9)
                    }
                }
            }
            precondition(orange>80 && green>12 && red>12 && digits.contains(true))
            return digits
        }
        for flipped in [true,false] {
            precondition(badgePixels(1,flipped:flipped) != badgePixels(8,flipped:flipped))
            precondition(badgePixels(11,flipped:flipped) != badgePixels(18,flipped:flipped))
        }
        print("PASS rendered 64 × 49 pt live, done and pending counters, both bubble corners")
    }

    private static func asyncExample(_ count:Int, _ state:DarlingJobStatus = .running) -> DarlingJob {
        DarlingJob(id:"thr_async",turn:"1",project:"示例",status:state,updated:.now,
                   start:nil,end:state.terminal ? .now:nil,duration:nil,pendingQuestions:count)
    }

    private static func checkWorkSignals() {
        let open = asyncExample(2)
        let alone = WorkSignals([open])
        precondition(alone.primary == .waiting && alone.leading == .working && alone.cornerAlert)
        precondition(alone.waiting == 2 && alone.active == 1 && alone.label == "待回答 2，工作中 1")
        let combined = WorkSignals([open,asyncExample(1,.waiting),asyncExample(0,.ended)])
        precondition(combined.active == 1 && combined.waiting == 4 && combined.ended == 1 && combined.showsDone)
        precondition(combined.label == "待回答 3，等你确认 1，工作中 1，本轮结束 1")
        precondition(DarlingJobFilter.active.includes(open) && DarlingJobFilter.waiting.includes(open))
        precondition(!DarlingJobFilter.waiting.includes(asyncExample(0)))
        precondition(!DarlingJobFilter.waiting.includes(asyncExample(2,.ended)))
        var changes = DarlingJobChanges()
        let now = Date()
        precondition(changes.receive([asyncExample(0)],now:now) == nil)
        precondition(changes.receive([asyncExample(1)],now:now) == "waiting")
        precondition(changes.receive([asyncExample(1,.thinking)],now:now) == nil)
        precondition(changes.receive([open],now:now) == "waiting")
        precondition(changes.receive([asyncExample(1)],now:now) == nil)
        precondition(changes.receive([asyncExample(0)],now:now) == nil)
        precondition(changes.receive([open],now:now.addingTimeInterval(35)) == nil)
        print("PASS ongoing task with async questions, approval coexistence, combined filters and no trigger on dismissal")
        for state:DarlingJobStatus in [.running,.thinking,.reviewing,.waiting] {
            let single=signal([state])
            precondition(single.primary == (state == .waiting ? .waiting:.working) && !single.showsDone)
            precondition(signal([.ended,state]).showsDone && signal([state,.ended]).showsDone)
            let blocked=signal([.failed,.interrupted,state])
            precondition(!blocked.showsDone && !blocked.label.contains("本轮结束"))
        }
        let done=signal([.ended,.ended])
        precondition(done.primary == .done && !done.showsDone)
        let mixed=signal([.ended,.ended,.thinking,.running])
        precondition(mixed.primary == .working && mixed.showsDone && !mixed.cornerAlert)
        precondition(mixed.label=="工作中 2，本轮结束 2")
        let waiting=signal([.ended,.running,.waiting,.reviewing,.ended])
        precondition(waiting.primary == .waiting && waiting.showsDone && waiting.cornerAlert)
        precondition(waiting.leading == .working && waiting.leadingCount == 2 && waiting.ended == 2)
        precondition(signal([.waiting,.waiting,.ended]).leadingCount == 2)
        precondition(waiting.label=="等你确认 1，工作中 2，本轮结束 2")
        let overflow=signal([.ended,.ended,.ended,.ended,.reviewing])
        precondition(overflow.primary == .working && overflow.showsDone)
        precondition(overflow.label=="工作中 1，本轮结束 4")
        print("PASS single, mixed 2+2, approval with active and ended, overflow, failed and interrupted work signals")
    }

    @MainActor static func expiryChecks(_ store: JobStore, history:URL) async throws {
        // Keep one running item and one near-expiry completed item. Check
        // the rolled-up bubble itself, without forcing a new read on expiry.
        let stamp=Int(Date().timeIntervalSince1970 * 1000)
        exec(history,"""
            UPDATE thread_turns SET status='completed', completed_at=\(stamp - 120000) WHERE status != 'failed';
            UPDATE thread_turns SET status='inProgress', completed_at=NULL WHERE turn_id='current';
            UPDATE thread_turns SET completed_at=\(stamp - 58600) WHERE turn_id='done';
            """)
        store.petFrame={CGRect(x:400,y:180,width:200,height:280)}
        store.testingOverlay.reduceMotion=true
        store.collapsed=true
        store.refresh()
        try await Task.sleep(for:.milliseconds(350))
        let pair=WorkSignals(store.foreground)
        precondition(pair.primary == .working && pair.showsDone && store.foreground.count == 2)
        guard let dot=store.testingBubble else {fatalError("missing work bubble")}
        precondition(dot.isVisible && store.testingPanel?.isVisible == false)
        // Check displayed ink, not only the projection. The live dots move
        // vertically, so inspect a band inside the bubble in point units.
        func checkInk(paired:Bool) {
            let view=dot.contentView!
            view.layoutSubtreeIfNeeded()
            let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:bitmap)
            var dots=0, green=0
            for y in 0..<bitmap.pixelsHigh {
                let py=Double(y)*view.bounds.height/Double(bitmap.pixelsHigh)
                guard (13...34).contains(py) else {continue}
                for x in 0..<bitmap.pixelsWide {
                    let px=Double(x)*view.bounds.width/Double(bitmap.pixelsWide)
                    guard (11...51).contains(px),let c=bitmap.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),
                          c.alphaComponent>0.8 else {continue}
                    if px<32 && c.redComponent-c.greenComponent>0.3 {dots+=1}
                    if px>35 && c.greenComponent-c.redComponent>0.2 {green+=1}
                }
            }
            precondition(dots>4 && (paired ? green>4:green==0))
        }
        checkInk(paired:true)
        try export(dot,as:"jobs-bubble-mixed-folded")
        let initialPoll=store.updated
        try await Task.sleep(for:.milliseconds(1450))
        let remaining=WorkSignals(store.foreground)
        precondition(remaining.primary == .working && !remaining.showsDone && store.foreground.count == 1)
        precondition(store.updated==initialPoll && store.testingBubble===dot && dot.isVisible && store.collapsed)
        checkInk(paired:false)
        try export(dot,as:"jobs-bubble-working")
        print("PASS completed signal expires beside active work without new poll, bubble stays folded")
        store.testingOverlay.reduceMotion=false
        store.collapsed=false
        try await observe("expanded before expiry test") {
            store.testingOverlay.flight == nil && store.testingPanel?.isVisible == true
        }
        let ends = Int(Date().timeIntervalSince1970 * 1000) - 58800
        exec(history,"UPDATE thread_turns SET status='completed', completed_at=\(ends) WHERE status != 'failed';")
        store.petFrame={CGRect(x:400,y:180,width:200,height:280)}
        store.refresh()
        try await observe("completed card and bubble") {
            store.testingPanel?.isVisible == true && store.testingBubble?.isVisible == true &&
                !store.foreground.isEmpty && WorkSignal(store.foreground) == WorkSignal.done
        }
        precondition(!store.foreground.isEmpty && store.testingPanel?.isVisible == true)
        precondition(store.testingBubble?.isVisible == true && WorkSignal(store.foreground)==WorkSignal.done)
        try export(store.testingBubble!,as:"jobs-bubble-ended")
        let poll = store.updated
        try await observe("expired before next poll", within: 2.5) {
            store.foreground.isEmpty && store.testingPanel?.isVisible == false && store.testingBubble?.isVisible == false
        }
        precondition(store.foreground.isEmpty && store.testingPanel?.isVisible == false && store.testingBubble?.isVisible == false && store.updated == poll)
        print("PASS expired cards and idle panel disappear before next three-second poll")
    }

    @MainActor static func pageChecks(_ store: JobStore) async throws {
        let win = NSWindow(contentRect: CGRect(x:-5000,y:-5000,width:650,height:500),
                           styleMask:.borderless,backing:.buffered,defer:false)
        win.isReleasedWhenClosed = false
        win.alphaValue = 0
        win.ignoresMouseEvents = true
        let host = NSHostingView(rootView: JobsView(store:store).frame(width:650,height:500))
        win.contentView = host
        win.orderBack(nil)
        defer { win.close() }
        try await Task.sleep(for:.milliseconds(180))
        func field(_ v:NSView) -> NSTextField? {
            if let text = v as? NSTextField, text.placeholderString == "搜索对话或项目" { return text }
            for child in v.subviews {
                if let value = field(child) { return value }
            }
            return nil
        }
        func click(_ x:CGFloat, _ y:CGFloat) async throws {
            let p = CGPoint(x:x, y:host.bounds.height-y)
            let t = ProcessInfo.processInfo.systemUptime
            NSApp.postEvent(localClickEvent(.leftMouseUp,in:win,at:p,time:t),atStart:true)
            win.sendEvent(localClickEvent(.leftMouseDown,in:win,at:p,time:t,queued:false))
            while let e = NSApp.nextEvent(matching:.leftMouseUp,until:.distantPast,inMode:.default,dequeue:true) {
                if e.windowNumber == win.windowNumber { win.sendEvent(e) }
            }
            try await Task.sleep(for:.milliseconds(180))
        }
        let search = field(host)!
        search.stringValue = "阅读笔记"
        NotificationCenter.default.post(name:NSControl.textDidChangeNotification, object:search)
        try await Task.sleep(for:.milliseconds(180))
        precondition(search.stringValue == "阅读笔记")
        try await click(430,83)
        precondition(store.hidden && field(host) == nil)
        try await click(430,83)
        precondition(!store.hidden && field(host)?.stringValue == "")
        try await click(553,83)
        precondition(!store.floating && store.testingPanel?.isVisible == false)
        try await click(553,83)
        precondition(store.floating && store.testingPanel?.isVisible == true)
        print("PASS offscreen title search, hide and restore names, clear private search, toggle floating panel")
    }
}
