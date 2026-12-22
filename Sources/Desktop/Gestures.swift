import AppKit

/// Keep a deliberate back-and-forth sweep. No events or points are saved to disk.
struct HeadStroke {
    private var origin: CGFloat?
    private var farthest: CGFloat = 0
    private var direction: CGFloat = 0
    private var last: Double = 0
    mutating func clear() {self=Self()}
    mutating func move(x:CGFloat, time:Double, distance:CGFloat) -> Bool {
        guard let start=origin, time >= last, time-last <= 0.75 else {
            origin=x;farthest=x;direction=0;last=time;return false
        }
        let change=x-farthest
        guard abs(change)>=1 else {return false}
        last=time
        if direction==0 {
            guard abs(x-start)>=distance*0.25 else{return false}
            direction=x>start ? 1:-1;farthest=x;return false
        }
        if change*direction>0 {farthest=x;return false}
        if abs(change)>=distance*0.22 && abs(farthest-start)+abs(change)>=distance {
            clear();return true
        }
        return false
    }
}

enum PeekEdge:String,CaseIterable {
    case left,right,top,bottom
    var side:Bool {self == .left || self == .right}
    var designSize:CGSize {side ? CGSize(width:700,height:1030):CGSize(width:1030,height:700)}
    func frame(center:CGPoint, height:CGFloat, in box:CGRect) -> CGRect {
        let s=min(height/1435,box.width/designSize.width,box.height/designSize.height)
        let size=CGSize(width:designSize.width*s,height:designSize.height*s)
        var origin=CGPoint(x:min(max(center.x-size.width/2,box.minX),box.maxX-size.width),
                           y:min(max(center.y-size.height/2,box.minY),box.maxY-size.height))
        switch self {
        case .left:origin.x=box.minX
        case .right:origin.x=box.maxX-size.width
        case .top:origin.y=box.maxY-size.height
        case .bottom:origin.y=box.minY
        }
        return CGRect(origin:origin,size:size)
    }
    /// AppKit screen coordinates, y up. Only enter when the user drags towards
    /// a boundary. Merely starting next to an edge must never tuck the pet away.
    func inward(_ delta:CGPoint) -> CGFloat {
        switch self {case .left:delta.x;case .right:-delta.x;case .top:-delta.y;case .bottom:delta.y}
    }
    func clearance(frame:CGRect,in box:CGRect) -> CGFloat {
        switch self {
        case .left: return frame.minX-box.minX
        case .right: return box.maxX-frame.maxX
        case .bottom: return frame.minY-box.minY
        case .top: return box.maxY-frame.maxY
        }
    }
    static func destination(frame:CGRect, box:CGRect, delta:CGPoint, current:PeekEdge?) -> PeekEdge? {
        if let current {return current.inward(delta)>18 ? nil:current}
        let gaps=allCases.map{ ($0,$0.clearance(frame:frame,in:box)) }
        return gaps.filter { $0.1 <= 8 && $0.0.inward(delta) < -3 }
            .min{a,b in abs(a.1-b.1)<1 ? a.0.inward(delta)<b.0.inward(delta):a.1<b.1}?.0
    }
    /// The portrait itself has a slight lean. Independent left and right
    /// angles keep the eyes level relative to their edge without mirroring
    /// the body or reversing the grabbed landmark when leaving the right side.
    var turn:CGFloat {
        switch self { case .left:1.02; case .right:-1.30; case .bottom:-0.085; case .top:.pi-0.16 }
    }
    /// Local drawing coordinates, y down. The same mapping is inverted for clicks.
    func transform(_ bounds:CGRect, pose:PetPose?=nil) -> CGAffineTransform {
        let s=min(bounds.width/designSize.width,bounds.height/designSize.height)
        let anchor:CGPoint
        switch self {
        case .left:anchor=CGPoint(x:bounds.minX,y:bounds.midY)
        case .right:anchor=CGPoint(x:bounds.maxX,y:bounds.midY)
        case .bottom:anchor=CGPoint(x:bounds.midX,y:bounds.maxY)
        case .top:anchor=CGPoint(x:bounds.midX,y:bounds.minY)
        }
        // Share the direction and timing of the full-size nuzzle. Limit
        // rotation here so only the face can emerge from the edge.
        let pat=pose.flatMap { $0.routine == .pat ? Motion($0):nil }
        let landing=pose?.routine == .land ? (pose?.dip ?? 0):0
        let base:CGFloat=self == .right ? 548 : side ? 555 : 558
        let depth=base+(pose?.breath ?? 6.5)*0.94-11*(pat?.fond ?? 0)-landing*(side ? 1.0:1.8)
        return CGAffineTransform(translationX:anchor.x,y:anchor.y)
            .scaledBy(x:s,y:s)
            .rotated(by:turn+0.48*(pat?.headTilt ?? 0)).translatedBy(x:-520,y:-depth)
    }
}

/// A single pose shared by drawing, dragging and hit testing. Coordinates in
/// the source image point down. The desktop coordinate system points up.
struct EdgePlacement {
    static let head=CGPoint(x:520,y:345)
    static let canvasCenter=CGPoint(x:502,y:630)
    let edge:PeekEdge
    var focus:CGPoint
    var scale:CGFloat
    var angle:CGFloat
    var open:CGFloat
    private var tuckedY:CGFloat? = nil

    static func tucked(_ edge:PeekEdge, frame:CGRect, pose:PetPose) -> Self {
        let t=edge.transform(CGRect(origin:.zero,size:frame.size),pose:pose)
        let head=Self.head.applying(t)
        return Self(edge:edge,focus:CGPoint(x:frame.minX+head.x,y:frame.maxY-head.y),
                    scale:hypot(t.a,t.b),angle:atan2(t.b,t.a),open:0,tuckedY:frame.maxY-head.y)
    }

    static func upright(_ edge:PeekEdge, frame:CGRect) -> Self {
        var p=Self(edge:edge,focus:.zero,scale:min(frame.width/1220,frame.height/1710),angle:0,open:1)
        p.pin(Self.canvasCenter,to:CGPoint(x:frame.midX,y:frame.midY))
        return p
    }

    var canvas: CGRect {
        let center=screen(Self.canvasCenter)
        return CGRect(x:center.x-610*scale,y:center.y-855*scale,width:1220*scale,height:1710*scale)
    }

    /// Give the rotating canvas room without changing the window dimensions
    /// every frame. The temporary transparent area is excluded from hit tests.
    func envelope(in box:CGRect) -> CGRect {
        let edge=ceil(hypot(1220,1710)*scale)+2
        let w=min(box.width,edge), h=min(box.height,edge)
        let c=screen(Self.canvasCenter)
        return CGRect(x:max(box.minX,min(box.maxX-w,(c.x-w/2).rounded())),
                      y:max(box.minY,min(box.maxY-h,(c.y-h/2).rounded())),width:w,height:h)
    }

    /// At the top, rotating from the inverted face all the way to upright in
    /// plain sight would swing a straight upside-down body across the desktop.
    /// Instead briefly tuck behind the top edge, turn while occluded, and
    /// descend feet first. Both segments pass the edge at nonzero speed.
    func visible(in area:CGRect) -> Self {
        guard edge == .top && open < 1 else {return self}
        var p=self
        let turnAt:CGFloat=0.32
        if open<turnAt {
            let u=open/turnAt
            let y=tuckedY ?? area.maxY-220*scale
            p.focus.y=y+(area.maxY+326*scale-y)*u*u
            p.angle=edge.turn
        } else {
            let u=(open-turnAt)/(1-turnAt)
            let hidden=area.maxY+1080*scale
            p.focus.y=hidden+(focus.y-hidden)*(u+u*u*(1-u))
            p.angle=0
        }
        return p
    }

    var world:CGAffineTransform {
        CGAffineTransform(translationX:focus.x,y:focus.y)
            .scaledBy(x:scale,y:-scale).rotated(by:angle)
            .translatedBy(x:-Self.head.x,y:-Self.head.y)
    }
    func screen(_ source:CGPoint) -> CGPoint { source.applying(world) }
    func source(_ screen:CGPoint) -> CGPoint { screen.applying(world.inverted()) }
    mutating func pin(_ source:CGPoint,to point:CGPoint) {
        let prior=screen(source)
        focus.x += point.x-prior.x
        focus.y += point.y-prior.y
    }
    func toward(_ end:Self, fraction:CGFloat) -> Self {
        let t=max(0,min(1,fraction))
        return interpolating(end,progress:t*t*(3-2*t))
    }
    func interpolating(_ end:Self,progress u:CGFloat) -> Self {
        func lerp(_ a:CGFloat,_ b:CGFloat) -> CGFloat { a+(b-a)*u }
        return Self(edge:end.open == 0 ? end.edge:edge,focus:CGPoint(x:lerp(focus.x,end.focus.x),y:lerp(focus.y,end.focus.y)),
                    scale:lerp(scale,end.scale),angle:lerp(angle,end.angle),open:lerp(open,end.open),
                    tuckedY:end.tuckedY ?? tuckedY)
    }
}

struct EdgePull {
    let start: EdgePlacement
    let origin: CGPoint
    let grip: CGPoint
    private(set) var point: CGPoint
    private(set) var placement: EdgePlacement
    private var time: TimeInterval
    init(_ start: EdgePlacement, at origin: CGPoint, time: TimeInterval) {
        var start=start
        // A press during the upright half of a top-edge descent catches the
        // actual body. Its position already includes the reveal displacement.
        if start.edge == .top && start.angle == 0 {start.open=1}
        self.start=start
        self.origin=origin
        self.point=origin
        self.placement=start
        self.time=time
        self.grip=start.source(origin)
    }
    var inward: CGFloat {
        start.edge.inward(CGPoint(x:point.x-origin.x,y:point.y-origin.y))
    }
    private var travel:CGFloat {
        min(215,max(58,start.scale*1435*(start.edge == .top ? 0.67 : 0.44)))
    }
    var shouldOpen:Bool { start.open*travel+inward>18 }
    private var goal:CGFloat {
        // Complete the turn even when the pointer stops as soon as the head
        // clears the threshold. Never park the pet behind the top of the screen.
        if start.edge == .top {return shouldOpen ? 1:0}
        let t=min(1,max(0,inward/travel))
        let progress=t*t*(3-2*t)
        // Re-grabbing mid-return starts exactly at the current angle.
        if inward>=0 { return start.open+(1-start.open)*progress }
        return max(0,start.open+inward/travel)
    }
    var catchingUp:Bool { abs(placement.open-goal)>0.001 }

    mutating func move(to position:CGPoint,time now:TimeInterval) {
        // A fast pull follows the finger immediately, while bounding angular
        // speed so a coalesced event cannot flip the whole pose in one frame.
        point=position
        let dt=min(1.0/30,max(0,now-time))
        time=now
        let step=CGFloat(dt)/(start.edge == .top ? 0.32:0.17)
        let delta=goal-placement.open
        placement.open += max(-step,min(step,delta))
        placement.angle=start.edge.turn*(1-placement.open)
        if start.edge == .top {
            var upright=start
            upright.angle=0
            upright.pin(grip,to:point)
            let from=start.focus.x+point.x-origin.x
            placement.focus.x=from+(upright.focus.x-from)*placement.open
            placement.focus.y=upright.focus.y
        } else {
            placement.pin(grip,to:point)
        }
    }
}

/// While held, use the unmodified grab offset, never the temporary window's
/// dimensions. A wider release band stops trackpad jitter from undoing a dock.
struct LiveDock {
    let edge: PeekEdge
    let box: CGRect
    let grab: CGPoint
    private(set) var full: CGRect
    private(set) var docked = true
    private var base: CGFloat = 0
    private var began: TimeInterval
    let pose: PetPose
    init(_ edge: PeekEdge, full: CGRect, point: CGPoint, box: CGRect, time: TimeInterval, pose: PetPose) {
        self.edge=edge; self.full=full; self.box=box; self.began=time; self.pose=pose
        grab=CGPoint(x:point.x-full.minX,y:point.y-full.minY)
    }
    var height: CGFloat { full.height*1435/1710 }
    var tucked: CGRect {
        edge.frame(center:CGPoint(x:full.midX,y:full.midY+(edge.side ? height*0.20:0)),height:height,in:box)
    }
    private var duration: Double {
        let span = docked ? 1-base : base
        return max(0.075,(edge == .top ? 0.335:0.225)*Double(span))
    }
    // A settled dock stays at its endpoint while sliding along the edge.
    mutating func settle() {base = docked ? 1:0}
    func amount(at time:TimeInterval,animated:Bool) -> CGFloat {
        let target:CGFloat = docked ? 1:0
        let t = (time-began)/duration
        if !animated || t>=1 {return target}
        let u=max(0,t)
        return base+(target-base)*u*u*(3-2*u)
    }
    func placement(at time:TimeInterval,animated:Bool)->EdgePlacement {
        let dest=EdgePlacement.tucked(edge,frame:tucked,pose:pose)
        let start=EdgePlacement.upright(edge,frame:full)
        let f=amount(at:time,animated:animated)
        // The phase is already eased. Preserve the exact starting landmark
        // when the drag reverses midway.
        return start.interpolating(dest,progress:f)
    }
    mutating func update(_ point:CGPoint,at time:TimeInterval,animated:Bool) {
        full.origin=CGPoint(x:point.x-grab.x,y:point.y-grab.y)
        let gap=edge.clearance(frame:full,in:box)
        let next = gap <= (docked ? 26:8)
        if next != docked {
            base=amount(at:time,animated:animated)
            began=time
            docked=next
        }
    }
}

