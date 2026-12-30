import SwiftUI
import AppKit
import Combine

struct CargoActions {
    var openFull:()->Void
    var togglePin:()->Void
    var isPinned:Bool
    var makeTodo:([UUID])->Void
    var handoff:([UUID])->Void
    var close:()->Void
    var spotlight:[UUID]=[]
    var extractTasks:(([UUID])->Void)?=nil
}

final class CargoPanel:NSPanel {
    private var pinch=CargoGesture()
    weak var trace:PinchTrace?
    private var localMagnify:Any?
    func prepareInput() {
        pinch=CargoGesture()
        guard localMagnify == nil else {return}
        localMagnify=NSEvent.addLocalMonitorForEvents(matching:.magnify) { [weak self] event in
            guard let self,event.window === self,self.isVisible,self.isOnActiveSpace,
                  !self.ignoresMouseEvents,self.acceptMagnification(event) else {return event}
            return nil
        }
    }
    override func orderOut(_ sender:Any?) {
        if let localMagnify {NSEvent.removeMonitor(localMagnify);self.localMagnify=nil}
        pinch=CargoGesture()
        super.orderOut(sender)
        trace?.record("close ordered visible=\(isVisible)")
    }
    private func acceptMagnification(_ event:NSEvent)->Bool {
        guard isVisible,attachedSheet == nil,!event.modifierFlags.contains(.option),
              NSEvent.pressedMouseButtons==0 else {return false}
        collapseGesture(event.magnification,phase:event.phase,at:event.timestamp)
        return true
    }
    override func sendEvent(_ event:NSEvent) {
        if event.type == .magnify,acceptMagnification(event) {return}
        if event.type == .gesture {
            dispatchTouches(event) {super.sendEvent(event)}
            return
        }
        super.sendEvent(event)
    }
    func dispatchTouches(_ event:NSEvent,send:()->Void) {
        let permitted=isVisible && !ignoresMouseEvents && attachedSheet == nil &&
            !event.modifierFlags.contains(.option) && NSEvent.pressedMouseButtons==0
        let result=pinch.packet(event,enabled:permitted,intent:.close,trace:trace,source:"shelf")
        send() // keep scrolling, drag selection and other normal AppKit handling
        if result == .close {collapse()}
    }
    func collapseGesture(_ delta:CGFloat,phase:NSEvent.Phase,at time:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        guard isVisible else {return}
        let result=pinch.update(delta,phase:phase,preferCargo:true,option:false,at:time,intent:.close)
        trace?.stream("magnify.shelf","phase=\(phase.rawValue) result=\(result)",force:result == .close)
        if result == .close {collapse()}
    }
    private func collapse() {
        guard isVisible,attachedSheet == nil else {return}
        trace?.record("action=close surface=shelf")
        orderOut(nil)
    }
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {true}
    override func cancelOperation(_ sender:Any?) {orderOut(nil)}
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers=="w" {orderOut(nil);return true}
        return super.performKeyEquivalent(with:event)
    }
}

private struct SmallHold:View {
    @ObservedObject var hub:CargoHub
    var body:some View {
        CargoView(store:hub.store,compact:true,actions:hub.actions(compact:true))
            .clipShape(RoundedRectangle(cornerRadius:19,style:.continuous))
    }
}

/// The panel and the full shelf are projections of one store; no clipboard history.
@MainActor final class CargoHub:ObservableObject {
    let store:CargoStore
    let todo:TodoStore
    let transfer=CargoTransfer()
    private weak var app:DarlingApp?
    private let prefs:UserDefaults
    let isolated:Bool
    let trace:PinchTrace
    func tracePinch() {
        guard let panel=app?.panel else {return}
        trace.start(panel,monitor:!isolated)
    }
    private(set) var window:CargoPanel?
    // Moving the shelf between Spaces can take a few frames. A second
    // input path must not repeat the move while isOnActiveSpace catches up.
    private var orderedAt = -Double.infinity
    func resetSpaceGesture() {
        orderedAt = -Double.infinity
        if let window,window.isVisible {window.prepareInput()}
    }
    var pinchIntent:CargoGesture.Result? {
        guard let window,window.isVisible else {return .open}
        if isolated || ProcessInfo.processInfo.systemUptime-orderedAt<0.20 {return .close}
        guard window.isOnActiveSpace else {return .open}
        return window.occlusionState.contains(.visible) ? .close:nil
    }
    private var receipt:AnyCancellable?
    private var progress:AnyCancellable?
    private var wake:AnyCancellable?
    private var taskSheet:NSWindow?
    private let taskDelegate=CargoSheetDelegate()
    private var monitor:AnyCancellable?
    private var lastCatch = -Double.infinity
    private var lastLine = -Double.infinity
    private var edgeStart:TimeInterval?
    private var edgeLast = -Double.infinity
    private var waitingForDrop=false
    private(set) var ackUntil:TimeInterval=0
    let shortcut=CargoShortcut()
    @Published var pinned=false {
        didSet {window?.level=pinned ? .floating:.normal}
    }
    let backgroundPinch=BackgroundPinch()
    @Published var assistPinch:Bool {
        didSet {
            prefs.set(!assistPinch,forKey:"cargo.disableBackgroundPinch")
            backgroundPinch.stop()
        }
    }
    @Published var magnifyOpens:Bool {
        didSet {
            prefs.set(!magnifyOpens,forKey:"cargo.pinchResizes")
            app?.panel?.surface.stopPinch()
            app?.panel?.surface.invalidate()
        }
    }
    @Published var edgeEnabled:Bool {
        didSet {prefs.set(edgeEnabled,forKey:"cargo.openAtEdge")}
    }
    @Published var key:String {
        didSet {
            guard oldValue != key else {return}
            prefs.set(key,forKey:"cargo.key")
            registerKey()
        }
    }
    @Published var keyUnavailable=false

    init(planner:PlannerStore,directory:URL,preferences:UserDefaults,isolated:Bool) {
        prefs=preferences;self.isolated=isolated
        trace=PinchTrace(folder:isolated ? directory:nil)
        assistPinch = !preferences.bool(forKey:"cargo.disableBackgroundPinch")
        magnifyOpens = !preferences.bool(forKey:"cargo.pinchResizes")
        edgeEnabled=preferences.bool(forKey:"cargo.openAtEdge")
        key=preferences.string(forKey:"cargo.key") ?? ""
        store=CargoStore(directory:directory)
        todo=TodoStore(planner:planner,directory:directory)
        store.protectedIDs={ [weak self] in
            guard let self else {return []}
            if todo.blocked {return Set(store.items.map(\.id))}
            return todo.protectedIDs
        }
    }

    func backgroundTarget(at point:CGPoint)->BackgroundPinch.Target? {
        guard !isolated,assistPinch,magnifyOpens,let app,!app.pet.presenting,
              !app.trip.active,!NSEvent.modifierFlags.contains(.option),
              NSEvent.pressedMouseButtons==0,let pet=app.panel else {return nil}
        let overPet=pet.frame.contains(point) && !pet.ignoresMouseEvents && pet.isVisible &&
            pet.isOnActiveSpace && pet.surface.allowsPad(at:point)
        let overShelf=window.map{$0.isVisible && $0.frame.contains(point) && $0.isOnActiveSpace &&
            !$0.ignoresMouseEvents && $0.attachedSheet == nil} ?? false
        guard overPet || overShelf else {return nil}
        let top=NSWindow.windowNumber(at:point,belowWindowWithWindowNumber:0)
        if overPet && top==pet.windowNumber {return .pet}
        if overShelf && top==window?.windowNumber {return .shelf}
        return nil
    }
    func backgroundAction(_ result:CargoGesture.Result,target:BackgroundPinch.Target) {
        if target == .pet {
            app?.panel?.surface.applyPinch(result)
        } else if result == .close {
            trace.record("action=close surface=shelf")
            close()
        }
    }

    func connect(_ app:DarlingApp) {
        self.app=app
        app.panel.surface.cargo=self
        app.panel.surface.registerForDraggedTypes(CargoStore.acceptedTypes)
        registerKey()
        store.cleanExpired()
        wake=NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didWakeNotification)
            .receive(on:DispatchQueue.main).sink { [weak self] _ in self?.store.cleanExpired() }
        todo.onNote={ [weak app] id in
            guard let app,app.planner.note(id) != nil else {return}
            app.planner.selectedNote=id
            app.show(.notes)
        }
        todo.onCalendar={ [weak app] date in app?.planner.selectedDay=date;app?.show(.planner) }
        todo.onCargo={ [weak self] ids in self?.showFull(ids) }
        todo.onHandoff={ [weak self] ids,title,id in self?.handoff(ids,title:title,todoID:id) }
        todo.onComplete={ [weak self] in self?.say("又完成一件。Darling，做得好！",pose:.cheer) }
        todo.linkedJob={ [weak self] id in
            self?.app?.jobs.jobs.first(where:{$0.id==id})?.status.rawValue ?? self?.transfer.status(for:id)
        }
        todo.onJob={ [weak self] in self?.transfer.openThread($0) }
        transfer.didStart={ [weak self] id,job in
            if let id {self?.todo.associate(id,jobID:job)}
            self?.app?.jobs.refresh()
        }
        transfer.didFinish={ [weak self] in
            self?.app?.jobs.refresh()
            self?.todo.objectWillChange.send()
        }
        monitor=app.jobs.$jobs.dropFirst().sink { [weak self] _ in
            guard let self, self.todo.items.contains(where:{$0.jobID != nil}) else {return}
            self.todo.objectWillChange.send()
        }
        receipt=store.$items.dropFirst().sink { [weak self] items in
            guard let self else {return}
            self.app?.panel?.surface.invalidate()
            guard self.waitingForDrop,items.count>self.store.items.count else {return}
            self.waitingForDrop=false
            self.ackUntil=ProcessInfo.processInfo.systemUptime+2.8
            self.say("收好啦，舱里有 \(items.count) 件。",pose:.nod)
        }
        progress=store.$busy.dropFirst().sink { [weak self] busy in
            guard let self,!busy,self.waitingForDrop else {return}
            self.waitingForDrop=false
            if !self.store.message.isEmpty {self.open()}
        }
    }
    private func registerKey() {
        guard !isolated else {return}
        keyUnavailable = !shortcut.install(key) { [weak self] in
            guard let self, self.app?.pet.presenting==false else {return}
            self.open()
            _=self.receive(.general)
        }
    }
    func actions(compact:Bool=false,spotlight:[UUID]=[])->CargoActions {
        CargoActions(openFull:{ [weak self] in
            if compact {self?.showFull([])} else {self?.open()}
        },togglePin:{ [weak self] in self?.pinned.toggle() },isPinned:pinned,
        makeTodo:{ [weak self] ids in self?.makeTodo(ids) },
        handoff:{ [weak self] ids in self?.handoff(ids) },
        close:{ [weak self] in self?.close() },spotlight:spotlight,
        extractTasks:{ [weak self] ids in self?.extract(ids) })
    }
    func showFull(_ ids:[UUID]) {
        guard let app else {return}
        app.nav.cargoSpotlight=ids
        if !pinned {close()}
        app.show(.cargo)
    }
    private func makeTodo(_ ids:[UUID]) {
        if !pinned {close()}
        todo.create(from:ids)
        app?.show(.tasks)
    }
    private func handoff(_ ids:[UUID],title:String="",todoID:UUID?=nil) {
        guard let app,!app.pet.presenting else {return}
        transfer.present(ids:ids,store:store,title:title,todo:todoID,
                         executable:app.companion.chat.cargoExecutable,isolated:isolated)
    }

    private func extract(_ ids:[UUID]) {
        guard !isolated,let app,!app.pet.presenting else {return}
        let text=store.items.filter{ids.contains($0.id) && $0.kind == .text}
            .compactMap(\.text).joined(separator:"\n")
        let lines=Self.taskLines(text)
        guard !lines.isEmpty else {store.message="请先选择包含待办的文字";return}
        if let taskSheet {taskSheet.makeKeyAndOrderFront(nil);return}
        let sheet=NSWindow(contentRect:NSRect(x:0,y:0,width:420,height:320),
                           styleMask:[.titled,.closable],backing:.buffered,defer:false)
        sheet.title="从文字提取待办";sheet.isReleasedWhenClosed=false
        let form=TaskImport(text:lines.joined(separator:"\n")) { [weak self,weak sheet] values in
            sheet?.close()
            guard let self,!values.isEmpty else {return}
            if !self.pinned {self.close()}
            self.todo.importLines(values)
            self.app?.show(.tasks)
        }
        sheet.contentView=NSHostingView(rootView:form)
        sheet.center();sheet.level=window?.level ?? .normal
        sheet.delegate=taskDelegate
        taskDelegate.clear={ [weak self] in self?.taskSheet=nil }
        taskSheet=sheet
        NSApp.activate();sheet.makeKeyAndOrderFront(nil)
    }
    static func taskLines(_ str:String,stripMarkers:Bool=true)->[String] {
        str.components(separatedBy:.newlines).compactMap { line in
            let trimmed=line.trimmingCharacters(in:.whitespaces)
            // Only strip once when building the preview. A dot before a digit
            // belongs to a decimal, date or version, not the list marker.
            let item=stripMarkers ? trimmed.replacingOccurrences(
                of:#"^(?:[-*•·]\s+|\d+(?:[、)]|\.(?!\d))\s*|☐\s*)?(?:\[ \]\s*)?"#,with:"",options:.regularExpression) : trimmed
            return item.isEmpty ? nil:item
        }
    }

    private func say(_ text:String,pose:Routine) {
        guard let app, !isolated, app.pet.hoverTalk, app.pet.visible, app.panel.isVisible,
              !app.pet.presenting,!app.pet.focus,!app.pet.pass,!app.pet.playlist,
              app.pet.pace == .natural,!app.trip.active,app.pet.now != .sleepy,
              app.planner.reminder?.isVisible != true else {return}
        let now=ProcessInfo.processInfo.systemUptime
        guard now-lastLine>7 else {return}
        lastLine=now
        app.pet.play(pose,automatic:true)
        if window?.isVisible != true {
            app.speaker.receipt(text,to:app.panel,planner:app.planner,jobs:app.jobs)
        }
    }
    func prepareCatch() {
        let now=ProcessInfo.processInfo.systemUptime
        guard let pet=app?.pet, !pet.focus,pet.pace == .natural,pet.now==nil,
              !pet.playlist,now-lastCatch>4 else {return}
        lastCatch=now
        pet.play(.tiptoe,automatic:true)
    }
    @discardableResult func receive(_ pb:NSPasteboard)->Bool {
        guard app?.pet.presenting==false else {return false}
        waitingForDrop=true
        let accepted=store.accept(pb)
        if !accepted {waitingForDrop=false;open()}
        return accepted
    }
    func presentation(_ hidden:Bool) {
        if hidden {close();taskSheet?.orderOut(nil);transfer.hide()}
    }
    func anchorMoved() {
        if let app,!app.panel.isVisible {edgeStart=nil}
    }
    func stop() {backgroundPinch.stop();trace.stop();app?.panel?.surface.stopPinch();shortcut.clear();transfer.cancel();close()}

    /// Sample only while dragging at an enabled edge. Never poll the general pasteboard.
    func edgeTick(_ point:CGPoint,time:TimeInterval) {
        guard edgeEnabled,window?.isVisible != true,let screen=app?.panel.screen,
              abs(screen.frame.maxX-point.x)<=7,
              abs(screen.visibleFrame.midY-point.y)<screen.visibleFrame.height*0.32
        else {edgeStart=nil;return}
        if time-edgeLast>0.22 {edgeStart=nil}
        edgeLast=time
        if edgeStart==nil {edgeStart=time;return}
        guard time-(edgeStart ?? time)>0.22 else {return}
        edgeStart=nil
        let pb=NSPasteboard(name:.drag)
        guard pb.availableType(from:CargoStore.acceptedTypes) != nil,
              pb.availableType(from:[.init("local.darling.cargo-ids")]) == nil else {return}
        open(edge:point)
    }
    static func frame(for anchor:CGRect,in area:CGRect,avoiding blocks:[CGRect],size:CGSize)->CGRect {
        func fit(_ x:CGFloat,_ y:CGFloat)->CGRect {
            CGRect(x:max(area.minX,min(x.rounded(),area.maxX-size.width)),
                   y:max(area.minY,min(y.rounded(),area.maxY-size.height)),width:size.width,height:size.height)
        }
        let list=[fit(anchor.minX-12-size.width,anchor.midY-size.height/2),
                  fit(anchor.maxX+12,anchor.midY-size.height/2),
                  fit(anchor.midX-size.width/2,anchor.maxY+12),
                  fit(anchor.midX-size.width/2,anchor.minY-12-size.height)]
        func cost(_ frame:CGRect)->CGFloat {
            ([anchor]+blocks).reduce(0) { sum,r in
                let v=frame.intersection(r)
                return sum + (v.isNull ? 0:v.width*v.height*(r==anchor ? 5:1))
            }
        }
        return list.min{cost($0)<cost($1)} ?? list[0]
    }
    func open(edge:CGPoint?=nil) {
        guard let app,!app.pet.presenting,!app.trip.active else {
            trace.record("open blocked presenting=\(app?.pet.presenting == true) flight=\(app?.trip.active == true)")
            return
        }
        app.closeOverlay()
        let panel:CargoPanel
        if let window {panel=window}
        else {
            panel=CargoPanel(contentRect:CGRect(x:0,y:0,width:408,height:364),
                             styleMask:[.borderless,.nonactivatingPanel,.resizable],backing:.buffered,defer:false)
            panel.title="暂存舱";panel.isReleasedWhenClosed=false
            panel.hidesOnDeactivate=false;panel.isOpaque=false;panel.hasShadow=true
            panel.backgroundColor = .clear;panel.animationBehavior = .none
            panel.isFloatingPanel=false
            panel.level=pinned ? .floating:.normal
            panel.collectionBehavior=[.moveToActiveSpace,.ignoresCycle]
            panel.minSize=NSSize(width:360,height:310)
            let host=NSHostingView(rootView:SmallHold(hub:self))
            host.sizingOptions=[]
            host.allowedTouchTypes.insert(.indirect)
            host.wantsRestingTouches=true
            panel.trace=trace
            panel.contentView=host
            if isolated {panel.alphaValue=0;panel.ignoresMouseEvents=true}
            window=panel
        }
        let behavior:NSWindow.CollectionBehavior = app.pet.hideFullScreen
            ? [.moveToActiveSpace,.ignoresCycle] : [.moveToActiveSpace,.ignoresCycle,.fullScreenAuxiliary]
        if panel.collectionBehavior != behavior {panel.collectionBehavior=behavior}
        // A shelf that is ordered on the previous Space still reports
        // isVisible. Give moveToActiveSpace a fresh ordering operation.
        if panel.isVisible && !panel.isOnActiveSpace && !isolated && panel.attachedSheet == nil {
            trace.record("open relocate shelf")
            panel.orderOut(nil)
        }
        if !panel.isVisible {panel.prepareInput()}
        if !panel.isVisible || !panel.isOnActiveSpace || panel.screen==nil ||
            (!pinned && panel.screen != app.panel.screen) {
            let area=(app.panel.screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x:0,y:0,width:1024,height:768)
            let anchor=app.panel.jobAnchor ?? CGRect(x:area.midX-1,y:area.midY,width:2,height:2)
            let size=CGSize(width:min(area.width,panel.frame.width),height:min(area.height,panel.frame.height))
            var dest=Self.frame(for:anchor,in:area,avoiding:app.jobs.overlayFrames,size:size)
            if let edge {
                dest.origin.x=area.maxX-size.width
                dest.origin.y=min(area.maxY-size.height,max(area.minY,edge.y-size.height/2))
            }
            panel.setFrame(dest,display:true)
        }
        // A regular orderFront may leave the nonactivating panel behind the
        // active app. Bring it forward once, without making it always-on-top.
        orderedAt=ProcessInfo.processInfo.systemUptime
        if edge == nil && !isolated {panel.makeKeyAndOrderFront(nil)}
        panel.orderFrontRegardless()
        if trace.running {
            trace.record("open ordered visible=\(panel.isVisible) space=\(panel.isOnActiveSpace)")
            DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { [weak self,weak panel] in
                guard let panel, let self, self.trace.running else {return}
                self.trace.record("open settled visible=\(panel.isVisible) space=\(panel.isOnActiveSpace) exposed=\(panel.occlusionState.contains(.visible))")
            }
        }
    }
    func close(){window?.orderOut(nil)}
}

private struct TaskImport:View {
    @State var text:String
    let done:([String])->Void
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("每行一件事，确认后加入待办清单。").font(.headline)
            TextEditor(text:$text).font(.body).padding(6).background(.background,in:RoundedRectangle(cornerRadius:10))
            HStack {
                Spacer()
                Button("取消"){done([])}.keyboardShortcut(.cancelAction)
                Button("添加待办"){done(CargoHub.taskLines(text,stripMarkers:false))}.buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(20).frame(width:420,height:320).tint(.pink)
    }
}
