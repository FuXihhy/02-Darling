import SwiftUI
import AppKit

@MainActor func runChecks() throws {
    NSApp.finishLaunching()
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("chat-test-" + UUID().uuidString)
    let domain = "local.darling.test." + root.lastPathComponent
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    defer { try? fm.removeItem(at:root); UserDefaults.standard.removePersistentDomain(forName:domain) }
    let out = URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/v30/chat")
    try fm.createDirectory(at:out,withIntermediateDirectories:true)
    let app = DarlingApp(directory:root,isolated:true)
    app.pet.visible = false
    app.connect()
    app.configureEditMenu()
    let c = app.companion, chat = c.chat
    let prefs = UserDefaults(suiteName:domain)!
    func wait(_ time:TimeInterval = 0.20){RunLoop.main.run(until:Date(timeIntervalSinceNow:time))}
    func ready(_ test:()->Bool, limit:TimeInterval = 5) {
        let deadline = Date(timeIntervalSinceNow:limit)
        while !test() && Date() < deadline {wait(0.015)}
        precondition(test(),"chat test timed out")
    }
    func capture(_ w:NSWindow,_ name:String) throws {
        wait()
        let v = w.contentView!
        v.layoutSubtreeIfNeeded()
        let bitmap = v.bitmapImageRepForCachingDisplay(in:v.bounds)!
        v.cacheDisplay(in:v.bounds,to:bitmap)
        try bitmap.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name+".png"))
    }
    var finished = false
    Task {
        do {try checkChatKeys();try await checkChatHTTP();try await checkChatCLI()}
        catch {fatalError("provider fixtures: \(error)")}
        finished = true
    }
    ready({finished},limit:25)
    let saved = try JSONDecoder().decode(CompanionOptions.self,from:JSONEncoder().encode(CompanionOptions()))
    precondition(!chat.enabled && saved.mode == .classic && !app.menu().items.contains(where:{$0.title=="和 02 聊天"}))
    c.options.mode = .local
    chat.draft = "未授权";chat.send();chat.test()
    precondition(!chat.busy && chat.turns.isEmpty && app.conversation == nil)
    chat.clear()
    c.options.mode = .model
    let relaunch = DarlingApp(directory:root,isolated:true)
    precondition(relaunch.companion.chat.enabled)
    c.options.nickname = "隐私称呼"
    var sent = [ChatRequest]()
    chat.fixture = { data in
        sent.append(data)
        if data.messages.last?.content == "错误" {throw ChatFailure("模拟断线")}
        if data.messages.last?.content == "放弃" {try? await Task.sleep(nanoseconds:300_000_000)}
        if data.messages.count == 1 {return "收到"}
        return data.messages.count == 2 ? "留半颗糖给你。今天最难的那一步，过了吗？" : "那就先歇一会儿。等你想继续，我还在这儿。"
    }
    chat.test()
    ready{!chat.busy}
    precondition(sent.count == 1 && sent[0].messages == [.init(role:"user",content:"只回复「收到」。")] && chat.turns.isEmpty)
    c.options.nickname = ""
    app.openConversation()
    guard let win = app.conversation, win.level == .normal else {fatalError("window")}
    defer {app.conversation?.close();app.mainWindow?.orderOut(nil);app.jobs.stop();app.panel.orderOut(nil)}
    app.openConversation()
    precondition(app.conversation===win && sent.count == 1)
    win.appearance = NSAppearance(named:.aqua)
    try capture(win,"hello")
    func find(_ view:NSView)->NSTextView? {
        if let text = view as? NSTextView, text.isEditable { return text }
        for child in view.subviews { if let field = find(child) {return field} }
        return nil
    }
    let field = find(win.contentView!)!
    let none = NSRange(location:NSNotFound,length:0)
    field.setMarkedText("jin",selectedRange:NSRange(location:3,length:0),replacementRange:none)
    wait(0.09)
    precondition(field.hasMarkedText() && field.string=="jin" && chat.draft.isEmpty)
    field.insertText("今天终于把那段改好了。",replacementRange:none)
    func key(_ flags:NSEvent.ModifierFlags) {
        field.keyDown(with:NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:1,windowNumber:win.windowNumber,context:nil,characters:"\r",charactersIgnoringModifiers:"\r",isARepeat:false,keyCode:36)!)
    }
    key(.shift)
    precondition(field.string.contains("\n") && sent.count == 1)
    field.insertText("有点累。",replacementRange:none)
    key([])
    ready{!chat.busy}
    wait()
    precondition(sent.count == 2 && sent[1].messages.last?.content=="今天终于把那段改好了。\n有点累。" && field.string.isEmpty)
    chat.draft = "嗯，今晚想早点休息。";chat.send();chat.send()
    ready{ !chat.busy }
    precondition(sent.count==3 && sent[2].messages.count==4 && chat.turns.count==2)
    try capture(win,"dialogue")
    print("PASS no ambient traffic, restored model mode, single normal window, Chinese composition, newline, send and two-turn history")
    let now = Date(), later = now.addingTimeInterval(1800)
    let marker = "私密活动样本"
    let linked = PlannerEntry(title:"不公开项目",date:later,link:URL(string:"codex://threads/hidden"))
    let note = PlannerEntry(title:"不公开便签",date:later,noteID:UUID())
    let item = PlannerEntry(title:marker,date:later)
    var context = CompanionContext(now:now,calendar:.current,options:c.options,schedule:.title,entries:[item,note,linked])
    let anon = ChatSummary.excerpt(.agenda,names:false,context:context,memory:nil)!
    let explicit = ChatSummary.excerpt(.agenda,names:true,context:context,memory:nil)!
    precondition(!anon.text.contains(marker) && explicit.text.contains(marker) && !explicit.text.contains("不公开"))
    for title in ["备份 /Volumes/Example/demo.pdf", #"归档 D:\Examples\demo.pdf"#,
                  #"共享 \\server\example"#, "读 ~/demo", "检查 https://example.invalid",
                  "同步thr_sample的内容", "整理00000000-0000-4000-8000-000000000003的笔记",
                  "复核 " + String(repeating:"x", count:60) + "/private",
                  "检查 ／例子", "保留正常标题"] {
        var test = context
        test.entries = [PlannerEntry(title:title,date:later)]
        test.jobs = [DarlingJob(id:"thr_sample",turn:"example",project:title,status:.running,
                                updated:now,start:now,end:nil,duration:nil)]
        for kind in [ChatAttachment.agenda, .work] {
            let hidden = ChatSummary.excerpt(kind,names:false,context:test,memory:nil)!
            let shared = ChatSummary.excerpt(kind,names:true,context:test,memory:nil)!
            precondition(!hidden.text.isEmpty)
            precondition(title == "保留正常标题" ? shared.text.contains(title) : shared.text == hidden.text)
        }
    }
    print("PASS agenda and work keep time and status but omit embedded paths and session IDs before truncation")
    context = CompanionContext(now:now,calendar:.current,options:c.options,schedule:.off,entries:context.entries)
    precondition(ChatSummary.excerpt(.agenda,names:true,context:context,memory:nil)==nil)
    context.jobs = [DarlingJob(id:"thr_001",turn:"sample",project:marker,status:.running,updated:now,start:now,end:nil,duration:nil,pendingQuestions:2)]
    context.privateJobs = true
    let work = ChatSummary.excerpt(.work,names:true,context:context,memory:nil)!
    precondition(!work.text.contains(marker) && work.text.contains("待答 2") && work.text.contains("运行中"))
    chat.attach(explicit)
    chat.draft = "帮我看看接下来有什么安排。"
    win.appearance = NSAppearance(named:.darkAqua)
    win.setContentSize(NSSize(width:338,height:396))
    try capture(win,"preview")
    chat.send();ready{ !chat.busy }
    precondition(sent.last!.messages.last!.content.contains(marker) && chat.attached == nil)
    chat.draft = "换个话题";chat.send();ready{ !chat.busy }
    precondition(sent.last!.messages.count==6 && !sent.last!.messages.contains(where:{$0.content.contains(marker)}))
    chat.draft = "错误";chat.send();ready{ !chat.busy }
    precondition(chat.draft=="错误" && chat.error != nil)
    chat.draft = "放弃";chat.send();ready{ sent.last!.messages.last?.content=="放弃" }
    chat.cancel()
    precondition(chat.draft=="放弃")
    chat.choose(.compatible)
    wait(0.4)
    precondition(chat.turns.isEmpty && chat.draft.isEmpty && !chat.busy)
    print("PASS private labels, agenda, one-use attachment, simultaneous work and pending requests, failure recovery, cancellation, no late reply")
    chat.profile.model = "example-chat"
    chat.profile.endpoint = "https://example.org/v1"
    chat.keyDraft = "fixture-only-secret"
    chat.changeKey(remove:false);ready{!chat.busy}
    precondition(chat.keyDraft.isEmpty && chat.notice != nil)
    chat.test();ready{!chat.busy}
    precondition(sent.last?.key=="fixture-only-secret")
    chat.draft = "尚未发送"
    chat.keyDraft = String(repeating:"X",count:2049)
    chat.changeKey(remove:false);ready{!chat.busy}
    precondition(chat.notice == nil && chat.error?.contains("2048") == true && chat.draft == "尚未发送")
    chat.keyDraft = ""
    chat.test();ready{!chat.busy}
    precondition(sent.last?.key=="fixture-only-secret")
    print("PASS invalid credential keeps the chat draft and previous credential without a false success notice")
    chat.profile.endpoint = "https://second.example.org/v1"
    chat.test();ready{!chat.busy}
    precondition(sent.last?.key=="")
    let blob = try JSONSerialization.data(withJSONObject:prefs.persistentDomain(forName:domain)!.compactMapValues{$0 as? Data}.mapValues{$0.base64EncodedString()})
    precondition(!blob.isEmpty)
    for data in prefs.persistentDomain(forName:domain)!.values.compactMap({$0 as? Data}) {
        for word in [marker,"fixture-only-secret","换个话题"] {precondition(data.range(of:Data(word.utf8)) == nil)}
    }
    app.show(.prefs)
    let prefsWindow = app.mainWindow!
    prefsWindow.setContentSize(NSSize(width:850,height:565))
    prefsWindow.appearance = NSAppearance(named:.darkAqua)
    try capture(prefsWindow,"compatible")
    chat.choose(.agy)
    try capture(prefsWindow,"agy")
    chat.choose(.deepseek)
    prefsWindow.appearance = NSAppearance(named:.aqua)
    try capture(prefsWindow,"deepseek")
    chat.draft = "不会发送"
    c.options.mode = .local
    precondition(!chat.enabled && app.conversation == nil && chat.draft.isEmpty)
    print("PASS isolated keys, endpoint change, preferences exclude chat and token, settings, opt-out")
}
