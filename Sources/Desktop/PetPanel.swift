import AppKit
import SwiftUI
import Combine

@MainActor final class PetSurface: NSView {
    let pet: PetControls
    let desktop: Bool
    var showHome:(() -> Void)?
    var openOrbit:((CGPoint)->Void)?
    var orbitDrag:((CGPoint)->Void)?
    var orbitRelease:((CGPoint)->Void)?
    var closeOverlay:(()->Void)?
    var orbitOpen:(()->Bool)?
    private var menuPress=false
    private var hint:OrbitChoice?
    private var hintTime=0.0
    private var hintSource=SIMD3<Double>.zero
    private func response(at time:Double) -> SIMD3<Double> {
        let t=min(1,max(0,(time-hintTime)/0.14))
        var aim=SIMD3<Double>.zero
        if let hint {aim[hint.rawValue]=1}
        return hintSource + (aim-hintSource)*(t*t*(3-2*t))
    }
    func respondToMenu(_ choice:OrbitChoice?) {
        guard hint != choice else {return}
        let now=ProcessInfo.processInfo.systemUptime
        hintSource=response(at:now)
        hintTime=now;hint=choice;invalidate()
    }
    weak var cargo:CargoHub?
    private var cargoGesture=CargoGesture()
    private let pinchWatch=PetPinchWatch()
    func stopPinch() {
        if desktop {cargo?.backgroundPinch.stop()}
        pinchWatch.stop()
        cargoGesture = .init()
        gestureHeight = nil
    }
    private var inputTracking:NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard desktop,inputTracking == nil else {return}
        let area=NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited],
                                owner:self,userInfo:nil)
        inputTracking=area
        addTrackingArea(area)
    }
    override func mouseEntered(with event:NSEvent) {
        guard desktop,let w=window,!paused else {return}
        updateHit(w,at:convert(event.locationInWindow,from:nil))
    }
    override func mouseExited(with event:NSEvent) {
        if desktop,let w=window,!w.frame.contains(NSEvent.mouseLocation) {stopPinch()}
    }
    // A Space switch can strand a contact sequence on the previous desktop.
    // Re-register indirect touches and recheck even a stationary pointer.
    func resetSpaceInput() {
        stopPinch()
        allowedTouchTypes.remove(.indirect)
        allowedTouchTypes.insert(.indirect)
        wantsRestingTouches=true
        refreshSpaceHit()
    }
    func refreshSpaceHit() {
        lastLocation=CGPoint(x:-1,y:-1)
        if let w=window,w.isVisible,w.isOnActiveSpace,!paused {
            updateHit(w,at:convert(w.convertPoint(fromScreen:NSEvent.mouseLocation),from:nil))
        }
    }
    private let cargoTarget=CargoTarget()
    private var badgePress=false
    private var gestureHeight:Double?
    private var breathingFrames=[Int:CGImage]()
    private var cachedSize=CGSize.zero
    private var cachedScale:Double=0
    private var cachedLook=CGPoint.zero
    private var cachedHeadset=false
    private var paintedBed:CGAffineTransform?
    private var dragAudio=0.0
    var newNote:(() -> Void)?
    var holding:((Bool)->Void)?
    var drag:((CGPoint,CGPoint,CGPoint)->Void)?
    var finishedDrag:((CGPoint,CGPoint)->Void)?
    private(set) var placement:EdgePlacement?
    private let movingImage=CALayer()
    private var previousReveal:CGFloat = -1
    private var dragLook=CGPoint.zero
    private var dragBlink:CGFloat=0
    private var grabBegan:Double=0
    private var cachedTransitionScale:CGFloat=0
    private var stroke=HeadStroke()
    private var hover = HeadHover()
    private var lastSchedule: HoverSchedule?
    var onHover: ((HeadHover.Change) -> Void)?
    var onPetting: (() -> Void)?
    var permitsAside: Bool {
        !paused && !down && !grabbed && !menuPress && placement == nil &&
            orbitOpen?() != true && NSEvent.pressedMouseButtons == 0
    }
    private func cancelHover() {
        if hover.cancel() == .dismiss { onHover?(.dismiss) }
    }
    private func onHead(_ point: CGPoint) -> Bool {
        (190...822).contains(point.x) && (13...510).contains(point.y)
    }
    func sampleHover(_ pos: CGPoint, landmark q: CGPoint, at time: Double, pressed: Bool, hit: Bool) {
        guard desktop, onHover != nil else { return }
        let inside = hit && bounds.contains(pos) && onHead(q)
        if !inside {
            let change = hover.sample(nil, at: time)
            if change != .none { onHover?(change) }
            return
        }
        guard pet.hoverTalk, !pet.pass, pet.visible, !pet.presenting, !paused, orbitOpen?() != true,
              !down, !pressed, placement == nil, time >= ignoreStrokeUntil,
              !pet.playlist, pet.now != .pat, pet.now != .lifted, pet.now != .land,
              pet.now != .sleepy, pet.now?.isWake != true, pet.now?.isRun != true else {
            cancelHover()
            return
        }
        let change = hover.sample(pos, at: time)
        if change == .show { lastSchedule = pet.hoverSchedule }
        if change != .none { onHover?(change) }
    }
    private var ignoreStrokeUntil:Double=0
    private var cachedEdge:PeekEdge?
    private var edge:PeekEdge? {desktop ? pet.edge:nil}
    func cancelStroke() {
        cancelHover()
        stroke.clear()
        ignoreStrokeUntil=ProcessInfo.processInfo.systemUptime+0.3
    }
    func trace(_ pos:CGPoint, time:Double, pressed:Bool, motion:Bool) {
        guard placement == nil, !down, !pressed, motion, orbitOpen?() != true, time>=ignoreStrokeUntil, (!pet.playlist || pet.sleeping(at:time)),
              !pet.presenting, !pet.pass, pet.now != .pat, pet.now != .lifted,pet.now != .land,
              bounds.contains(pos) else {stroke.clear();return}
        let raw=landmark(pos)
        let q=paintedBed.map{raw.applying($0.inverted())} ?? raw
        guard onHead(q), Illustration.shared.contains(q) else {stroke.clear();return}
        let scale=min(bounds.width/(edge?.designSize.width ?? 1220),bounds.height/(edge?.designSize.height ?? 1710))
        let distance=min(52,max(14,(paintedBed == nil ? 1:0.65)*scale*1435*28/242))
        if stroke.move(x:pos.x,time:time,distance:distance) {
            ignoreStrokeUntil=time+1.5
            pet.play(.pat,at:time,touchX:q.x)
            onPetting?()
        }
    }
    var paused = false
    var sample:PetPose?
    private var wake:AnyCancellable?
    private var timer:Timer?
    private var frameDelay:TimeInterval=0
    private var pointerStart=CGPoint.zero
    private var home=CGPoint.zero
    private var sourceGrip=CGPoint.zero
    private var swing=CarrySwing()
    private var heldBreath:Double?
    private var paintedCarry=CarryPose()
    private func beginLift() {
        grabbed=true
        held?.cancel()
        let time=ProcessInfo.processInfo.systemUptime
        heldBreath=currentPose().breath
        swing=isIdle ? CarrySwing(grip:sourceGrip,point:pointerStart,height:pet.height,at:time):CarrySwing()
        pet.play(.lifted,at:time)
        invalidate()
    }
    private func dropSwing() {
        heldBreath=nil
        swing.release(at:ProcessInfo.processInfo.systemUptime)
    }
    private var grabbed=false
    private var down=false
    private var lastTap:Double=0
    private var held:DispatchWorkItem?
    private var tap:DispatchWorkItem?
    private var eyes=CGPoint.zero
    private var lastTick:Double=0
    private var lastLocation=CGPoint(x:-1,y:-1)
    private var lastFrame:Double=0
    private var wasBlinking=false
    private var handoff=PoseHandoff()
    private var lastFrameImage:CGImage?
    private var candy=CGPoint(x:741,y:581)
    private func petHit(_ pos:CGPoint)->Bool {
        lastFrameImage.map { Illustration.hit($0,at:pos,in:bounds) }
            ?? (bounds.contains(pos) && Illustration.shared.contains(landmark(pos)))
    }
    var pinchMode:String {edge?.rawValue ?? "full"}
    func pinchState(at point:CGPoint)->String {
        guard let w=window else {return "noWindow"}
        let pos=convert(w.convertPoint(fromScreen:point),from:nil)
        let inside=bounds.contains(pos)
        return "mode=\(pinchMode) inside=\(inside) hit=\(petHit(pos)) head=\(inside && onHead(landmark(pos)))" +
            " ignore=\(w.ignoresMouseEvents) paused=\(paused) reason=\(pinchBlock ?? "ready")" +
            " cargo=\(cargo?.magnifyOpens == true) watch=\(pinchWatch.status)"
    }
    private func updateHit(_ w:NSWindow,at pos:CGPoint) {
        guard desktop,!down,!menuPress,placement == nil else {return}
        let hit=petHit(pos)
        let ignore=pet.pass || (!hit && !cargoTarget.contains(pos) && !cargoTarget.hovering)
        if w.ignoresMouseEvents != ignore {w.ignoresMouseEvents=ignore}
        pinchWatch.hover(self,enabled: !ignore && !paused && cargo?.isolated == false &&
                         cargo?.magnifyOpens == true && pet.visible && !pet.presenting)
    }
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {false}
    override var wantsUpdateLayer:Bool {desktop}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    init(pet:PetControls,desktop:Bool) {
        self.pet=pet;self.desktop=desktop
        super.init(frame:.zero)
        allowedTouchTypes.insert(.indirect)
        // A thumb may stay still while the other finger moves.
        wantsRestingTouches=true
        wantsLayer=true; layer?.backgroundColor=CGColor.clear
        wake=pet.changesPublisher.sink { [weak self] in
            guard let self else { return }
            // Blinking or finishing a harmless pose must not cut off a sentence.
            if !pet.hoverTalk || pet.pass || pet.presenting || !pet.visible || (self.lastSchedule != nil && self.lastSchedule != pet.hoverSchedule) {
                self.cancelHover()
            }
            self.invalidate()
        }
    }
    required init?(coder:NSCoder){nil}
    deinit{timer?.invalidate()}
    func invalidate() {
        needsDisplay=true;lastLocation = .init(x:-1,y:-1)
        if window?.isVisible == true && !paused { schedule(1.0/40) }
    }
    func pause(_ flag:Bool) { paused=flag;if flag {stopPinch();cancelHover();stroke.clear();timer?.invalidate();timer=nil} else {invalidate()} }
    func resumeFromFlight(_ pose:PetPose) {
        // If a departure was reversed mid-animation, ease from the exact
        // original expression, even when the original routine has stopped.
        handoff=PoseHandoff()
        var start=pose
        start.time=ProcessInfo.processInfo.systemUptime
        start.leaving=Motion(pose)
        start.previousWeight=1
        eyes=pose.glance
        _=handoff.sample(start,start:pet.start-1,animated:true)
        pause(false)
        displayIfNeeded()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window==nil {stopPinch();cancelHover();timer?.invalidate();timer=nil}
        else {schedule(1.0/25)}
    }
    private func schedule(_ delay:Double) {
        if frameDelay == delay && timer?.isValid==true {return}
        timer?.invalidate();frameDelay=delay
        let t=Timer(timeInterval:delay,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.frameTick() }
        };t.tolerance=delay*0.12;timer=t;RunLoop.main.add(t,forMode:.common)
    }
    func landmark(_ point:CGPoint) -> CGPoint {
        if let placement, let w=window {
            return paintedCarry.applying(to:placement).source(CGPoint(x:w.frame.minX+point.x,y:w.frame.maxY-point.y))
        }
        if let edge {return point.applying(edge.transform(bounds,pose:currentPose()).inverted())}
        let s=max(0.001,min(bounds.width/1220,bounds.height/1710))
        let visible=CGPoint(x:(point.x-bounds.midX)/s+502,y:(point.y-bounds.midY)/s+630)
        return visible.applying(paintedCarry.transform.inverted())
    }
    var isIdle:Bool { pet.pace != .still && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private func frameTick() {
        guard let w=window, !paused, w.isVisible, !isHiddenOrHasHiddenAncestor else {cancelHover();schedule(0.55);return}
        if !w.isOnActiveSpace || !w.occlusionState.contains(.visible) {
            if desktop {cargo?.backgroundPinch.stop()}
            cancelHover()
            schedule(0.55)
            return
        }
        let time=ProcessInfo.processInfo.systemUptime
        pet.tick(time)
        if let placement, swing.active {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            rotateEdge(placement,in:w)
            CATransaction.commit()
        }
        let global=NSEvent.mouseLocation
        let pos=convert(w.convertPoint(fromScreen:global),from:nil)
        let q=landmark(pos)
        if let cargo,desktop {
            let shown = !pet.pass && placement == nil && !down && !menuPress && orbitOpen?() != true
            cargoTarget.refresh(in:self,items:cargo.store.items.count,
                                show:shown && (bounds.insetBy(dx:-6,dy:-6).contains(pos) || cargoTarget.hovering || time<cargo.ackUntil))
            if shown && NSEvent.pressedMouseButtons & 1 != 0 {cargo.edgeTick(global,time:time)}
        }
        let moved=global != lastLocation
        lastLocation=global
        let pressed = (moved || bounds.contains(pos)) &&
            (NSEvent.pressedMouseButtons != 0 || !NSEvent.modifierFlags.intersection([.option,.control]).isEmpty)
        if moved {
            trace(pos,time:time,pressed:pressed,motion:isIdle)
            updateHit(w,at:pos)
        }
        if desktop,let cargo,!cargo.isolated {
            cargo.backgroundPinch.track(cargo.backgroundTarget(at:global),hub:cargo)
        }
        sampleHover(pos, landmark: q, at: time, pressed: pressed, hit: !w.ignoresMouseEvents)
        let delta=max(0.008,min(0.18,time-lastTick));lastTick=time
        var goal=CGPoint.zero
        if pet.track && isIdle && !pet.focus && !down {
            let dx=pos.x-bounds.midX,dy=pos.y-bounds.height*0.37
            let d=max(95,hypot(dx,dy))
            goal=CGPoint(x:dx/d,y:dy/d)
        }
        if edge != nil && placement == nil {
            let dx=q.x-530,dy=q.y-405,d=max(300,hypot(dx,dy))
            goal=pet.track && isIdle ? CGPoint(x:0.10+0.62*dx/d,y:-0.70+0.30*dy/d):CGPoint(x:0.1,y:-0.7)
        }
        if let placement {
            let u=placement.open
            goal=CGPoint(x:dragLook.x*(1-u),y:dragLook.y*(1-u))
        }
        if grabbed && placement == nil {goal=eyes}
        let asleep=pet.sleeping(at:time)
        if asleep {goal = .zero}
        let rate=1-exp(-delta*15)
        let adjust=hypot(goal.x-eyes.x,goal.y-eyes.y)>0.018
        if adjust { eyes.x+=(goal.x-eyes.x)*rate;eyes.y+=(goal.y-eyes.y)*rate }
        let breathing=pet.breathing && isIdle
        let blinking=pet.isBlinking(time) && isIdle
        let playing=pet.now != nil || blinking || handoff.isSettling || time-hintTime<0.43
        // Always clear the last eyelid frame, even after a delayed timer tick
        // with breathing disabled.
        let finishBlink=wasBlinking && !blinking
        wasBlinking=blinking
        if playing || finishBlink || adjust || (breathing && time-lastFrame>0.070) {
            needsDisplay=true;lastFrame=time
        }
        let nearHead=bounds.contains(pos) && (paintedBed.map{q.applying($0.inverted())} ?? q).y<540 && !pet.pass
        if asleep && !handoff.isSettling {schedule(nearHead ? 1.0/48:1.0/20)}
        else if playing {schedule(1.0/60)}
        else if nearHead {schedule(1.0/48)}
        else if adjust {schedule(1.0/36)}
        else if desktop && !pet.pass {schedule(1.0/24)}
        else {schedule(isIdle ? 1.0/12:0.2)}
    }
    func currentPose() -> PetPose {
        let time=ProcessInfo.processInfo.systemUptime
        let action=pet.now
        let phase=min(1,max(0,(time-pet.start)/(action?.duration ?? 1)))
        if let sample {return sample}
        var pose=PetPose(routine:action,phase:phase,time:time,glance:eyes,blink:isIdle ? pet.blink(time):0,breathing:pet.breathing && isIdle,headset:pet.audio,edge:edge,carriedAsleep:pet.carriedAsleep)
        pose.patSide=pet.patSide
        pose.inBed=pet.inBed
        if isIdle && (action == .lifted || action == .land) {
            pose.carry=swing.sample(at:time)
            if grabbed {pose.sampledBreath=heldBreath}
        }
        // Static idle suppresses spontaneous motion. A manually started
        // gesture still needs a smooth stop unless Reduce Motion is on.
        let blend = placement == nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        var sampled=handoff.sample(pose,start:pet.start,animated:blend)
        if blend, desktop, pet.now == nil, hint != nil || time-hintTime<0.16 {
            let h=response(at:time)
            let nod=h.y*sin(.pi*min(1,max(0,(time-hintTime)/0.38)))
            var m=Motion(sampled)
            m.cheeks += 0.52*h.x
            m.headTilt += -0.062*h.x + 0.054*nod - 0.082*h.z
            m.ribOffset += 16*nod
            m.look.y += 0.40*nod-0.63*h.z
            m.look.x += (window?.frame.midX ?? 0) < (window?.screen?.visibleFrame.midX ?? 0) ? 0.62*h.z : -0.62*h.z
            sampled.leaving=m;sampled.previousWeight=1
        }
        return sampled
    }
    override func updateLayer() {
        guard desktop, placement == nil, let layer, let w=window else {return}
        let scale=w.backingScaleFactor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if layer.contentsScale != scale {layer.contentsScale=scale}
        var pose=currentPose()
        if cachedEdge != edge || cachedSize != bounds.size || scale != cachedScale || cachedHeadset != pose.headset ||
            hypot(cachedLook.x-pose.glance.x,cachedLook.y-pose.glance.y)>0.036 {
            breathingFrames.removeAll(keepingCapacity:true)
            cachedEdge=edge;cachedLook=pose.glance;cachedSize=bounds.size;cachedScale=scale;cachedHeadset=pose.headset
        }
        if !handoff.fading && pose.routine == nil && pose.leaving == nil && pose.blink == 0 && pose.breathing {
            // At rest a small number of distinct subpixel breathing positions
            // suffice. Reuse the composited buffer until the gaze or size changes.
            let divisions=12.0
            let index=Int((pose.breath*divisions/PetPose.amplitude).rounded())
            if let prior=breathingFrames[index] {
                if lastFrameImage !== prior {lastFrameImage=prior;layer.contents=prior}
            } else {
                pose.sampledBreath=Double(index)*PetPose.amplitude/divisions
                let frame=Illustration.shared.frame(pose:pose,size:bounds.size,scale:scale)
                breathingFrames[index]=frame
                lastFrameImage=frame;layer.contents=frame
            }
        } else {
            lastFrameImage=Illustration.shared.frame(pose:pose,size:bounds.size,scale:scale)
            layer.contents=lastFrameImage
        }
        paintedCarry=pose.carry
        let motion=Motion(pose)
        paintedBed=motion.bed>0.01 && pose.edge==nil ? BedScene.head(motion,pose.time):nil
        candy=motion.candyCenter
        CATransaction.commit()
        let pos=convert(w.convertPoint(fromScreen:NSEvent.mouseLocation),from:nil)
        if bounds.contains(pos) {updateHit(w,at:pos)}
    }
    /// One texture, one transform. The stable edge image and full-size image
    /// never overlap. Keep the layer rooted at the exact grabbed landmark.
    func display(_ value:EdgePlacement) {
        guard let w=window, let layer else {return}
        if placement == nil {
            dragLook=eyes
            let grabbedPose=currentPose()
            dragBlink=grabbedPose.blink
            dragAudio=Motion(grabbedPose).earphones
            grabBegan=ProcessInfo.processInfo.systemUptime
            lastFrameImage=nil;layer.contents=nil
            layer.masksToBounds=true
            layer.addSublayer(movingImage)
            cachedTransitionScale=0
        }
        placement=value
        let size=value.canvas.size
        let screenScale=w.backingScaleFactor
        // Only uncover the repaired lock under the chin. Do so early, before
        // the rest of the original sleeve emerges, to avoid a ghosted candy.
        let reveal=value.edge == .top ? (value.angle == 0 ? CGFloat(1):0) : min(1,value.open*8)
        let elapsed=ProcessInfo.processInfo.systemUptime-grabBegan
        let blink=dragBlink*max(0,1-elapsed/0.10)
        let glance=CGPoint(x:dragLook.x*(1-value.open),y:dragLook.y*(1-value.open))
        let shifted=placementLook.map{hypot($0.x-glance.x,$0.y-glance.y)>0.03} ?? true
        if previousReveal != reveal || movingImage.bounds.size != size || cachedTransitionScale != screenScale ||
            movingImage.contents == nil || dragBlink>0 || shifted {
            let p=PetPose(glance:glance,blink:blink,breathing:false,audioMix:dragAudio,carriedAsleep:pet.carriedAsleep)
            movingImage.contentsScale=screenScale
            movingImage.bounds=CGRect(origin:.zero,size:size)
            movingImage.contents=Illustration.shared.frame(pose:p,size:size,scale:screenScale,
                                                         exitingEdge:value.edge,reveal:reveal)
            previousReveal=reveal
            cachedTransitionScale=screenScale
            placementLook=glance
            if blink==0 {dragBlink=0}
        }
        rotateEdge(value,in:w)
        lastLocation=CGPoint(x:-1,y:-1)
    }
    private func rotateEdge(_ base:EdgePlacement,in w:NSWindow) {
        paintedCarry=isIdle ? swing.sample(at:ProcessInfo.processInfo.systemUptime):CarryPose()
        let value=paintedCarry.applying(to:base)
        let c=value.screen(EdgePlacement.canvasCenter)
        movingImage.position=CGPoint(x:c.x-w.frame.minX,y:w.frame.maxY-c.y)
        movingImage.setAffineTransform(CGAffineTransform(rotationAngle:value.angle))
    }
    private var placementLook:CGPoint?
    func clearPlacement() {
        guard placement != nil else {return}
        eyes=placementLook ?? .zero
        placement=nil
        movingImage.removeFromSuperlayer()
        movingImage.contents=nil
        layer?.masksToBounds=false
        invalidate()
    }
    func cancelInput() {
        held?.cancel();tap?.cancel()
        menuPress=false;badgePress=false;cargoTarget.reset();stopPinch()
        down=false;grabbed=false
        swing=CarrySwing();heldBreath=nil
        cancelStroke()
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let g=NSGraphicsContext.current?.cgContext else {return}
        Illustration.shared.draw(g,pose:currentPose(),in:bounds)
    }
    override func mouseDown(with event:NSEvent) {
        cancelStroke()
        if !desktop {pet.play(.wink);return}
        guard let w=window else{return}
        if event.modifierFlags.contains(.control) {openMenu(event);return}
        if cargoTarget.contains(convert(event.locationInWindow,from:nil)) {
            badgePress=true;tap?.cancel();return
        }
        closeOverlay?()
        tap?.cancel();down=true;grabbed=false
        holding?(true)
        pointerStart=w.convertPoint(toScreen:event.locationInWindow)
        sourceGrip=landmark(convert(event.locationInWindow,from:nil))
        home=w.frame.origin
        if event.clickCount==2 {return}
        let hold=DispatchWorkItem { [weak self] in
            guard let self,self.down,!self.pet.frozen else {return}
            self.beginLift()
        }
        held=hold;DispatchQueue.main.asyncAfter(deadline:.now()+0.29,execute:hold)
    }
    override func mouseDragged(with event:NSEvent) {
        if menuPress {rightMouseDragged(with:event);return}
        guard desktop,down,!pet.frozen,let w=window else{return}
        let p=w.convertPoint(toScreen:event.locationInWindow)
        let dx=p.x-pointerStart.x,dy=p.y-pointerStart.y
        if !grabbed && hypot(dx,dy)<3 {return}
        if !grabbed {beginLift()}
        swing.move(to:p,at:ProcessInfo.processInfo.systemUptime)
        needsDisplay=true
        drag?(pointerStart,p,home)
    }
    override func mouseUp(with event:NSEvent) {
        if badgePress {
            badgePress=false
            if cargoTarget.contains(convert(event.locationInWindow,from:nil)) {cargo?.open()}
            return
        }
        if menuPress {rightMouseUp(with:event);return}
        guard desktop,down else{return}
        held?.cancel();down=false;holding?(false)
        if grabbed {
            let end=window?.convertPoint(toScreen:event.locationInWindow) ?? pointerStart
            dropSwing()
            grabbed=false;cancelStroke()
            finishedDrag?(end,CGPoint(x:end.x-pointerStart.x,y:end.y-pointerStart.y))
            return
        }
        if event.clickCount==2 {tap?.cancel();newNote?();return}
        let point=convert(event.locationInWindow,from:nil)
        let raw=landmark(point)
        let q=paintedBed.map{raw.applying($0.inverted())} ?? raw
        let now=ProcessInfo.processInfo.systemUptime
        let which:Routine
        if event.clickCount>2 || now-lastTap<1.3 {which = .pout}
        else if paintedBed==nil && edge==nil && hypot(q.x-candy.x,q.y-candy.y)<75 {which = .sweet}
        else if q.y<345 {which = .shy}
        else if q.y<588 {which = .wink}
        else {which = [.tilt,.hop,.nod,.shy].randomElement()!}
        lastTap=now
        let tappedAt=pet.start
        let job=DispatchWorkItem { [weak self] in
            guard let self, self.pet.start == tappedAt else {return}
            self.pet.play(which)
        }
        tap=job;DispatchQueue.main.asyncAfter(deadline:.now()+NSEvent.doubleClickInterval,execute:job)
    }
    private func openMenu(_ event:NSEvent) {
        guard desktop,let w=window else {return}
        tap?.cancel();held?.cancel()
        holding?(false)
        cancelStroke()
        if grabbed {dropSwing();finishedDrag?(pointerStart,.zero)}
        grabbed=false;down=false
        menuPress=true
        openOrbit?(w.convertPoint(toScreen:event.locationInWindow))
    }
    override func rightMouseDown(with event:NSEvent) {openMenu(event)}
    override func rightMouseDragged(with event:NSEvent) {
        guard menuPress,let w=window else {return}
        orbitDrag?(w.convertPoint(toScreen:event.locationInWindow))
    }
    override func rightMouseUp(with event:NSEvent) {
        guard menuPress,let w=window else {return}
        menuPress=false
        orbitRelease?(w.convertPoint(toScreen:event.locationInWindow))
        lastLocation=CGPoint(x:-1,y:-1)
    }
    override func draggingEntered(_ sender:NSDraggingInfo) -> NSDragOperation {
        guard desktop,!pet.pass,!down,!pet.presenting,let cargo,
              sender.draggingPasteboard.availableType(from:CargoStore.acceptedTypes) != nil,
              sender.draggingPasteboard.availableType(from:[.init("local.darling.cargo-ids")]) == nil
        else {return []}
        cancelStroke();closeOverlay?()
        cargoTarget.hovering=true
        cargoTarget.refresh(in:self,items:cargo.store.items.count,show:true)
        cargo.prepareCatch()
        return .copy
    }
    override func draggingUpdated(_ sender:NSDraggingInfo) -> NSDragOperation {
        cargoTarget.hovering && !pet.pass && !pet.presenting ? .copy:[]
    }
    override func draggingExited(_ sender:NSDraggingInfo?) {cargoTarget.reset();invalidate()}
    override func draggingEnded(_ sender:NSDraggingInfo) {cargoTarget.reset();invalidate()}
    override func performDragOperation(_ sender:NSDraggingInfo) -> Bool {
        defer {cargoTarget.reset();invalidate()}
        guard cargoTarget.hovering,!pet.pass,!pet.presenting else {return false}
        return cargo?.receive(sender.draggingPasteboard) == true
    }
    private var pinchBlock:String? {
        if desktop && pet.pass {return "clickThrough"}
        if desktop && !pet.visible {return "hidden"}
        if !desktop && cargo == nil {return "noHub"}
        if pet.presenting {return "presentation"}
        if down || menuPress || grabbed {return "press"}
        if placement != nil {return "moving"}
        if cargoTarget.hovering {return "drop"}
        return nil
    }
    private var canPinch: Bool {pinchBlock == nil}
    func allowsPad(at point:CGPoint)->Bool {
        guard canPinch,!paused,let w=window else {return false}
        let pos=convert(w.convertPoint(fromScreen:point),from:nil)
        return petHit(pos) || cargoTarget.contains(pos)
    }
    func applyPinch(_ action: CargoGesture.Result) {
        guard let cargo, action == .open || action == .close else {return}
        if let intent=cargo.pinchIntent,intent != action {return}
        cargo.trace.record("action=\(action) surface=\(desktop ? "desktop":"preview")")
        gestureHeight=nil
        cancelStroke()
        closeOverlay?()
        if action == .open {cargo.open()} else {cargo.close()}
    }
    func magnification(_ delta:CGFloat, phase:NSEvent.Phase, option:Bool,
                       at time:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        guard canPinch else {
            cargo?.trace.stream("magnify.block","reason=\(pinchBlock ?? "-")")
            cargoGesture = .init();gestureHeight=nil;return
        }
        let action=cargoGesture.update(delta,phase:phase,preferCargo:cargo?.magnifyOpens ?? false,option:option,at:time,intent:cargo?.pinchIntent)
        cargo?.trace.stream("magnify.view","phase=\(phase.rawValue) opt=\(option) delta=\(String(format:"%.3f",delta)) total=\(String(format:"%.3f",cargoGesture.total)) result=\(action)",
                            force:action == .open || action == .close || !phase.isDisjoint(with:[.began,.ended,.cancelled]))
        guard action == .resize else {applyPinch(action);return}
        if phase.contains(.began) || gestureHeight == nil {gestureHeight=pet.height}
        let value=(gestureHeight ?? pet.height)*max(0.5,min(2,1+delta))
        gestureHeight=min(PetControls.sizes.upperBound,max(PetControls.sizes.lowerBound,value))
        pet.resize(value)
        if phase.contains(.ended) || phase.contains(.cancelled) {gestureHeight=nil}
    }
    override func magnify(with event:NSEvent) {
        guard desktop || cargo != nil else {super.magnify(with:event);return}
        if event.phase.contains(.began) {cancelStroke();closeOverlay?()}
        magnification(event.magnification,phase:event.phase,option:event.modifierFlags.contains(.option),at:event.timestamp)
    }

    func receiveForwardedPinch(_ event:NSEvent) -> Bool {
        if let trace=cargo?.trace,trace.running {
            let pt=NSEvent.mouseLocation
            trace.stream("forward","\(pinchState(at:pt)) top=\(NSWindow.windowNumber(at:pt,belowWindowWithWindowNumber:0)==window?.windowNumber) opt=\(event.modifierFlags.contains(.option)) pressed=\(NSEvent.pressedMouseButtons != 0)")
        }
        guard (event.type == .magnify || event.type == .gesture), canPinch, !paused, cargo?.magnifyOpens == true,
              !event.modifierFlags.contains(.option), NSEvent.pressedMouseButtons == 0,
              let w=window, w.isVisible, w.isOnActiveSpace, !w.ignoresMouseEvents else {return false}
        let point=NSEvent.mouseLocation
        guard w.frame.contains(point),
              NSWindow.windowNumber(at:point,belowWindowWithWindowNumber:0) == w.windowNumber else {return false}
        if event.type == .gesture {
            windowContacts(event,source:"forward")
            return false // never consume a generic gesture
        }
        magnify(with:event)
        return true
    }

    // Some background windows receive several .gesture packets but AppKit
    // associates only the last one (sometimes none) with the responder.
    // Measure their separation before dispatch. Keep scroll handling intact.
    private var dispatchingTouches=false
    func dispatchTouches(_ event:NSEvent,send:()->Void) {
        let previous=dispatchingTouches
        defer {dispatchingTouches=previous}
        dispatchingTouches=windowContacts(event,source:"panel")
        send()
    }
    @discardableResult private func windowContacts(_ event:NSEvent,source:String) -> Bool {
        guard event.type == .gesture, let cargo,cargo.magnifyOpens else {return false}
        let permitted=canPinch && !event.modifierFlags.contains(.option) && !paused &&
            window?.ignoresMouseEvents==false && window?.isVisible==true && NSEvent.pressedMouseButtons==0
        guard let result=cargoGesture.packet(event,enabled:permitted,intent:cargo.pinchIntent,
                                             trace:cargo.trace,source:source) else {return false}
        applyPinch(result)
        return true
    }

    private func sampleContacts(_ event:NSEvent) {
        guard !dispatchingTouches,let cargo,cargo.magnifyOpens else {return}
        let enabled=canPinch && !event.modifierFlags.contains(.option)
        if let result=cargoGesture.packet(event,in:self,enabled:enabled,intent:cargo.pinchIntent,
                                          trace:cargo.trace,source:"view") {applyPinch(result)}
    }
    func handleContacts(_ points:[CGPoint],option:Bool,at time:TimeInterval,source:String="view") {
        let enabled=canPinch && !option && cargo?.magnifyOpens == true
        let result=cargoGesture.touching(points,enabled:enabled,at:time,intent:cargo?.pinchIntent)
        cargo?.trace.stream("touch."+source,"count=\(points.count) enabled=\(enabled) pair=\(cargoGesture.pairState(points)) result=\(result)",force:source != "view" || result != .none || points.isEmpty)
        if enabled {applyPinch(result)}
    }
    override func touchesBegan(with event:NSEvent) {sampleContacts(event)}
    override func touchesMoved(with event:NSEvent) {sampleContacts(event)}
    override func touchesEnded(with event:NSEvent) {sampleContacts(event)}
    override func touchesCancelled(with event:NSEvent) {if !dispatchingTouches {handleContacts([],option:false,at:event.timestamp)}}
    override func scrollWheel(with event:NSEvent) {
        guard desktop,!down,event.modifierFlags.contains(.option),event.momentumPhase.isEmpty else {
            super.scrollWheel(with:event);return
        }
        cancelStroke()
        let delta=event.scrollingDeltaY*(event.hasPreciseScrollingDeltas ? 0.75:10)
        pet.resize(pet.height+delta)
    }
}

struct PetPreview:NSViewRepresentable {
    let pet:PetControls
    let cargo:CargoHub
    func makeNSView(context:Context)->PetSurface {
        let view=PetSurface(pet:pet,desktop:false)
        view.cargo=cargo
        return view
    }
    func updateNSView(_ v:PetSurface,context:Context) {v.invalidate()}
}

@MainActor final class PetPanel:NSPanel {
    let surface:PetSurface
    let pet:PetControls
    private var observer:AnyCancellable?
    private var presentationObserver:NSKeyValueObservation?
    private var pendingRecovery:DispatchWorkItem?
    private var needsSpaceRefresh=false
    private var suspended=false
    private var reconciling=false
    private var wantsDesktop:Bool {
        pet.visible && !pet.presenting &&
            !(pet.hideFullScreen && NSApp.currentSystemPresentationOptions.contains(.fullScreen))
    }
    var onMove:(()->Void)?
    private var oldHeight:Double = 0
    private struct Settle {
        let source:EdgePlacement, destination:EdgePlacement
        let frame:CGRect, box:CGRect
        var time:TimeInterval
        let duration:TimeInterval
    }
    private var docking:LiveDock?
    // Rebase the grip after traversing from one edge to another in one press.
    private var freeGrab:CGPoint?
    private var pull:EdgePull?
    private var glide:Settle?
    private var transitionTimer:Timer?
    private var originFrame:CGRect?
    private var heldAt:TimeInterval?
    private var moving:Bool { pull != nil || glide != nil || docking != nil }
    var jobAnchor:CGRect? {
        guard isVisible, !suspended, wantsDesktop else {return nil}
        guard let transition=surface.placement else {return frame}
        // Follow the actual portrait instead of its square rotation envelope.
        let portrait=CGRect(x:128,y:15,width:800,height:1420).applying(transition.world)
        let visible=portrait.intersection(frame)
        if transition.open <= 0.001 && abs(frame.width-transition.edge.designSize.width*transition.scale)<1 {return frame}
        if transition.open >= 0.99 {return transition.canvas}
        if !visible.isNull && visible.width>8 && visible.height>8 {return visible}
        return CGRect(x:transition.focus.x-25,y:frame.maxY-40,width:50,height:40)
    }
    // Handle the event at the window boundary, without requiring a key window
    // or changing the first responder in the foreground editor.
    override func sendEvent(_ event:NSEvent) {
        if let trace=surface.cargo?.trace,trace.running {trace.eventReceived(event,source:"panel")}
        if event.type == .magnify {surface.magnify(with:event);return}
        if event.type == .gesture {
            surface.dispatchTouches(event) {super.sendEvent(event)}
            return
        }
        super.sendEvent(event)
    }
    override var canBecomeKey:Bool{false}
    override var canBecomeMain:Bool{false}
    init(_ state:PetControls) {
        pet=state;surface=PetSurface(pet:state,desktop:true)
        super.init(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isOpaque=false;backgroundColor = .clear;hasShadow=false;hidesOnDeactivate=false
        isFloatingPanel=true;isReleasedWhenClosed=false;animationBehavior = .none
        acceptsMouseMovedEvents=true
        // fullScreenNone can prevent a non-activating panel from joining the
        // current Space even when macOS reports normal presentation.
        // The pet is a desktop object. Hiding the workbench or other apps
        // must not remove it, and Exposé should not treat it as a transient panel.
        canHide=false
        collectionBehavior=[.canJoinAllSpaces,.ignoresCycle,.stationary]
        presentationObserver=NSApp.observe(\.currentSystemPresentationOptions,options:[.new]) { [weak self] _,_ in
            DispatchQueue.main.async { self?.sync();self?.scheduleRecovery() }
        }
        contentView=surface
        surface.holding = { [weak self] pressed in self?.pauseSettle(pressed) }
        surface.drag = { [weak self] start,point,home in self?.drag(from:start,to:point,home:home) }
        surface.finishedDrag = { [weak self] end,delta in self?.release(at:end,delta:delta) }
        observer=state.changesPublisher.sink{[weak self] in self?.sync()}
        NotificationCenter.default.addObserver(self,selector:#selector(recheck),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        let center=NotificationCenter.default
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(sleeping),name:NSWorkspace.screensDidSleepNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(recheck),name:NSWorkspace.screensDidWakeNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(recheck),name:NSWorkspace.didWakeNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(sleeping),name:NSWorkspace.sessionDidResignActiveNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(recheck),name:NSWorkspace.sessionDidBecomeActiveNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(spaceChanged),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        center.addObserver(self,selector:#selector(occlusion),name:NSWindow.didChangeOcclusionStateNotification,object:self)
        center.addObserver(self,selector:#selector(scheduleRecovery),name:NSApplication.didUnhideNotification,object:nil)
        center.addObserver(self,selector:#selector(scheduleRecovery),name:NSApplication.didBecomeActiveNotification,object:nil)
    }
    @objc private func occlusion(){
        surface.pause(suspended || !isVisible || !occlusionState.contains(.visible))
        if !isVisible && wantsDesktop && !suspended && !reconciling {
            onMove?()
            scheduleRecovery()
        }
    }
    var clearTransientWindows:(()->Void)?
    @objc private func spaceChanged(){
        needsSpaceRefresh=true
        surface.cargo?.trace.record("space changed active=\(NSApp.isActive) paused=\(surface.paused) onSpace=\(isOnActiveSpace)")
        surface.cargo?.resetSpaceGesture()
        clearTransientWindows?()
        sync()
        occlusion()
        surface.resetSpaceInput()
        scheduleRecovery()
    }
    @objc private func sleeping(){
        suspended=true
        pendingRecovery?.cancel()
        clearTransientWindows?()
        interrupt()
        surface.pause(true)
        onMove?()
    }
    @objc private func recheck(){
        suspended=false
        clearTransientWindows?()
        oldHeight=0
        sync()
        surface.pause(!isVisible)
        scheduleRecovery()
    }
    // AppKit can report the outgoing Space or screen while a transition is
    // still running. Reconcile once after it settles. Occlusion by a normal
    // window is intentional when the user disabled floating, not a lost pet.
    @objc private func scheduleRecovery() {
        pendingRecovery?.cancel()
        guard !suspended else {return}
        let item=DispatchWorkItem { [weak self] in self?.restoreIfNeeded() }
        pendingRecovery=item
        DispatchQueue.main.asyncAfter(deadline:.now()+0.5,execute:item)
    }
    func restoreIfNeeded() {
        guard !suspended,!moving,freeGrab==nil,!reconciling else {return}
        reconciling=true
        defer {reconciling=false}
        if wantsDesktop {
            if !NSScreen.screens.contains(where: { Self.overlap($0.visibleFrame,frame)>0 }) {
                oldHeight=0
            }
            if isVisible && !isOnActiveSpace {orderOut(nil)}
        }
        sync()
        if needsSpaceRefresh {
            needsSpaceRefresh=false
            // During the animation occlusion and isOnActiveSpace can disagree.
            // A visible panel may still be paused with no scheduled frame.
            if wantsDesktop,isVisible,isOnActiveSpace {
                surface.pause(!occlusionState.contains(.visible))
                if !surface.paused {surface.refreshSpaceHit()}
            }
            surface.cargo?.trace.record("space settled active=\(NSApp.isActive) paused=\(surface.paused) onSpace=\(isOnActiveSpace) visible=\(isVisible)")
        }
        onMove?()
    }
    func prepareFlight(){interrupt();surface.cancelInput()}
    func resetPosition(){interrupt();pet.edge=nil;pet.lastPosition=nil;oldHeight=0;pet.pass=false;pet.visible=true;sync()}
    func sync() {
        let hide = !wantsDesktop
        var behavior:NSWindow.CollectionBehavior=[.canJoinAllSpaces,.ignoresCycle,.stationary]
        if !pet.hideFullScreen {behavior.formUnion([.fullScreenAuxiliary,.canJoinAllApplications])}
        let changedBehavior=collectionBehavior != behavior
        if changedBehavior {collectionBehavior=behavior}
        if (moving || freeGrab != nil) && (hide || pet.frozen || pet.pass || !pet.peekEnabled || oldHeight != pet.height) {
            interrupt()
        }
        if hide {if isVisible {surface.closeOverlay?();orderOut(nil);onMove?()};surface.pause(true);return}
        guard !suspended else {surface.pause(true);return}
        if !pet.peekEnabled && pet.edge != nil {
            pet.edge=nil;oldHeight=0
        }
        if oldHeight != pet.height {
            surface.closeOverlay?()
            surface.cancelStroke()
            let priorScreen=pet.lastPosition.flatMap{pos in NSScreen.screens.first{$0.frame.contains(pos)}}
            let box=(oldHeight>0 ? screen:priorScreen)?.visibleFrame ?? NSScreen.main?.visibleFrame ?? CGRect(x:0,y:0,width:1280,height:760)
            let h=min(pet.height,box.height*0.8)
            let size=CGSize(width:h*1220/1435,height:h*1710/1435)
            var pos=oldHeight>0 ? CGPoint(x:frame.midX-size.width/2,y:frame.minY):pet.lastPosition ?? CGPoint(x:box.maxX-size.width-16,y:box.minY+8)
            if oldHeight>0 && pet.snap {
                if abs(frame.maxX-box.maxX)<1 {pos.x=box.maxX-size.width}
                else if abs(frame.minX-box.minX)<1 {pos.x=box.minX}
                if abs(frame.maxY-box.maxY)<1 {pos.y=box.maxY-size.height}
            }
            if let edge=pet.edge {
                let center=oldHeight>0 ? CGPoint(x:frame.midX,y:frame.midY):
                    CGPoint(x:pos.x+edge.designSize.width*h/2870,y:pos.y+edge.designSize.height*h/2870)
                setFrame(edge.frame(center:center,height:h,in:box),display:true)
            } else {
                setFrame(NSRect(origin:pos,size:size),display:true)
            }
            oldHeight=pet.height
            settle()
        }
        let desired:NSWindow.Level=pet.inFront ? .floating:.normal
        let updateAnchor=changedBehavior || level != desired || !isVisible
        if level != desired {level=desired}
        if pet.pass {surface.stopPinch();surface.closeOverlay?();ignoresMouseEvents=true}
        if !isVisible {orderFrontRegardless();surface.pause(false)}
        if updateAnchor {onMove?()}
        surface.invalidate()
    }
    private func workArea(at point:CGPoint) -> CGRect? {
        (NSScreen.screens.first{$0.frame.contains(point)} ?? screen ?? NSScreen.main)?.visibleFrame
    }
    private func pauseSettle(_ pressed:Bool) {
        guard glide != nil else {return}
        let now=ProcessInfo.processInfo.systemUptime
        if pressed {
            heldAt=now
            stopTimer()
        } else if let at=heldAt {
            glide?.time += now-at
            heldAt=nil
            scheduleTransition()
        }
    }
    private func scheduleTransition() {
        guard transitionTimer == nil else {return}
        let timer=Timer(timeInterval:1.0/60,repeats:true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {timer.invalidate();return}
                self.advanceEdge(at:ProcessInfo.processInfo.systemUptime)
            }
        }
        transitionTimer=timer
        RunLoop.main.add(timer,forMode:.common)
    }
    private func stopTimer() {
        transitionTimer?.invalidate()
        transitionTimer=nil
    }
    private func displayPlacement(_ source:EdgePlacement,in box:CGRect) {
        let placement=source.visible(in:box)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let envelope=placement.envelope(in:box)
        if frame != envelope { setFrame(envelope,display:false) }
        surface.display(placement)
        CATransaction.commit()
        onMove?()
    }
    /// The user's hand can stop the moment a boundary is reached. Finish
    /// tucking with the normal frame timer, even without further drag events.
    private func showDock(_ dock:LiveDock,at time:TimeInterval) {
        let p=dock.placement(at:time,animated:surface.isIdle)
        if p.open == (dock.docked ? 0:1) {
            stopTimer()
            if dock.docked {
                docking?.settle()
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                setFrame(dock.tucked,display:false)
                surface.display(p)
                CATransaction.commit()
                onMove?()
            } else {
                docking=nil
                freeGrab=dock.grab
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                setFrame(dock.full,display:false)
                surface.clearPlacement();surface.updateLayer()
                CATransaction.commit()
                onMove?()
            }
        } else {
            displayPlacement(p,in:dock.box)
            scheduleTransition()
        }
    }
    private func startDock(_ edge:PeekEdge,full:CGRect,point:CGPoint,in box:CGRect,at time:TimeInterval) {
        if originFrame == nil {originFrame=frame}
        let idle=PetPose(time:time,breathing:pet.breathing && surface.isIdle,edge:edge)
        let dock=LiveDock(edge,full:full,point:point,box:box,time:time,pose:idle)
        pull=nil;glide=nil;heldAt=nil;docking=dock
        showDock(dock,at:time)
    }
    func drag(from start:CGPoint,to point:CGPoint,home:CGPoint,
              at now:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        let delta=CGPoint(x:point.x-start.x,y:point.y-start.y)
        guard let box=workArea(at:point) else {return}
        if var dock=docking {
            if box == dock.box {
                dock.update(point,at:now,animated:surface.isIdle)
                docking=dock
                showDock(dock,at:now)
                return
            }
            // Entering another display cancels the prior display's detent.
            freeGrab=dock.grab;docking=nil;stopTimer()
            surface.clearPlacement()
            setFrame(dock.full,display:false)
        }
        if freeGrab != nil || (pull == nil && pet.edge == nil && glide == nil) {
            let grip=freeGrab ?? CGPoint(x:start.x-home.x,y:start.y-home.y)
            let full=CGRect(origin:CGPoint(x:point.x-grip.x,y:point.y-grip.y),size:frame.size)
            if pet.peekEnabled, let edge=PeekEdge.destination(frame:full,box:box,delta:delta,current:nil) {
                startDock(edge,full:full,point:point,in:box,at:now)
            } else {
                // Plain snapping also runs while held, even with face peek off.
                let origin=pet.snap && !pet.peekEnabled ? Self.clamp(full,to:box,snap:15).origin:full.origin
                setFrameOrigin(origin)
                onMove?()
            }
            return
        }
        if pull == nil {
            let initial=surface.placement ?? pet.edge.map {
                EdgePlacement.tucked($0,frame:frame,pose:surface.currentPose())
            }
            guard let initial else {return}
            originFrame=glide?.frame ?? frame
            glide=nil;heldAt=nil
            pull=EdgePull(initial,at:start,time:now)
        }
        guard var drag=pull else {return}
        drag.move(to:point,time:now)
        pull=drag
        if dockAcross(drag,in:box,at:now) {return}
        if !surface.isIdle {
            // In reduced-motion mode keep the original orientation throughout
            // the gesture and switch once on release.
            var still=drag.start
            still.pin(drag.grip,to:point)
            displayPlacement(still,in:box)
        } else {
            displayPlacement(drag.placement,in:box)
            if drag.catchingUp {scheduleTransition()}
        }
    }
    private func dockAcross(_ drag:EdgePull,in box:CGRect,at now:TimeInterval) -> Bool {
        guard drag.placement.open>0.98,pet.peekEnabled else {return false}
        let full=drag.placement.canvas
        let delta=CGPoint(x:drag.point.x-drag.origin.x,y:drag.point.y-drag.origin.y)
        guard let next=PeekEdge.destination(frame:full,box:box,delta:delta,current:nil),
              next != drag.start.edge else {return false}
        startDock(next,full:full,point:drag.point,in:box,at:now)
        return true
    }
    func advanceEdge(at now:TimeInterval) {
        if let docking {
            showDock(docking,at:now)
        } else if var drag=pull {
            guard drag.catchingUp, surface.isIdle, let box=workArea(at:drag.point) else { stopTimer();return }
            drag.move(to:drag.point,time:now)
            pull=drag
            if dockAcross(drag,in:box,at:now) {return}
            displayPlacement(drag.placement,in:box)
        } else if let glide {
            let t=(now-glide.time)/glide.duration
            if t >= 1 || !surface.isIdle {
                finish(at:glide.frame,landing:surface.isIdle)
            } else {
                displayPlacement(glide.source.toward(glide.destination,fraction:t),in:glide.box)
            }
        } else {stopTimer()}
    }
    private func finish(at frame:CGRect,landing:Bool) {
        pull=nil;glide=nil;originFrame=nil;heldAt=nil;docking=nil;freeGrab=nil
        stopTimer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setFrame(frame,display:false)
        surface.clearPlacement()
        pet.lastPosition=self.frame.origin
        surface.cancelStroke()
        if pet.now == .lifted { pet.play(landing ? .land : nil) }
        surface.invalidate()
        surface.updateLayer()
        CATransaction.commit()
        onMove?()
    }
    /// The temporary larger canvas must never become a saved window frame.
    private func interrupt() {
        guard moving || freeGrab != nil else {return}
        surface.cancelInput()
        let target=glide?.frame ?? originFrame ?? frame
        finish(at:target,landing:false)
    }
    func release(at point:CGPoint, delta:CGPoint, time now:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        // A second long press may catch a settling pose without moving it.
        // Releasing then resumes the same destination, never the temporary canvas.
        guard glide == nil || pull != nil else {return}
        guard let box=workArea(at:point) else {interrupt();return}
        if var dock=docking {
            dock.update(point,at:now,animated:surface.isIdle)
            let target=dock.docked ? dock.tucked:Self.clamp(dock.full,to:box,snap:pet.snap ? 23:0)
            let current=dock.placement(at:now,animated:surface.isIdle)
            let end=dock.docked ? EdgePlacement.tucked(dock.edge,frame:target,pose:dock.pose)
                                : EdgePlacement.upright(dock.edge,frame:target)
            pet.edge=dock.docked ? dock.edge:nil
            pet.lastPosition=target.origin
            docking=nil
            if !surface.isIdle || (current.open==end.open && hypot(current.focus.x-end.focus.x,current.focus.y-end.focus.y)<0.75) {
                finish(at:target,landing:surface.isIdle)
            } else {
                let left=abs(current.open-end.open)
                let duration=max(0.085,Double(left)*(dock.edge == .top ? 0.32:0.21))
                glide=Settle(source:current,destination:end,frame:target,box:box,time:now,duration:duration)
                displayPlacement(current,in:box)
                scheduleTransition()
            }
            return
        }
        if freeGrab != nil {pet.edge=nil;freeGrab=nil}
        let previous=pet.edge
        let h=min(pet.height,box.height*0.8)
        var active=pull
        if active?.point != point {active?.move(to:point,time:now)}
        let open=active?.shouldOpen ?? false
        let candidate=active?.placement ?? previous.map {
            EdgePlacement.tucked($0,frame:frame,pose:surface.currentPose())
        }
        var next:PeekEdge?
        let upright:CGRect
        if let drag=active {
            var straight=drag.placement
            straight.scale=h/1435;straight.open=1;straight.angle=0
            straight.pin(drag.grip,to:point)
            upright=straight.canvas
            if pet.peekEnabled && !open {next=drag.start.edge}
            else if pet.peekEnabled && drag.placement.open>0.9 {
                let hit=PeekEdge.destination(frame:upright,box:box,delta:delta,current:nil)
                if hit != drag.start.edge {next=hit}
            }
        } else {
            next=pet.peekEnabled ? PeekEdge.destination(frame:frame,box:box,delta:delta,current:previous):nil
            if var straight=candidate {
                let down=CGPoint(x:point.x-delta.x,y:point.y-delta.y)
                let q=frame.contains(down) ? straight.source(down):EdgePlacement.head
                straight.scale=h/1435;straight.angle=0;straight.open=1
                straight.pin(q,to:point)
                upright=straight.canvas
            } else { upright=frame }
        }
        let target:CGRect
        if let next {
            let center:CGPoint
            if let drag=active, next==drag.start.edge {
                // Moving along an edge keeps the head under the same finger.
                // Dragging inward and back undoes the entire reveal.
                let start=originFrame ?? frame
                center=CGPoint(x:start.midX+delta.x,y:start.midY+delta.y)
            } else {
                center=CGPoint(x:upright.midX,y:upright.midY+(next.side ? h*0.20:0))
            }
            target=next.frame(center:center,height:h,in:box)
        } else {
            target=Self.clamp(upright,to:box,snap:pet.snap ? 23:0)
        }

        let edge=next ?? candidate?.edge
        let animate=surface.isIdle && (active != nil || (pet.now == .lifted && next != previous))
        pet.edge=next
        pet.lastPosition=target.origin
        guard let edge, animate else { finish(at:target,landing:surface.isIdle);return }

        let source=pull?.placement ?? candidate ?? EdgePlacement.upright(edge,frame:frame)
        let destination:EdgePlacement
        if let next {
            let idle=PetPose(time:now,breathing:pet.breathing,edge:next)
            destination=EdgePlacement.tucked(next,frame:target,pose:idle)
        } else {
            destination=EdgePlacement.upright(edge,frame:target)
        }
        let distance=hypot(destination.focus.x-source.focus.x,destination.focus.y-source.focus.y)
        let rotation=abs(source.angle-destination.angle)
        if distance < 0.75 && rotation < 0.007 {
            finish(at:target,landing:true)
            return
        }
        let duration=min(0.43,0.12+min(0.16,distance/max(1,h)*0.27)+0.086*rotation)
        pull=nil
        glide=Settle(source:source,destination:destination,frame:target,box:box,time:now,duration:duration)
        displayPlacement(source,in:box)
        scheduleTransition()
    }
    func settle() {
        let area = NSScreen.screens.max(by: { Self.overlap($0.frame,frame)<Self.overlap($1.frame,frame) })
        let picked = (area?.frame.intersects(frame)==true ? area:NSScreen.main)
        guard let box=picked?.visibleFrame else{return}
        let saved=Self.clamp(frame,to:box,snap:pet.snap && pet.edge==nil ? 23:0)
        setFrameOrigin(saved.origin);pet.lastPosition=saved.origin
        onMove?()
    }
    static func overlap(_ a:CGRect,_ b:CGRect)->CGFloat {let r=a.intersection(b);return r.isNull ? 0:r.width*r.height}
    static func clamp(_ a:CGRect,to b:CGRect,snap:CGFloat)->CGRect {
        var origin=CGPoint(x:max(b.minX,min(a.minX,b.maxX-a.width)),y:max(b.minY,min(a.minY,b.maxY-a.height)))
        if origin.x-b.minX<snap {origin.x=b.minX}
        if b.maxX-origin.x-a.width<snap {origin.x=b.maxX-a.width}
        if origin.y-b.minY<snap {origin.y=b.minY}
        if b.maxY-origin.y-a.height<snap {origin.y=b.maxY-a.height}
        return CGRect(origin:origin,size:a.size)
    }
}
