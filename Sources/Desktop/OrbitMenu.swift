import AppKit
import SwiftUI

enum OrbitChoice: Int, CaseIterable {
    case interact, home, hide
    var label: String {
        switch self {
        case .interact: "互动"
        case .home: "工作台"
        case .hide: "隐藏02"
        }
    }
}

/// Use the same scale for placement, drawing, hit testing and the in-app preview.
struct OrbitMetrics {
    static let range = 0.55...1.20
    static let normal = 0.70
    let scale: CGFloat
    init(_ value: Double) {
        scale=value.isFinite ? min(Self.range.upperBound,max(Self.range.lowerBound,value)):Self.normal
    }
    var buttonRadius: CGFloat { (36*scale).rounded() }
    var hitRadius: CGFloat { max(24,buttonRadius+4) }
    var halfPanel: CGFloat { buttonRadius+10 }
    var icon: CGFloat { max(17,(28*scale).rounded()) }
    var font: CGFloat { max(9.5,(13*sqrt(scale)*2).rounded()/2) }
    var glint: CGFloat { buttonRadius+max(10,19*scale) }
}

/// Rotate the arc around the face, narrow it near corners, and if necessary
/// shift all three buttons together. Geometry is in screen points (y up).
struct OrbitLayout {
    let metrics: OrbitMetrics
    let origin: CGPoint
    let radius, axis, step: CGFloat
    func point(_ index: CGFloat) -> CGPoint {
        let a = axis + (1-index)*step
        return CGPoint(x: origin.x + radius*cos(a), y: origin.y + radius*sin(a))
    }
    func center(of choice: OrbitChoice) -> CGPoint { point(CGFloat(choice.rawValue)) }
    func choice(at p: CGPoint, slop: CGFloat = 0) -> OrbitChoice? {
        OrbitChoice.allCases.first {
            let c = center(of: $0)
            return hypot(c.x-p.x, c.y-p.y) <= metrics.hitRadius+slop
        }
    }
    var bounds: CGRect {
        let d = radius + metrics.halfPanel
        return CGRect(x: origin.x-d, y: origin.y-d, width: d*2, height: d*2)
    }
    static func fit(pet: CGRect, edge: PeekEdge?, area: CGRect, avoiding: [CGRect],
                    scale: Double = OrbitMetrics.normal) -> Self {
        let m=OrbitMetrics(scale)
        let head = CGPoint(x: pet.midX, y: pet.midY + (edge == nil ? pet.height/6 : 0))
        let direction: CGFloat
        switch edge {
        case .left: direction = 0
        case .right: direction = 180
        case .top: direction = -90
        default: direction = 90
        }
        let face = edge == nil
            ? CGRect(x:head.x-pet.width*0.27, y:head.y-pet.height*0.19,
                     width:pet.width*0.54, height:pet.height*0.38)
            : pet.insetBy(dx:pet.width*0.06,dy:pet.height*0.08)
        let body = pet.insetBy(dx:pet.width*0.23,dy:pet.height*0.125)
        // At small menu sizes on large pets, let the face set a lower bound
        // on the distance from the centre. Never shrink the pet with the arc.
        let inset = m.halfPanel
        let clearance = edge == nil ? max((face.width/2+inset)/sin(65*CGFloat.pi/180),
                                           pet.height*0.24+inset) : 0
        let reach = (edge == nil ? pet.height*0.34 : max(pet.width,pet.height)*0.55)+39
        let ideal = max(clearance, max(96,reach)*m.scale)
        let minimum=asin((m.halfPanel+m.hitRadius+2)/(2*ideal))*360 / .pi
        let preferred:CGFloat = edge == nil ? 65:min(65,max(minimum,44+33*(m.scale-0.7)))
        // On an edge the face can't get smaller with the menu. Move the
        // centre towards the desk, keeping a short arc in front of the nose.
        let halfDepth=(edge?.side == true ? pet.width:pet.height)*0.56
        let shift=edge == nil ? 0:max(0,halfDepth+inset+1-ideal*cos(preferred * .pi/180))
        let radians=direction * .pi/180
        let pivot=CGPoint(x:head.x+shift*cos(radians),y:head.y+shift*sin(radians))
        let safe = area.insetBy(dx:inset,dy:inset)
        let blocks = avoiding.filter { !$0.isEmpty && $0.intersects(area) }
        func intrusion(_ point:CGPoint,_ box:CGRect)->CGFloat {
            let dx=max(0,box.minX-point.x,point.x-box.maxX)
            let dy=max(0,box.minY-point.y,point.y-box.maxY)
            return max(0,inset-hypot(dx,dy))
        }
        var best: (layout:Self,score:CGFloat)?
        // Adjacent hover rings always have their own hit area.
        for r in [ideal,ideal+34*m.scale,ideal*0.83,ideal+78*m.scale,102*m.scale] {
            for degrees: CGFloat in [preferred,65,54,44,36,28,23] {
                let spread=degrees * .pi / 180
                guard 2*r*sin(spread/2)>m.halfPanel+m.hitRadius+1 else {continue}
                for delta in 0..<40 {
                    let turn=CGFloat((delta+1)/2) * (delta%2 == 0 ? -9 : 9)
                    let axis=(direction+turn) * .pi / 180
                    let reverse=abs(cos(axis)) > abs(sin(axis)) ? cos(axis)<0 : sin(axis)<0
                    let step=reverse ? -spread : spread
                    let start=Self(metrics:m,origin:pivot,radius:r,axis:axis,step:step)
                    let a=start.point(0), b=start.point(1), c=start.point(2)
                    let x0=safe.minX-min(a.x,b.x,c.x), x1=safe.maxX-max(a.x,b.x,c.x)
                    let y0=safe.minY-min(a.y,b.y,c.y), y1=safe.maxY-max(a.y,b.y,c.y)
                    guard x0<=x1, y0<=y1 else {continue}
                    let dx=max(x0,min(x1,0)), dy=max(y0,min(y1,0))
                    var score=abs(turn)*0.8 + abs(r-ideal) + abs(preferred-degrees)*1.6 + 2.5*hypot(dx,dy)
                    if let best,score>=best.score {continue}
                    let arc=Self(metrics:m,origin:CGPoint(x:pivot.x+dx,y:pivot.y+dy),radius:r,axis:axis,step:step)
                    for item in OrbitChoice.allCases {
                        let p=arc.center(of:item)
                        score += intrusion(p,face)*110 + intrusion(p,body)*8
                        for block in blocks {score += intrusion(p,block)*28}
                    }
                    if score==0 {return arc}
                    if score < (best?.score ?? .infinity) {best=(arc,score)}
                }
            }
        }
        return best?.layout ?? Self(metrics:m,origin:head,radius:ideal,axis:direction * .pi/180,step:1.1)
    }
}

@MainActor enum OrbitArt {
    // The small calendar/memo vector omits seams and widens the visor.
    private static func renderMark(_ size:CGFloat) -> NSImage? {
        let renderer=ImageRenderer(content:StreliziaMark(size:size))
        renderer.scale=3
        return renderer.nsImage
    }
    private static let mark = renderMark(34)
    private static let smallMark = renderMark(22)
    private static func rgb(_ c:Int,_ a:CGFloat=1) -> NSColor {
        NSColor(srgbRed:CGFloat(c>>16)/255,green:CGFloat(c>>8 & 255)/255,blue:CGFloat(c & 255)/255,alpha:a)
    }
    static func ease(_ t: CGFloat) -> CGFloat {
        let x=max(0,min(1,t))
        return x*x*(3-2*x)
    }
    static func rail(_ arc:OrbitLayout,frame:CGRect,progress:CGFloat,dark:Bool) {
        let r=ease(progress/0.85)
        guard r>0 else {return}
        func position(_ t:CGFloat) -> CGPoint {
            let p=arc.point(t)
            return CGPoint(x:p.x-frame.minX,y:frame.maxY-p.y)
        }
        // Leave a short glint beyond each end button. If it would cross the
        // current display's work area, tuck just that glint behind its button.
        let room=CGRect(origin:.zero,size:frame.size).insetBy(dx:7,dy:7)
        let end=1+arc.metrics.glint/(arc.radius*abs(arc.step))
        let lo=1-r*(room.contains(position(1-end)) ? end:1)
        let hi=1+r*(room.contains(position(1+end)) ? end:1)
        let line=NSBezierPath()
        line.move(to:position(lo))
        for i in 1...96 {line.line(to:position(lo+(hi-lo)*CGFloat(i)/96))}
        line.lineCapStyle = .round
        func stroke(_ width:CGFloat,color:NSColor) {
            color.setStroke();line.lineWidth=width;line.stroke()
        }
        let weight=sqrt(arc.metrics.scale)
        stroke(4*weight,color:rgb(0x662d52,0.12))
        stroke(2*weight,color:rgb(0xfff9ed))
        line.setLineDash([1,6*weight],count:2,phase:0)
        stroke(0.85,color:rgb(0xdb7f93))
        for p in [position(lo), position(hi)] {
            let star=NSBezierPath()
            for i in 0..<8 {
                let a=CGFloat(i)*CGFloat.pi/4,d=(i%2==0 ? 5.5:1.7)*r*weight
                let pt=CGPoint(x:p.x+cos(a)*d,y:p.y+sin(a)*d)
                if i==0 {star.move(to:pt)} else {star.line(to:pt)}
            }
            star.close()
            rgb(0x91465d,0.24).setStroke();star.lineWidth=1.3;star.stroke()
            rgb(dark ? 0xffefcc:0xfffaf3).setFill();star.fill()
        }
    }
    static func badge(_ item:OrbitChoice,center:CGPoint,metrics:OrbitMetrics,dark:Bool,progress:CGFloat,
                      highlight:CGFloat,pressed:Bool=false) {
        let t=ease((progress-0.09*CGFloat(item.rawValue)-0.10)/0.72)
        guard t>0, let g=NSGraphicsContext.current?.cgContext else {return}
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let h=ease(highlight)
        g.translateBy(x:center.x,y:center.y)
        let scale=(0.70+0.30*t)*(1+0.045*h-(pressed ? 0.08:0))
        g.scaleBy(x:scale,y:scale)
        g.setAlpha(t);g.beginTransparencyLayer(auxiliaryInfo:nil)
        defer {g.endTransparencyLayer()}
        func disk(_ r:CGFloat) -> NSBezierPath {
            NSBezierPath(ovalIn:CGRect(x:-r,y:-r,width:2*r,height:2*r))
        }
        func stroke(_ path:NSBezierPath,_ ink:NSColor,_ w:CGFloat) {
            ink.setStroke();path.lineWidth=w;path.stroke()
        }
        func tint(_ light:Int,_ dim:Int,_ hot:Int) -> NSColor {
            let normal=rgb(dark ? dim:light)
            return normal.blended(withFraction:h,of:rgb(hot)) ?? normal
        }
        let radius=metrics.buttonRadius, button=disk(radius)
        NSGraphicsContext.saveGraphicsState()
        let shadow=NSShadow()
        shadow.shadowColor=rgb(0x260b26,dark ? 0.36:0.22)
        shadow.shadowOffset=CGSize(width:0,height:-3*metrics.scale)
        shadow.shadowBlurRadius=5*metrics.scale;shadow.set()
        tint(0xfffcf9,0x3b3247,0xe63c61).setFill()
        button.fill()
        NSGraphicsContext.restoreGraphicsState()
        if h>0 {
            stroke(disk(radius+max(3,4*metrics.scale)),rgb(0xfffaf6,h),1.35)
            NSGradient(starting:rgb(0xf65e76,h),ending:rgb(0xc8254a,h))?.draw(in:button,angle:90)
        }
        stroke(button,tint(0xffffff,0xb68a99,0xfff5f7),1.35)
        if radius>=24 {stroke(disk(radius-3),tint(0xf4cdd1,0x685166,0xffb0bf),0.75)}
        let accent=tint(0xc32e4b,0xffacb8,0xffffff)
        NSGraphicsContext.saveGraphicsState()
        g.translateBy(x:0,y:-metrics.font*0.70)
        g.scaleBy(x:metrics.icon/28,y:metrics.icon/28)
        switch item {
        case .interact:
            accent.setFill()
            let heart=NSBezierPath()
            heart.move(to:CGPoint(x:0,y:-3))
            heart.curve(to:CGPoint(x:0,y:10),controlPoint1:CGPoint(x:-8,y:-12),controlPoint2:CGPoint(x:-19,y:0))
            heart.curve(to:CGPoint(x:0,y:-3),controlPoint1:CGPoint(x:19,y:0),controlPoint2:CGPoint(x:8,y:-12))
            heart.fill()
            for dir: CGFloat in [-1,1] {
                let horn=NSBezierPath()
                horn.move(to:CGPoint(x:8*dir,y:-7))
                horn.curve(to:CGPoint(x:13*dir,y:-13),controlPoint1:CGPoint(x:11*dir,y:-7),controlPoint2:CGPoint(x:12*dir,y:-10))
                horn.curve(to:CGPoint(x:6*dir,y:-7),controlPoint1:CGPoint(x:9*dir,y:-13),controlPoint2:CGPoint(x:7*dir,y:-11))
                horn.fill()
            }
        case .home:
            let p=NSBezierPath(roundedRect:CGRect(x:-11,y:-10,width:22,height:20),xRadius:4,yRadius:4)
            p.move(to:CGPoint(x:-11,y:-3));p.line(to:CGPoint(x:11,y:-3))
            p.move(to:CGPoint(x:-3,y:-3));p.line(to:CGPoint(x:-3,y:10))
            stroke(p,accent,1.85);accent.setFill()
            for x:CGFloat in [-7,-4] {NSBezierPath(ovalIn:CGRect(x:x-0.9,y:-7.4,width:1.8,height:1.8)).fill()}
        case .hide:
            (metrics.icon<25 ? smallMark:mark)?.draw(in:CGRect(x:-14,y:-14,width:28,height:28),from:.zero,
                       operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        }
        NSGraphicsContext.restoreGraphicsState()
        let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:metrics.font,weight:.semibold),
                                                .foregroundColor:tint(0x472b39,0xffeff1,0xffffff)]
        let title=NSAttributedString(string:item.label,attributes:attrs)
        let width=title.size().width
        let textScale=min(1,(radius*1.33)/width)
        g.scaleBy(x:textScale,y:1)
        title.draw(at:CGPoint(x:-width/2,y:0.32*radius-title.size().height/2))
    }
}

/// Only the three badges accept clicks. The arc is click-through, even where
/// its dashes cross another app. A nonactivating panel handles Escape locally.
@MainActor private final class OrbitPanel: NSPanel {
    let rail: Bool
    override var canBecomeKey: Bool { rail }
    override var canBecomeMain: Bool { false }
    init(frame: CGRect, pet: PetPanel, rail: Bool, isolated: Bool) {
        self.rail=rail
        super.init(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        animationBehavior = .none
        backgroundColor = .clear
        isOpaque=false;hasShadow=false;hidesOnDeactivate=false;isReleasedWhenClosed=false
        level=pet.level
        collectionBehavior=pet.collectionBehavior
        ignoresMouseEvents=rail || isolated
        if isolated {alphaValue=0}
    }
}

@MainActor private final class OrbitView: NSView {
    private weak var orbit: OrbitMenu?
    private let choice: OrbitChoice?
    private var pressed=false
    override var isFlipped:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
    override var acceptsFirstResponder:Bool {choice == nil}
    init(_ orbit: OrbitMenu, choice: OrbitChoice?, frame:CGRect) {
        self.orbit=orbit;self.choice=choice
        super.init(frame:CGRect(origin:.zero,size:frame.size))
        if let choice {
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
            setAccessibilityLabel(choice.label)
            setAccessibilityIdentifier("orbit.\(choice)")
            addTrackingArea(NSTrackingArea(rect:bounds,
                options:[.mouseEnteredAndExited,.mouseMoved,.activeAlways,.inVisibleRect],
                owner:self,userInfo:nil))
        }
    }
    required init?(coder:NSCoder){nil}
    override func accessibilityPerformPress() -> Bool {
        guard let orbit, orbit.isOpen, let choice else {return false}
        orbit.select(choice)
        return true
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay=true
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let orbit, let arc=orbit.layout, let window else {return}
        let dark=effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        if let choice {
            OrbitArt.badge(choice,center:CGPoint(x:bounds.midX,y:bounds.midY),metrics:arc.metrics,dark:dark,progress:orbit.progress,
                           highlight:orbit.lights[choice.rawValue],pressed:pressed)
        } else {
            OrbitArt.rail(arc,frame:window.frame,progress:orbit.progress,dark:dark)
        }
    }
    private func hit(_ event:NSEvent) -> Bool {
        let p=convert(event.locationInWindow, from:nil)
        guard let radius=orbit?.layout?.metrics.hitRadius else {return false}
        return hypot(p.x-bounds.midX,p.y-bounds.midY) <= radius
    }
    override func mouseEntered(with event:NSEvent) {mouseMoved(with:event)}
    override func mouseMoved(with event:NSEvent) {
        if orbit?.dragging != true {orbit?.hover(hit(event) ? choice:nil)}
    }
    override func mouseExited(with event:NSEvent) {
        if orbit?.dragging != true && orbit?.highlighted == choice {orbit?.hover(nil)}
    }
    override func mouseDown(with event:NSEvent) {
        guard hit(event) else {orbit?.dismiss();return}
        pressed=true;needsDisplay=true;orbit?.hover(choice)
    }
    override func mouseDragged(with event:NSEvent) {
        pressed=hit(event);needsDisplay=true;orbit?.hover(pressed ? choice:nil)
    }
    override func mouseUp(with event:NSEvent) {
        defer {pressed=false;needsDisplay=true}
        if pressed,hit(event),let choice {orbit?.select(choice)}
        else {orbit?.dismiss()}
    }
    override func rightMouseDown(with event:NSEvent) {orbit?.dismiss()}
    override func keyDown(with event:NSEvent) {
        if orbit?.key(event) != true {super.keyDown(with:event)}
    }
    override func cancelOperation(_ sender: Any?) {orbit?.dismiss()}
}

@MainActor final class OrbitMenu {
    var onSelect: ((OrbitChoice)->Void)?
    var onHover: ((OrbitChoice?)->Void)?
    private(set) var isOpen=false
    fileprivate private(set) var layout:OrbitLayout?
    fileprivate private(set) var progress:CGFloat=0
    fileprivate private(set) var lights=[CGFloat](repeating:0,count:OrbitChoice.allCases.count)
    fileprivate private(set) var highlighted:OrbitChoice?
    fileprivate private(set) var dragging=false
    private var start=CGPoint.zero
    private var rail:OrbitPanel?
    private var badges=[OrbitPanel]()
    private var monitors=[Any]()
    private var observers=[(NotificationCenter,NSObjectProtocol)]()
    private var timer:Timer?
    private var lastTick:TimeInterval=0
    private var reduceMotion=false

    func center(of choice:OrbitChoice) -> CGPoint? {isOpen ? layout?.center(of:choice):nil}
    func toggle(panel:PetPanel, at point:CGPoint, avoiding:[CGRect], isolated:Bool) {
        if isOpen {dismiss();return}
        guard let pet=panel.jobAnchor,let area=panel.screen?.visibleFrame,
              !panel.pet.pass, panel.pet.visible, !panel.pet.presenting else {return}
        removeWindows()
        let arc=OrbitLayout.fit(pet:pet,edge:panel.pet.edge,area:area,avoiding:avoiding,scale:panel.pet.orbitScale)
        layout=arc;start=point;dragging=false
        reduceMotion=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        isOpen=true
        progress=reduceMotion ? 1:0
        let frame=arc.bounds.intersection(area).integral
        let track=OrbitPanel(frame:frame,pet:panel,rail:true,isolated:isolated)
        rail=track
        track.contentView=OrbitView(self,choice:nil,frame:frame)
        track.orderFrontRegardless()
        if !isolated {
            track.makeFirstResponder(track.contentView)
            track.makeKey()
            observeClicks(panel)
        }
        for item in OrbitChoice.allCases {
            let p=arc.center(of:item)
            let half=arc.metrics.halfPanel
            let frame=CGRect(x:(p.x-half).rounded(),y:(p.y-half).rounded(),width:2*half,height:2*half)
            let button=OrbitPanel(frame:frame,pet:panel,rail:false,isolated:isolated)
            button.contentView=OrbitView(self,choice:item,frame:frame)
            badges.append(button)
            button.orderFrontRegardless()
        }
        startTimer()
    }
    private func observeClicks(_ pet:PetPanel) {
        let clicks:NSEvent.EventTypeMask=[.leftMouseDown,.rightMouseDown,.otherMouseDown]
        if let outside=NSEvent.addGlobalMonitorForEvents(matching:clicks, handler:{ [weak self] _ in
            self?.dismiss()
        }) {monitors.append(outside)}
        if let local=NSEvent.addLocalMonitorForEvents(matching:clicks, handler:{ [weak self,weak pet] event in
            guard let self else {return event}
            if event.window === pet && (event.type == .rightMouseDown || event.modifierFlags.contains(.control)) {
                return event // Let the original toggle close it exactly once.
            }
            if !self.badges.contains(where:{$0 === event.window}) {self.dismiss()}
            return event
        }) {monitors.append(local)}
        func close(on name:Notification.Name,object:AnyObject?=nil,in center:NotificationCenter = .default) {
            let token=center.addObserver(forName:name,object:object,queue:.main){ [weak self] _ in
                MainActor.assumeIsolated {self?.dismiss()}
            }
            observers.append((center,token))
        }
        close(on:NSWindow.didMoveNotification,object:pet)
        close(on:NSWindow.didResizeNotification,object:pet)
        close(on:NSWindow.didChangeScreenNotification,object:pet)
        close(on:NSWindow.didResignKeyNotification,object:rail)
        close(on:NSWorkspace.activeSpaceDidChangeNotification,in:NSWorkspace.shared.notificationCenter)
        close(on:NSWorkspace.screensDidSleepNotification,in:NSWorkspace.shared.notificationCenter)
    }
    func drag(to point:CGPoint) {
        guard isOpen,dragging || hypot(point.x-start.x,point.y-start.y)>6 else {return}
        dragging=true
        hover(layout?.choice(at:point,slop:2))
    }
    func release(at point:CGPoint) {
        guard isOpen else {return}
        // A release delivered at a new cursor location is not itself a
        // gesture to hide the pet. Require an actual drag over that action.
        let wasDraggingToHide=dragging && highlighted == .hide
        drag(to:point)
        guard dragging else {return}
        if highlighted == .hide && !wasDraggingToHide {dismiss();return}
        if let highlighted {select(highlighted)} else {dismiss()}
    }
    fileprivate func hover(_ item:OrbitChoice?) {
        guard isOpen,highlighted != item else {return}
        highlighted=item
        onHover?(item)
        startTimer()
    }
    fileprivate func key(_ event:NSEvent) -> Bool {
        guard isOpen else {return false}
        switch event.keyCode {
        case 53: dismiss()
        case 36,76,49: select(highlighted ?? .home)
        case 48,123,124,125,126:
            let back=event.keyCode == 123 || event.keyCode == 126 || event.modifierFlags.contains(.shift)
            let index=(highlighted?.rawValue ?? (back ? 0:-1))+(back ? -1:1)
            let count=OrbitChoice.allCases.count
            hover(OrbitChoice(rawValue:(index+count)%count))
        default: return false
        }
        return true
    }
    fileprivate func select(_ item:OrbitChoice) {
        guard isOpen else {return}
        dismiss()
        onSelect?(item)
    }
    func dismiss() {
        guard isOpen else {return}
        isOpen=false;dragging=false
        if highlighted != nil {highlighted=nil;onHover?(nil)}
        monitors.forEach {NSEvent.removeMonitor($0)}
        monitors.removeAll()
        observers.forEach {center,token in center.removeObserver(token)}
        observers.removeAll()
        for button in badges {button.ignoresMouseEvents=true}
        if progress==0 || reduceMotion {removeWindows()} else {startTimer()}
    }
    private func removeWindows() {
        timer?.invalidate();timer=nil
        for button in badges {button.orderOut(nil)}
        badges.removeAll()
        rail?.orderOut(nil);rail=nil
        layout=nil
        lights=lights.map{_ in 0}
    }
    private func startTimer() {
        guard timer == nil else {return}
        lastTick=ProcessInfo.processInfo.systemUptime
        if reduceMotion {advance(1);return}
        let t=Timer(timeInterval:1/60,repeats:true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {timer.invalidate();return}
                let now=ProcessInfo.processInfo.systemUptime
                self.advance(now-self.lastTick)
                self.lastTick=now
            }
        }
        timer=t
        RunLoop.main.add(t,forMode:.common)
    }
    private func advance(_ dt:TimeInterval) {
        guard let arc=layout else {return}
        let old=progress
        progress=isOpen ? min(1,progress+dt/0.20):max(0,progress-dt/0.14)
        if !isOpen && progress==0 {removeWindows();return}
        if progress != old {rail?.contentView?.needsDisplay=true}
        var changing=progress<1
        for (i,window) in badges.enumerated() {
            let target:CGFloat=i==highlighted?.rawValue ? 1:0
            let before=lights[i]
            lights[i]=before+max(-dt/0.11,min(dt/0.11,target-before))
            if abs(lights[i]-target)>0.0001 {changing=true}
            if old != progress {
                let u=OrbitArt.ease((progress-0.09*CGFloat(i)-0.10)/0.72)
                let p=arc.point(CGFloat(i)-(1-u)*0.22)
                let x=arc.origin.x+(p.x-arc.origin.x)*(0.80+0.20*u)
                let y=arc.origin.y+(p.y-arc.origin.y)*(0.80+0.20*u)
                let half=arc.metrics.halfPanel
                window.setFrameOrigin(CGPoint(x:(x-half).rounded(),y:(y-half).rounded()))
            }
            if old != progress || before != lights[i] {window.contentView?.needsDisplay=true}
        }
        if !changing {timer?.invalidate();timer=nil}
    }
    #if QA
    var testRail:NSPanel? {rail}
    var testBadges:[NSPanel] {badges}
    #endif
}

