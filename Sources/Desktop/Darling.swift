import SwiftUI
import AppKit
import Combine

@MainActor final class CommandItem:NSMenuItem {
    let performIt:()->Void
    init(_ label:String,key:String="",checked:Bool=false,run:@escaping ()->Void) {
        performIt=run
        super.init(title:label,action:#selector(fire),keyEquivalent:key)
        state=checked ? .on:.off
        target=self
    }
    required init(coder:NSCoder){fatalError("Menu is code only")}
    @objc private func fire(){performIt()}
}

@MainActor final class DarlingApp:NSObject,NSApplicationDelegate,NSMenuDelegate,NSWindowDelegate {
    private(set) var status:NSStatusItem?
    let nav=Navigation()
    let speaker = HoverSpeaker()
    let orbit = OrbitMenu()
    let trip = ShuttleTrip()
    let pet:PetControls
    let planner:PlannerStore
    let jobs:JobStore
    let ambient:AmbientStore
    let companion:LocalCompanion
    let hub:CargoHub
    let directory:URL
    var panel:PetPanel!
    var mainWindow:NSWindow?
    var conversation:NSWindow?
    var subs=Set<AnyCancellable>()
    let isolated:Bool
    init(directory:URL,isolated:Bool=false) {
        self.directory=directory;self.isolated=isolated
        let preferences = isolated ? UserDefaults(suiteName:"local.darling.test."+directory.lastPathComponent)! : .standard
        pet=PetControls(preferences)
        planner=PlannerStore(directory:directory, preferences:preferences)
        ambient=AmbientStore(directory:directory)
        jobs=JobStore(directory:directory)
        companion=LocalCompanion(preferences:preferences,directory:directory,pet:pet,planner:planner,jobs:jobs,isolated:isolated)
        hub=CargoHub(planner:planner,directory:directory,preferences:preferences,isolated:isolated)
        super.init()
    }
    func connect(){
        panel=PetPanel(pet)
        hub.connect(self)
        companion.connect(panel:panel,speaker:speaker)
        companion.chat.present = { [weak self] in self?.openConversation() }
        companion.chat.dismiss = { [weak self] in self?.conversation?.close() }
        companion.chat.settings = { [weak self] in self?.show(.prefs) }
        companion.chat.react = { [weak self] action in
            guard let self, self.conversation?.isVisible == true, self.pet.visible,
                  !self.pet.presenting, !self.trip.active, !self.pet.playlist,
                  self.pet.now != .lifted, self.pet.now != .land, self.pet.now != .sleepy else {return}
            if self.pet.pace != .still && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                self.pet.play(action)
            }
        }
        panel.surface.openOrbit={ [weak self] point in
            guard let self,!self.trip.active,!self.pet.pass,self.panel.isVisible else {return}
            self.speaker.cancel()
            var blocks=self.jobs.overlayFrames
            blocks+=self.planner.panels.values.filter(\.isVisible).map(\.frame)
            if let reminder=self.planner.reminder,reminder.isVisible {blocks.append(reminder.frame)}
            self.orbit.toggle(panel:self.panel,at:point,avoiding:blocks,isolated:self.isolated)
        }
        panel.surface.orbitDrag={ [weak self] in self?.orbit.drag(to:$0) }
        panel.surface.orbitRelease={ [weak self] in self?.orbit.release(at:$0) }
        panel.surface.closeOverlay={ [weak self] in self?.closeOverlay() }
        panel.surface.orbitOpen={ [weak self] in self?.orbit.isOpen ?? false }
        panel.clearTransientWindows={ [weak self] in self?.closeOverlay();self?.trip.finish() }
        orbit.onHover={ [weak self] in self?.panel.surface.respondToMenu($0) }
        orbit.onSelect={ [weak self] choice in
            guard let self else {return}
            self.panel.surface.cancelStroke()
            switch choice {
            case .home: self.show(.pet)
            case .interact:
                if self.companion.chat.enabled {self.openConversation()}
                else {self.speaker.interact(to:self.panel,planner:self.planner,jobs:self.jobs)}
            case .hide: self.setVisible(false)
            }
        }
        trip.onWelcome={ [weak self] in
            guard let self else {return}
            self.speaker.welcome(to:self.panel,planner:self.planner,jobs:self.jobs)
        }
        nav.setVisible={ [weak self] in self?.setVisible($0) }
        panel.surface.onHover = { [weak self] change in
            guard let self else { return }
            self.speaker.respond(change, to: self.panel, planner: self.planner, jobs: self.jobs)
        }
        panel.surface.showHome={ [weak self] in self?.show(.pet) }
        panel.surface.newNote={ [weak self] in self?.quickNote() }
        panel.onMove={ [weak self] in self?.jobs.followPetIfNeeded(); self?.hub.anchorMoved() }
        planner.onShowCalendar={ [weak self] in self?.show(.planner) }
        planner.onShowNotes={ [weak self] in self?.show(.notes) }
        nav.reset={ [weak self] in
            self?.panel.clearTransientWindows?()
            self?.pet.presenting=false;self?.panel.resetPosition()
        }
        jobs.onShowHome=panel.surface.showHome
        jobs.onShowJobs={ [weak self] in self?.show(.jobs) }
        jobs.petFrame={ [weak self] in
            guard let self,!self.trip.active else {return nil}
            return self.panel?.jobAnchor
        }
        jobs.petBehavior={ [weak self] in self?.panel?.collectionBehavior }
        jobs.petLevel={ [weak self] in self?.panel?.level ?? .floating }
        jobs.canAddReminder={ [weak self] in self?.planner.blocked == false }
        jobs.onReminder={ [weak self] title,date,url,offsets in
            self?.planner.addReminder(title:title,date:date,link:url,offsets:offsets)
        }
        jobs.onEvent={ [weak self] kind in
            let map:[String:Routine]=["running":.busy,"waiting":.ask,"completed":.nod,"error":.upset]
            if let self, self.companion.options.local {
                guard self.companion.options.work, self.pet.now != .sleepy else {return}
                self.companion.jobChanged(kind)
                if self.speaker.window != nil || self.orbit.isOpen || self.trip.active {return}
            }
            if let action=map[kind] { self?.pet.play(action,automatic:true) }
        }
        ambient.$focusing.removeDuplicates().sink { [weak self] active in self?.pet.focus=active }.store(in:&subs)
        ambient.$playing.removeDuplicates().sink { [weak self] playing in
            self?.pet.audio=playing;self?.panel?.surface.invalidate()
        }.store(in:&subs)
        ambient.onFocusEnd={ [weak self] in self?.pet.play(.cheer,automatic:true) }
        pet.$presenting.removeDuplicates().dropFirst().sink{[weak self] hidden in
            guard let self else{return}
            planner.setPresentationHidden(hidden);jobs.suppressOverlay=hidden
            hub.presentation(hidden)
            if hidden {panel.clearTransientWindows?();ambient.stopAll();conversation?.close();companion.chat.cancel()}
        }.store(in:&subs)
        pet.$showMenuBarIcon.removeDuplicates().sink { [weak self] enabled in
            self?.updateMenuBarIcon(enabled)
        }.store(in:&subs)
    }
    func closeOverlay() {
        orbit.dismiss()
        speaker.cancel()
    }
    func setVisible(_ value:Bool) {
        closeOverlay()
        if !value {conversation?.close()}
        if value && pet.visible && !trip.active {panel.restoreIfNeeded();return}
        trip.request(value,panel:panel,isolated:isolated)
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        connect()
        configureEditMenu()
        panel.sync()
        if !isolated && CommandLine.arguments.contains("--trace-pinch") {hub.tracePinch()}
        if !CommandLine.arguments.contains("--background") {show(.pet)}
        planner.restorePins()
    }
    private func updateMenuBarIcon(_ enabled:Bool) {
        if !enabled {
            if let status {
                NSStatusBar.system.removeStatusItem(status)
                self.status=nil
            }
            return
        }
        guard status == nil else {return}
        let tray = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        tray.isVisible = !isolated
        tray.button?.image=Self.menuIcon()
        tray.button?.toolTip="02 · Darling"
        let primary=menu();primary.delegate=self;tray.menu=primary;status=tray
    }
    // A forward-leaning 02 drawn at menu-bar size. Use the same template
    // in Settings so system appearance and menu selection supply the tint.
    static func menuIcon() -> NSImage {
        let icon = NSImage(size:NSSize(width:22,height:18), flipped:true) { _ in
            guard let c=NSGraphicsContext.current?.cgContext else {return false}
            func p(_ x:CGFloat,_ y:CGFloat)->CGPoint { CGPoint(x:x,y:y) }
            c.setFillColor(CGColor(gray:0,alpha:1))
            c.concatenate(.init(a:1,b:0,c:-0.17,d:1,tx:1.5,ty:0))
            c.move(to:p(6.54,2.54))
            c.addCurve(to:p(1.1,7.1),control1:p(3.35,1.94),control2:p(1.1,4.19))
            c.addLine(to:p(1.1,10.9))
            c.addCurve(to:p(10.3,10.9),control1:p(1.1,17.21),control2:p(10.3,17.21))
            c.addLine(to:p(10.3,7.25))
            c.addQuadCurve(to:p(7.82,6.23),control:p(8.92,7.11))
            c.addLine(to:p(7.82,11.01))
            c.addCurve(to:p(3.57,11.01),control1:p(7.82,14.2),control2:p(3.57,14.2))
            c.addLine(to:p(3.57,7.03))
            c.addQuadCurve(to:p(6.79,4.87),control:p(3.57,4))
            c.addQuadCurve(to:p(6.54,2.54),control:p(6.31,3.82))
            c.fillPath()
            // A small glint completes the open corner of the zero.
            c.move(to:p(9.9,0.1))
            c.addQuadCurve(to:p(13,3.2),control:p(10.3,2.8))
            c.addQuadCurve(to:p(9.9,6.3),control:p(10.3,3.6))
            c.addQuadCurve(to:p(6.8,3.2),control:p(9.5,3.6))
            c.addQuadCurve(to:p(9.9,0.1),control:p(9.5,2.8))
            c.fillPath()

            c.move(to:p(11.6,6.3))
            c.addCurve(to:p(16.5,2.45),control1:p(12.1,3.83),control2:p(13.95,2.45))
            c.addCurve(to:p(20.8,6.25),control1:p(19.2,2.45),control2:p(20.8,3.98))
            c.addCurve(to:p(17.45,10.98),control1:p(20.8,8.24),control2:p(19.89,9.17))
            c.addLine(to:p(14.3,13.25))
            c.addLine(to:p(21.4,13.25))
            c.addLine(to:p(19.86,15.5))
            c.addLine(to:p(11.3,15.5))
            c.addLine(to:p(11.3,13.49))
            c.addLine(to:p(16.25,9.37))
            c.addCurve(to:p(18.18,6.36),control1:p(17.77,8.11),control2:p(18.18,7.44))
            c.addCurve(to:p(16.35,4.61),control1:p(18.18,5.27),control2:p(17.51,4.61))
            c.addCurve(to:p(14.1,6.91),control1:p(15.18,4.61),control2:p(14.5,5.26))
            c.closePath()
            c.fillPath()
            return true
        }
        icon.isTemplate=true
        icon.accessibilityDescription="02 · Darling"
        return icon
    }
    func quickNote(){
        if pet.presenting {pet.presenting=false}
        if planner.blocked {show(.notes)} else {planner.quickNote()}
    }
    func configureEditMenu() {
        let bar=NSMenu()
        let main=NSMenuItem();bar.addItem(main)
        let app=NSMenu(title:"Darling");main.submenu=app
        app.addItem(CommandItem("显示主窗口"){[weak self] in self?.show()})
        app.addItem(CommandItem("设置…",key:","){[weak self] in self?.show(.prefs)})
        let sticky=CommandItem("新建桌面便签",key:"n"){[weak self] in self?.quickNote()}
        sticky.keyEquivalentModifierMask=[.command,.shift]
        app.addItem(sticky)
        app.addItem(CommandItem("显示暂存舱",key:"j"){[weak self] in self?.hub.open()})
        app.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        app.addItem(withTitle:"退出 02 · Darling",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit=NSMenuItem();bar.addItem(edit)
        let menu=NSMenu(title:"编辑");edit.submenu=menu
        for (label,action,key) in [("撤销","undo:","z"),("重做","redo:","Z"),("剪切","cut:","x"),("拷贝","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {
            menu.addItem(withTitle:label,action:Selector(action),keyEquivalent:key)
        }
        NSApp.mainMenu=bar
    }
    func buildWindow()->NSWindow {
        if let w=mainWindow {return w}
        let win=NSWindow(contentRect:NSRect(x:0,y:0,width:942,height:618),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        // This document-style window belongs to its own Space. The pet's
        // floating level and cross-space policy never apply to the dashboard.
        win.level = .normal
        win.collectionBehavior = [.managed]
        win.hidesOnDeactivate=false
        win.isReleasedWhenClosed=false;win.title="02 · Darling";win.delegate=self
        let host=NSHostingView(rootView:DarlingHome(nav:nav,pet:pet,planner:planner,jobs:jobs,ambient:ambient,companion:companion,hub:hub))
        host.sizingOptions = [.minSize]
        win.contentView=host;win.contentMinSize=NSSize(width:850,height:565)
        win.setContentSize(NSSize(width:942,height:618));win.center()
        if !isolated {win.setFrameAutosaveName("Darling-main-v1")}
        mainWindow=win
        return win
    }
    func show(_ tab:SectionID?=nil){
        orbit.dismiss()
        if let tab {nav.tab=tab}
        nav.sound=false;nav.timer=false
        let w=buildWindow()
        if w.isMiniaturized {w.deminiaturize(nil)}
        #if QA
        if isolated {
            w.alphaValue=0
            w.ignoresMouseEvents=true
            w.orderFrontRegardless()
            return
        }
        #endif
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender === conversation || !planner.requestClearOnClose(sender)
    }
    func windowWillClose(_ note:Notification) {
        if note.object as? NSWindow === conversation {
            if companion.chat.sending != nil { companion.chat.cancel() }
            conversation = nil
        }
        if note.object as? NSWindow === mainWindow {nav.sound=false;nav.timer=false;planner.flush()}
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        // Finder and Spotlight remain usable when all desktop controls are hidden.
        let needsRecovery = !pet.visible || pet.pass || pet.presenting
        show(needsRecovery ? .pet : nil)
        planner.checkReminders()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{false}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard hub.store.busy || hub.transfer.packing else {return .terminateNow}
        // Allow local copies and atomic exports to commit before a normal quit.
        Task { @MainActor [hub] in
            repeat {
                await hub.store.finishPendingWork()
                await hub.transfer.finishPacking()
            } while hub.store.busy || hub.transfer.packing
            sender.reply(toApplicationShouldTerminate:true)
        }
        return .terminateLater
    }
    func applicationWillTerminate(_ notification:Notification) {
        hub.stop()
        companion.chat.clear()
        panel?.clearTransientWindows?()
        planner.flush();ambient.flush();ambient.stopAll();jobs.stop()
        updateMenuBarIcon(false)
    }
    func menuNeedsUpdate(_ m:NSMenu){fill(m)}
    func menu()->NSMenu {let m=NSMenu();fill(m);return m}
    private func fill(_ m:NSMenu) {
        m.removeAllItems()
        m.addItem(CommandItem("我的 02"){[weak self] in self?.show(.pet)})
        if companion.chat.enabled && !pet.presenting {
            m.addItem(CommandItem("和 02 聊天"){[weak self] in self?.openConversation()})
        }
        m.addItem(CommandItem("新建桌面便签"){[weak self] in self?.quickNote()})
        if ambient.soundActive {
            m.addItem(CommandItem("停止所有声音"){[weak self] in self?.ambient.stopAll()})
        }
        m.addItem(.separator())
        if pet.presenting {
            m.addItem(CommandItem("结束演示隐藏"){[weak self] in self?.pet.presenting=false})
        } else {
            m.addItem(CommandItem(pet.visible ? "隐藏02":"召回02"){[weak self] in
                guard let self else {return}
                self.setVisible(!self.pet.visible)
            })
        }
        m.addItem(CommandItem("找回桌宠并恢复交互"){[weak self] in self?.nav.reset?()})
        m.addItem(.separator())
        m.addItem(CommandItem("设置…"){[weak self] in self?.show(.prefs)})
        m.addItem(CommandItem("退出 02 · Darling"){NSApp.terminate(nil)})
    }
}

@main enum MainEntry {
    @MainActor static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        #if QA
        do {try runChecks()} catch {print("FAILED",error);exit(1)}
        #else
        let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("02-Darling",isDirectory:true)
        let delegate=DarlingApp(directory:base)
        app.delegate=delegate
        withExtendedLifetime(delegate){app.run()}
        #endif
    }
}
