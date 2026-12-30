import AppKit

/// The public AppKit API has no real trackpad event constructor. Run the
/// actual non-key panel dispatch without posting to any system input queue.
private final class PinchInput: NSEvent, @unchecked Sendable {
    weak var owner: NSWindow?
    var sample: CGFloat = 0
    var moment: Double = 0
    var kind: NSEvent.Phase = []
    var flags: NSEvent.ModifierFlags = []
    var point = CGPoint.zero
    override var type: NSEvent.EventType { .magnify }
    override var window: NSWindow? {owner}
    override var windowNumber: Int {owner?.windowNumber ?? 0}
    override var locationInWindow: CGPoint {point}
    override var modifierFlags: NSEvent.ModifierFlags {flags}
    override var phase: NSEvent.Phase {kind}
    override var magnification: CGFloat {sample}
    override var timestamp: TimeInterval {moment}
}

private final class TestContact: NSTouch, @unchecked Sendable {
    let position:CGPoint
    private let state:NSTouch.Phase
    private let mockRest:Bool
    private let finger:NSNumber
    init(x:CGFloat,y:CGFloat=40,phase:NSTouch.Phase = .moved,rest:Bool=false,id:Int?=nil) {
        finger=NSNumber(value:id ?? (x>130 ? 2:1))
        position=CGPoint(x:x/400,y:y/250);state=phase;mockRest=rest;super.init()
    }
    override var identity:any NSCopying & NSObjectProtocol {finger}
    override var phase:NSTouch.Phase {state}
    override var normalizedPosition: CGPoint {position}
    override var deviceSize: CGSize {CGSize(width:400,height:250)}
    override var isResting:Bool {mockRest}
    override var type:NSTouch.TouchType {.indirect}
    override var hash:Int {ObjectIdentifier(self).hashValue}
    override func isEqual(_ object:Any?) -> Bool {self === (object as? TestContact)}
}
private final class ContactInput:NSEvent,@unchecked Sendable {
    var pair:Set<NSTouch>=[]
    var moment:TimeInterval=1500
    var flags:NSEvent.ModifierFlags=[]
    override var type:NSEvent.EventType {.gesture}
    override var timestamp:TimeInterval {moment}
    override var modifierFlags:NSEvent.ModifierFlags {flags}
    override func touches(matching phase:NSTouch.Phase, in view:NSView?) -> Set<NSTouch> {
        precondition((phase == .touching && view != nil) || (phase == .any && view == nil))
        return pair
    }
}

/// Fabricated records only. No device, system input queue or real touches.
private func checkTrackpadPair() {
    func frame(_ x:Float=0.5,y:Float=0.5,state:Int32=4,count:Int=2)->[CGPoint] {
        var bytes=[UInt8](repeating:0,count:5*96)
        return bytes.withUnsafeMutableBytes { (buffer:UnsafeMutableRawBufferPointer) in
            for i in 0..<5 {
                buffer.storeBytes(of:i==1 ? state:Int32(3),toByteOffset:i*96+20,as:Int32.self)
                buffer.storeBytes(of:i==1 ? x:Float(0.25),toByteOffset:i*96+32,as:Float.self)
                buffer.storeBytes(of:y,toByteOffset:i*96+36,as:Float.self)
            }
            return TrackpadPair.points(buffer.baseAddress,count:count)
        }
    }
    let narrow=frame(),wide=frame(0.625),three=frame(count:3)
    precondition(narrow == [CGPoint(x:100,y:125),CGPoint(x:200,y:125)])
    precondition(TrackpadPair.points(nil,count:2).isEmpty && frame(count:0).isEmpty && frame(count:1).isEmpty)
    precondition(three.count==3 && frame(count:5).count==3)
    precondition(frame(-0.01).isEmpty && frame(y:1.01).isEmpty && frame(.nan).isEmpty && frame(y:.nan).isEmpty)
    precondition(frame(state:2).isEmpty && frame(state:5).isEmpty)
    var pinch=CargoGesture(),time=1.0
    func sample(_ points:[CGPoint],_ intent:CargoGesture.Result = .open)->CargoGesture.Result {
        time+=0.015
        return pinch.touching(points,enabled:true,at:time,intent:intent)
    }
    precondition(sample(narrow) == .none && sample(wide) == .open && sample([]) == .none)
    precondition(sample(wide,.close) == .none && sample(narrow,.close) == .close && sample([]) == .none)
    precondition(sample(narrow) == .none && sample(frame(y:0.625)) == .none && sample([]) == .none)
    precondition(sample(narrow) == .none && sample(three) == .none && sample(narrow) == .none && sample(wide) == .none)
    print("PASS simulated trackpad records, invalid samples, spread, pinch, parallel motion and extra fingers")
}

@MainActor func checkPinch(_ root: URL) async throws {
    checkTrackpadPair()
    checkFaceMask()
    let demo=DarlingApp(directory:root,isolated:true)
    demo.pet.visible=false;demo.pet.hideFullScreen=false;demo.connect();demo.configureEditMenu()
    let panel=demo.panel!,view=panel.surface,hub=demo.hub
    panel.alphaValue=0;panel.ignoresMouseEvents=true
    demo.pet.visible=true;panel.sync()
    defer {
        demo.mainWindow?.close()
        hub.stop()
        panel.orderOut(nil)
        demo.jobs.stop()
        UserDefaults.standard.removePersistentDomain(forName:"local.darling.test."+root.lastPathComponent)
    }
    let height=demo.pet.height
    var time=1000.0
    func input(_ value:CGFloat,_ phase:NSEvent.Phase=[],option:Bool=false,window:NSWindow?=nil)->PinchInput {
        let e=PinchInput()
        let w=window ?? panel
        e.owner=w;e.point=CGPoint(x:w.frame.width*0.5,y:w.frame.height*0.63)
        time+=0.014;e.moment=time
        e.kind=phase;e.sample=value;e.flags=option ? .option:[]
        return e
    }
    var open:Bool {hub.window?.isVisible==true}
    precondition(!panel.canBecomeKey && !panel.isKeyWindow && view.allowedTouchTypes.contains(.indirect))
    let trace=hub.trace
    precondition(!trace.running && !FileManager.default.fileExists(atPath:trace.url.path))
    hub.tracePinch()
    precondition(trace.running && trace.url.deletingLastPathComponent().path==root.path)
    trace.sample(at:CGPoint(x:panel.frame.minX-10,y:panel.frame.midY))
    trace.sample(at:CGPoint(x:panel.frame.midX,y:panel.frame.maxY-panel.frame.height*0.4))
    for edge:PeekEdge? in [nil,.left,.right,.top,.bottom] {
        demo.pet.edge=edge
        demo.pet.height += 0.25
        panel.sync()
        let baseline=demo.pet.height
        for n in 0..<4 {panel.sendEvent(input(0.024,n==0 ? .began:.changed))}
        precondition(open && !panel.isKeyWindow && demo.pet.height==baseline)
        hub.close()
        panel.sendEvent(input(0.16,.changed))
        panel.sendEvent(input(0,.ended))
        precondition(!open)
    }
    demo.pet.edge=nil;demo.pet.height=height;panel.sync()
    panel.sendEvent(input(0.05,.began))
    panel.sendEvent(input(0.08,.cancelled))
    precondition(!open)
    panel.sendEvent(input(0.09,[]))
    precondition(open)
    let drawer=hub.window!
    drawer.sendEvent(input(-0.1,.began,window:drawer))
    precondition(!open)
    time+=0.8
    panel.sendEvent(input(0.09,[]))
    precondition(open)
    panel.sendEvent(input(0,.ended))
    panel.sendEvent(input(-0.10,.began))
    panel.sendEvent(input(0,.ended))
    precondition(!open)
    print("PASS non-key PetPanel.sendEvent, short spread, four edge positions, single trigger, pinch back on both surfaces and recovery after missing phases")

    func pair(_ a:CGFloat,_ b:CGFloat,_ y:CGFloat=40,option:Bool=false) {
        time+=0.015
        view.handleContacts([CGPoint(x:a,y:y),CGPoint(x:b,y:y)],option:option,at:time)
    }
    func lift(){view.handleContacts([],option:false,at:time)}
    pair(90,170);pair(90,170,61);pair(79,181,70);lift()
    precondition(!open,"parallel scroll should not open")
    pair(90,170);view.handleContacts([.zero,.zero,.zero],option:false,at:time)
    pair(85,175);pair(75,185);lift()
    precondition(!open,"three fingers")
    pair(90,170);pair(86,174)
    precondition(open)
    hub.close()
    panel.sendEvent(input(0.1,.began))
    panel.sendEvent(input(0,.ended))
    pair(70,190);lift()
    precondition(!open,"contacts and magnify opened twice")
    pair(90,170);panel.sendEvent(input(0.1,.began))
    panel.sendEvent(input(0,.ended))
    precondition(open)
    hub.close();pair(78,182);lift()
    precondition(!open,"magnify then contacts opened twice")
    pair(90,170,option:true);pair(70,190,option:true);lift()
    precondition(!open)
    panel.sendEvent(input(0.2,.began,option:true))
    panel.sendEvent(input(0,.ended,option:true))
    precondition(!open && demo.pet.height>height)
    hub.magnifyOpens=false
    pair(90,170);pair(65,195);lift()
    precondition(!open)
    panel.sendEvent(input(-0.25,.began))
    panel.sendEvent(input(0,.ended))
    precondition(!open && demo.pet.height<height)
    hub.magnifyOpens=true
    demo.pet.pass=true;panel.sendEvent(input(0.2,.began));precondition(!open)
    demo.pet.pass=false
    demo.pet.presenting=true;panel.sendEvent(input(0.2,.began));precondition(!open)
    demo.pet.presenting=false
    print("PASS two-contact spread without magnify, contact/native deduplication in either order, scroll, three fingers, click-through, presentation, Option and resize mode")

    let raw=ContactInput()
    raw.pair=[TestContact(x:90),TestContact(x:170)]
    view.touchesBegan(with:raw)
    raw.pair=[TestContact(x:86),TestContact(x:174)]
    view.touchesMoved(with:raw)
    precondition(open)
    raw.pair=[]
    view.touchesEnded(with:raw)
    raw.pair=[TestContact(x:86),TestContact(x:174)]
    view.touchesBegan(with:raw)
    raw.pair=[TestContact(x:90),TestContact(x:170)]
    view.touchesMoved(with:raw)
    precondition(!open)
    view.touchesCancelled(with:raw)
    raw.pair=[TestContact(x:68),TestContact(x:192)]
    view.touchesBegan(with:raw)
    precondition(!open)
    raw.pair=[]
    view.touchesEnded(with:raw)
    print("PASS simulated NSTouch events through the view responder, normalized spacing, close, cancellation and lift")

    precondition(view.wantsRestingTouches && panel.isVisible)
    let wasPaused=view.paused
    view.paused=false;panel.ignoresMouseEvents=false
    var dispatched=0
    func packet(_ x:CGFloat, _ phase:NSTouch.Phase, y:CGFloat=40, firstID:Int=1,
                shelf:Bool=false,option:Bool=false) {
        time+=0.015;raw.moment=time
        raw.flags=option ? .option:[]
        raw.pair=[TestContact(x:90,y:y,phase:phase,rest:true,id:firstID),
                  TestContact(x:x,y:y,phase:phase,id:firstID+1)]
        if shelf {drawer.dispatchTouches(raw) {dispatched+=1}}
        else {view.dispatchTouches(raw) {dispatched+=1}}
    }
    time=raw.moment
    packet(170,.began);packet(170,.moved,y:63);packet(185,.ended,y:68)
    precondition(!open)
    packet(170,.began);packet(192,.cancelled)
    precondition(!open)
    packet(170,.began);packet(185,.ended)
    precondition(open)
    hub.close()
    packet(170,.began);packet(182,.moved)
    precondition(open)
    hub.close();packet(192,.ended)
    precondition(!open && dispatched==10)
    raw.pair=[]
    view.dispatchTouches(raw) {pair(90,170);pair(82,178);lift()}
    precondition(open)
    hub.close()

    // An interrupted scroll or three-finger swipe must not poison the next pair.
    packet(170,.began);packet(170,.moved,y:64);packet(188,.moved,y:65)
    precondition(!open)
    packet(170,.began);packet(184,.ended)
    precondition(open,"new spread after a scroll with no lift")
    hub.close()
    packet(170,.began)
    raw.pair.insert(TestContact(x:230,phase:.began,id:3))
    time+=0.015;raw.moment=time
    view.dispatchTouches(raw) {}
    packet(170,.moved);packet(185,.moved)
    precondition(!open,"remaining two fingers of a three-finger swipe")
    packet(170,.began);packet(184,.moved)
    precondition(open,"new spread after a missing three-finger lift")
    packet(184,.moved,firstID:4);packet(170,.ended,firstID:4)
    precondition(!open,"new identities without an explicit began")
    print("PASS recovery from missing lift after scroll and three fingers, changed touch identities without began")

    for _ in 0..<4 {
        packet(170,.began);packet(184,.ended);precondition(open)
        packet(184,.began);packet(170,.ended);precondition(!open)
    }
    packet(170,.began);packet(184,.moved)
    precondition(open)
    time+=1
    panel.sendEvent(input(-0.10,.began));panel.sendEvent(input(0,.ended))
    precondition(!open,"stale claimed pair suppressed a new magnify")
    print("PASS rapid independent open and close gestures and native pinch after a missing contact lift")

    hub.open()
    precondition(hub.window===drawer && drawer.contentView?.allowedTouchTypes.contains(.indirect)==true &&
                 drawer.contentView?.wantsRestingTouches==true)
    let ignored=drawer.ignoresMouseEvents
    drawer.ignoresMouseEvents=false
    let previous=dispatched
    packet(184,.began,shelf:true);packet(184,.moved,y:66,shelf:true);packet(170,.ended,y:68,shelf:true)
    precondition(open,"scroll on shelf")
    packet(184,.began,shelf:true,option:true);packet(170,.ended,shelf:true,option:true)
    precondition(open,"Option on shelf")
    packet(184,.began,shelf:true);packet(170,.ended,shelf:true)
    precondition(!open && dispatched==previous+7,"shelf must close on lift and forward ordinary events")
    hub.open()
    drawer.sendEvent(input(-0.05,.began,window:drawer))
    precondition(open)
    hub.close();hub.open()
    drawer.sendEvent(input(-0.05,.changed,window:drawer))
    precondition(open,"reopened shelf retained partial magnification")
    drawer.sendEvent(input(-0.06,.changed,window:drawer))
    precondition(!open)
    drawer.ignoresMouseEvents=ignored
    print("PASS shelf contact-only pinch with resting thumb on lift, ordinary dispatch, scroll, Option and window reuse")

    // Simulate only this process's Space notification. These transparent
    // windows don't participate in the real Window Server's Space transition.
    packet(170,.began)
    panel.sendEvent(input(0.06,.began))
    NSWorkspace.shared.notificationCenter.post(name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
    panel.restoreIfNeeded()
    precondition(!panel.isKeyWindow && view.allowedTouchTypes.contains(.indirect) && view.wantsRestingTouches)
    view.paused=false;panel.ignoresMouseEvents=false
    packet(186,.moved)
    panel.sendEvent(input(0.04,.changed))
    precondition(!open,"cross-Space fragments were joined")
    panel.sendEvent(input(0.05,.changed))
    precondition(open)
    packet(190,.began);packet(170,.ended)
    precondition(!open)
    packet(175,.began);packet(160,.moved);packet(188,.ended)
    precondition(open,"opposite initial movement consumed a spread")
    packet(190,.began);packet(172,.ended)
    precondition(!open)
    // Two independent paths can report the same opening while the shelf
    // is relocating. A genuine reverse action must still take effect.
    let before=try String(contentsOf:trace.url,encoding:.utf8).components(separatedBy:"action=open ").count
    hub.backgroundAction(.open,target:.pet)
    view.applyPinch(.open)
    precondition(open)
    let after=try String(contentsOf:trace.url,encoding:.utf8).components(separatedBy:"action=open ").count
    precondition(after==before+1)
    hub.backgroundAction(.close,target:.pet)
    precondition(!open)
    hub.backgroundAction(.open,target:.pet)
    hub.backgroundAction(.close,target:.shelf)
    precondition(!open)
    print("PASS simultaneous panel and trackpad open once, immediate close on face and inside shelf")
    print("PASS simulated Space change discards partial touches and magnification, new pair works without key focus, initial wrong direction recovers")

    panel.ignoresMouseEvents=true
    packet(170,.began);packet(186,.ended)
    precondition(!open)
    view.paused=wasPaused
    print("PASS window packets without view callbacks, resting thumb, final span on lift, scroll, cancel, single trigger, empty packet fallback and mouse pass-through")
    trace.stop()
    let log=try String(contentsOf:trace.url,encoding:.utf8)
    for expected in ["packet.panel","touch.panel","inside=false","inside=true","hit=true","panel.magnify","magnify.view","magnify.block reason=clickThrough",
                     "touch.view","result=open","action=open","open ordered visible=true","action=close",
                     "packet.shelf","action=close surface=shelf","space changed","space settled","stop"] {
        precondition(log.contains(expected),"trace missing "+expected)
    }
    let attrs=try FileManager.default.attributesOfItem(atPath:trace.url.path)
    precondition((attrs[.posixPermissions] as? NSNumber)?.intValue==0o600)
    precondition(!log.contains(root.path) && !log.contains("locationInWindow") && !log.contains("normalizedPosition"))
    trace.start(panel,monitor:false,seconds:0.05)
    try await Task.sleep(for:.milliseconds(270))
    let newLog=try String(contentsOf:trace.url,encoding:.utf8)
    precondition(!trace.running && newLog.contains("stop") && !newLog.contains("panel.magnify"))
    print("PASS independent pinch trace near, inside, alpha hit, dispatch, reject reasons, action, visibility, private mode, overwrite and timeout")

    demo.show(.pet)
    try await Task.sleep(for:.milliseconds(240))
    func preview(_ parent:NSView)->PetSurface? {
        if let surface=parent as? PetSurface,!surface.desktop {return surface}
        return parent.subviews.lazy.compactMap{preview($0)}.first
    }
    guard let thumbnail=preview(demo.mainWindow!.contentView!) else {preconditionFailure("preview not mounted")}
    precondition(thumbnail.allowedTouchTypes.contains(.indirect))
    thumbnail.magnify(with:input(0.10,.began,window:demo.mainWindow!))
    precondition(open)
    thumbnail.magnify(with:input(0,.ended,window:demo.mainWindow!))
    thumbnail.magnify(with:input(-0.10,.began,window:demo.mainWindow!))
    precondition(!open)
    print("PASS real SwiftUI-mounted pet preview has the same open and close path")
}

/// Exercise the actual composited alpha mask, not a bounding box or head approximation.
@MainActor private func checkFaceMask() {
    var points=0
    for height in [120.0,192.0,520.0] {
        for edge:PeekEdge? in [nil,.left,.right,.top,.bottom] {
            for scale in [1.0,2.0] {
                for t in [0.0,1.634] {
                    autoreleasepool {
                        let pose=PetPose(time:t,edge:edge)
                        let design=edge?.designSize ?? CGSize(width:1220,height:1710)
                        let bounds=CGRect(x:0,y:0,width:(design.width*height/1435).rounded(),
                                          height:(design.height*height/1435).rounded())
                        let s=min(bounds.width/1220,bounds.height/1710)
                        let canvas=CGAffineTransform(translationX:bounds.midX-502*s,y:bounds.midY-630*s).scaledBy(x:s,y:s)
                        let map=edge?.transform(bounds,pose:pose) ?? Motion(pose).skull.concatenating(canvas)
                        let frame=Illustration.shared.frame(pose:pose,size:bounds.size,scale:scale)!
                        let before=points
                        for x in stride(from:380,through:716,by:21) {
                            for y in stride(from:325,through:527,by:18) {
                                let p=CGPoint(x:x,y:y).applying(map)
                                guard bounds.contains(p) else {continue}
                                precondition(Illustration.hit(frame,at:p,in:bounds),"visible face missed")
                                points+=1
                            }
                        }
                        precondition(points-before>=180)
                    }
                }
            }
        }
    }
    print("PASS 60 full/peek frames, all \(points) in-window face samples hit at both scales and three sizes")
}
