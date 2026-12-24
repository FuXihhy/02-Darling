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
    var status:NSStatusItem?
    let nav=Navigation()
    let speaker = HoverSpeaker()
    let pet:PetControls
    let planner:PlannerStore
    let jobs:JobStore
    let ambient:AmbientStore
    let directory:URL
    var panel:PetPanel!
    var mainWindow:NSWindow?
    var subs=Set<AnyCancellable>()
    let isolated:Bool
    init(directory:URL,isolated:Bool=false) {
        self.directory=directory;self.isolated=isolated
        let preferences = isolated ? UserDefaults(suiteName:"local.darling.test."+directory.lastPathComponent)! : .standard
        pet=PetControls(preferences)
        planner=PlannerStore(directory:directory, preferences:preferences)
        ambient=AmbientStore(directory:directory)
        jobs=JobStore(directory:directory)
        super.init()
    }
    func connect(){
        panel=PetPanel(pet)
        panel.surface.onHover = { [weak self] change in
            guard let self else { return }
            self.speaker.respond(change, to: self.panel, planner: self.planner, jobs: self.jobs)
        }
        panel.surface.showHome={ [weak self] in self?.show(.pet) }
        panel.surface.newNote={ [weak self] in self?.quickNote() }
        panel.onMove={ [weak self] in self?.jobs.followPetIfNeeded() }
        planner.onShowCalendar={ [weak self] in self?.show(.planner) }
        planner.onShowNotes={ [weak self] in self?.show(.notes) }
        nav.reset={ [weak self] in self?.pet.presenting=false;self?.panel.resetPosition() }
        jobs.onShowHome=panel.surface.showHome
        jobs.onShowJobs={ [weak self] in self?.show(.jobs) }
        jobs.petFrame={ [weak self] in self?.panel?.jobAnchor }
        jobs.petLevel={ [weak self] in self?.panel?.level ?? .floating }
        jobs.canAddReminder={ [weak self] in self?.planner.blocked == false }
        jobs.onReminder={ [weak self] title,date,url in self?.planner.addReminder(title:title,date:date,link:url) }
        jobs.onEvent={ [weak self] kind in
            let map:[String:Routine]=["running":.busy,"waiting":.ask,"completed":.nod,"error":.upset]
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
            if hidden {ambient.stopAll()}
        }.store(in:&subs)
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        connect()
        configureEditMenu()
        let tray = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        tray.button?.image=Self.menuIcon()
        tray.button?.toolTip="02 · Darling"
        let primary=menu();primary.delegate=self;tray.menu=primary;status=tray
        panel.sync()
        if !CommandLine.arguments.contains("--background") {show(.pet)}
        planner.restorePins()

    }
    // A small, mirrored wing and horn on each side of a single heart.
    static func menuIcon() -> NSImage {
        let icon = NSImage(size:NSSize(width:24,height:18), flipped:true) { _ in
            guard let g=NSGraphicsContext.current?.cgContext else {return false}
            g.setFillColor(CGColor(gray:0,alpha:1))
            for side in [-1.0,1.0] {
                g.saveGState()
                g.translateBy(x:12,y:0)
                g.scaleBy(x:side,y:1)
                g.move(to:CGPoint(x:-0.1,y:6))
                g.addCurve(to:CGPoint(x:4.1,y:4.2),control1:CGPoint(x:1,y:4.6),control2:CGPoint(x:2.6,y:3.9))
                g.addLine(to:CGPoint(x:6.1,y:0.7))
                g.addLine(to:CGPoint(x:6.7,y:6.3))
                g.addCurve(to:CGPoint(x:-0.1,y:17),control1:CGPoint(x:8.3,y:10),control2:CGPoint(x:3.4,y:13.6))
                g.closePath()
                g.fillPath()
                g.move(to:CGPoint(x:8.4,y:7.4))
                g.addLine(to:CGPoint(x:11.9,y:5.8))
                g.addQuadCurve(to:CGPoint(x:8.3,y:10.6),control:CGPoint(x:11.7,y:9.4))
                g.addLine(to:CGPoint(x:10.6,y:10.3))
                g.addQuadCurve(to:CGPoint(x:6.6,y:13.4),control:CGPoint(x:9.6,y:12.8))
                g.addQuadCurve(to:CGPoint(x:8.4,y:7.4),control:CGPoint(x:8.7,y:10.1))
                g.fillPath()
                g.restoreGState()
            }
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
        let host=NSHostingView(rootView:DarlingHome(nav:nav,pet:pet,planner:planner,jobs:jobs,ambient:ambient))
        host.sizingOptions = [.minSize]
        win.contentView=host;win.contentMinSize=NSSize(width:850,height:565)
        win.setContentSize(NSSize(width:942,height:618));win.center()
        if !isolated {win.setFrameAutosaveName("Darling-main-v1")}
        mainWindow=win
        return win
    }
    func show(_ tab:SectionID?=nil){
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
        !planner.requestClearOnClose(sender)
    }
    func windowWillClose(_ note:Notification) {
        if note.object as? NSWindow === mainWindow {nav.sound=false;nav.timer=false;planner.flush()}
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        show();planner.checkReminders();return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{false}
    func applicationWillTerminate(_ notification:Notification) {
        planner.flush();ambient.flush();ambient.stopAll();jobs.stop()
        if let status {NSStatusBar.system.removeStatusItem(status)}
    }
    func menuNeedsUpdate(_ m:NSMenu){fill(m)}
    func menu()->NSMenu {let m=NSMenu();fill(m);return m}
    private func fill(_ m:NSMenu) {
        m.removeAllItems()
        m.addItem(CommandItem("我的 02"){[weak self] in self?.show(.pet)})
        m.addItem(CommandItem("新建桌面便签"){[weak self] in self?.quickNote()})
        if ambient.soundActive {
            m.addItem(CommandItem("停止所有声音"){[weak self] in self?.ambient.stopAll()})
        }
        m.addItem(.separator())
        if pet.presenting {
            m.addItem(CommandItem("结束演示隐藏"){[weak self] in self?.pet.presenting=false})
        } else {
            m.addItem(CommandItem(pet.visible ? "隐藏桌宠":"显示桌宠"){[weak self] in self?.pet.visible.toggle()})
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
