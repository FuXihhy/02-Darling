import AppKit

/// World units are screen points, y down. Only the pilot and the ship use
/// illustration units. Their common registration is the bridge of the nose.
struct FlightScene {
    static let eye = CGPoint(x:520,y:417)
    static let seam = 0.80
    let area, home: CGRect
    let resting: PetPose
    let inbound: Bool
    let scale, size, direction: Double
    let stance, dock: CGPoint
    var reveal:Double { resting.edge == nil ? 0:0.39 }
    var duration:Double { reveal + 2.46 }

    init(area:CGRect, home:CGRect, pose:PetPose, inbound:Bool) {
        self.area=area;self.home=home;self.resting=pose;self.inbound=inbound
        let spec=pose.edge?.designSize ?? CGSize(width:1220,height:1710)
        let s=min(home.width/spec.width,home.height/spec.height)
        scale=s
        // Keep room for both the high point of the hop and the open canopy.
        let ratio=min(s,area.width/2400,area.height/2220)
        size=ratio
        func limit(_ x:Double,_ a:Double,_ b:Double)->Double {min(max(x,a),b)}
        let eye=CGPoint(x:home.midX+18*s,y:home.midY-213*s)
        let launch=pose.edge == nil ? eye :
            CGPoint(x:limit(home.midX,area.minX+930*s,area.maxX-930*s),
                    y:limit(home.midY,area.minY+790*s,area.maxY-1060*s))
        stance=launch
        let sign: Double=launch.x<area.midX ? 1:-1
        direction=inbound ? -sign:sign
        dock=CGPoint(x:limit(launch.x+sign*284*ratio,area.minX+1120*ratio,area.maxX-1120*ratio),
                     y:limit(launch.y+245*ratio,area.minY+1020*ratio,area.maxY-885*ratio))
    }

    struct Frame {
        let t:Double, hull:CGAffineTransform, pilot:CGAffineTransform
        let opacity, closure, power, boarding, travel:Double
        let pose: PetPose, motion: Motion
        let lock:Double
        var seated:Bool { t >= FlightScene.seam }
        var coverY:Double { 770-355*boarding }
    }

    /// At u=0 the same joint sample and transform as the desktop. A return
    /// takes its own approach and landing, even though the doors run backward.
    func frame(_ u:Double)->Frame {
        let t=max(0,u-reveal), b=Beat(t:t)
        func mix(_ a:Double,_ z:Double,_ f:Double)->Double {a+(z-a)*f}
        let power=b.curve((1.34,0),(1.54,0.5),(1.69,1),(2.23,0.84))
        let boarding=b.curve((0.81,0),(1.17,1))
        let closed=b.curve((1.06,0),(1.5,1))
        let visible=b.curve((0.32,0),(0.57,1),(2.08,1),(2.27,0))
        let f=max(0,min(1,(t-1.61)/0.66))
        let travel=f*f*(1.57-0.57*f)
        let rise=b.curve((0.27,1260),(0.54,645),(0.80,220),(0.98,2),(1.07,38),(1.22,-9),(1.4,0),(1.61,46),(1.77,-35))
        let surge=b.curve((0.33,-152),(0.8,-35),(1.12,0),(1.38,0),(1.61,-56),(1.78,14))
        let pitch=b.curve((0.32,0.14),(0.90,0),(1.09,0.024),(1.3,0.0),(1.53,0.055),(1.76,-0.072),(2.06,-0.14))
        let lane=direction*(inbound ? -1:1)
        let dx=min(area.width*0.62,max(240,size*2760))
        let dy=min(area.height*0.65,max(155,size*1980))
        let axis=CGPoint(x:dock.x+direction*size*surge+lane*dx*travel,
                         y:dock.y+rise*size-dy*travel)
        let zoom=size*(1-0.71*travel)
        let vessel=CGAffineTransform(translationX:axis.x,y:axis.y).scaledBy(x:direction*zoom,y:zoom).rotated(by:pitch)
        let cast=b.curve((0.586,0),(0.813,0.64),(1.025,1))
        let depth=b.curve((0.587,0),(0.85,0.79),(1.025,1))
        let ps=mix(scale,zoom,depth)
        let bend=b.curve((0.58,0),(0.65,-165),(0.765,-285),(0.849,-235),(1.027,0))
        let landed=b.curve((0.97,0),(1.064,43),(1.158,-10),(1.27,0))
        let ready=b.curve((0.6,0),(1,1))
        let pt=CGPoint(x:mix(stance.x,axis.x,cast),
                       y:mix(stance.y,dock.y,depth)+bend*ps+(rise*ready+landed)*size-dy*travel)
        let facing=pitch*direction*ready
        var transform=CGAffineTransform(translationX:pt.x,y:pt.y).rotated(by:facing)
            .scaledBy(x:ps,y:ps).translatedBy(x:-Self.eye.x,y:-Self.eye.y)
        var lock=0.0
        if let edge=resting.edge, u<reveal {
            // Use exactly the same screen-edge reveal as a manual pull.
            let box=CGRect(origin:.zero,size:area.size)
            let base=CGRect(x:home.minX-area.minX,y:area.maxY-home.maxY,width:home.width,height:home.height)
            let end=CGRect(x:stance.x-area.minX-628*scale,y:area.maxY-stance.y-1068*scale,width:1220*scale,height:1710*scale)
            let start=EdgePlacement.tucked(edge,frame:base,pose:resting)
            let finish=EdgePlacement.upright(edge,frame:end)
            let current=start.toward(finish,fraction:u/reveal).visible(in:box)
            transform=current.world.concatenating(.init(a:1,b:0,c:0,d:-1,tx:area.minX,ty:area.maxY))
            lock=1-resting.smooth(current.open/0.7)
        }

        var p=PetPose(routine:nil,time:resting.time+u,glance:.zero,breathing:false,headset:resting.headset)
        let settle=1-resting.smooth(u/(Motion(resting).bed>0 ? 0.52:0.32))
        p.leaving=Motion(resting)
        p.previousWeight=settle
        if settle>0 {
            p.fadingEffects=resting.fadingEffects
            if let a=resting.routine {
                p.fadingEffects.append(PetEffect(routine:a,phase:resting.phase,time:resting.time,
                                                 side:resting.patSide,opacity:1,bed:p.leaving?.bed ?? 0))
            }
            for i in p.fadingEffects.indices {
                p.fadingEffects[i].opacity*=settle
                p.fadingEffects[i].time+=u
                p.fadingEffects[i].phase=min(1,p.fadingEffects[i].phase+u/p.fadingEffects[i].routine.duration)
            }
        }
        var m=Motion(p)
        let lift=b.gate(0.585,0.77,0.86,1.043)
        let lower=b.curve((0.353,0),(0.508,54),(0.60,0))
        let greet=b.gate(0.012,0.215,0.355,0.576)*resting.smooth(u/0.185)
        let look=b.curve((0,0),(0.307,0),(0.48,0.82),(0.72,0.53),(1,0.15),(1.46,0.83))
        m.hipsY+=lower
        m.roll+=0.064*lower/54+0.028*lift
        m.headTilt+=b.curve((0,0),(0.203,-0.078),(0.445,0.086),(0.65,-0.03),(0.99,0.075),(1.18,-0.048),(1.5,0.012))*(1-settle)
        m.look.x+=direction*look
        m.look.y+=b.curve((0.29,0),(0.58,0.60),(0.94,0.81),(1.3,-0.38))
        m.lip+=b.gate(0.38,0.515,0.56,0.76)*0.96
        let squeeze=b.gate(0.957,1.026,1.085,1.17)
        m.lids=max(m.lids,squeeze,b.gate(0.119,0.196,0.308,0.389)*(1-settle))
        m.otherLid=max(m.otherLid,squeeze)
        m.cheeks=max(m.cheeks,0.39*greet)
        let fall=inbound ? -1.0:1.0
        m.hair+=fall*b.curve((0.28,0),(0.538,-0.048),(0.736,0.139),(0.839,0.036),(1.0,-0.113),(1.173,0.037),(1.36,0))
        m.left.lift+=b.curve((0.565,0),(0.725,111),(0.83,130),(1.06,65))
        m.right.lift+=b.curve((0.594,0),(0.793,84),(0.904,99),(1.06,74))
        m.left.travel+=24*lift; m.right.travel+=44*lift
        m.left.toe+=0.24*lift; m.right.toe-=0.16*lift
        // Thumb is on the same free hand throughout. On return the wrist
        // follows the hair near the temple rather than replaying a goodbye.
        m.leftArm+=greet*(inbound ? 1.28:1.55)+0.32*lift-0.22*ready
        m.leftElbow+=greet*(inbound ? 2.37:1.71)-0.89*lift-0.21*ready
        m.freeWrist+=greet*(inbound ? 1.54:1.34+0.27*sin((t-0.179)*36))
        m.palm=greet
        m.rightArm+=0.13*greet-0.37*lift+0.4*ready
        m.rightElbow+=0.19*greet+0.33*lift+0.79*ready
        m.wrist+=0.22*lift+0.52*ready
        return Frame(t:t,hull:vessel,pilot:transform,opacity:visible,closure:closed,power:power,boarding:boarding,
                     travel:travel,pose:p,motion:m,lock:lock)
    }
}

extension FlightScene {
    @MainActor func draw(_ g:CGContext,at u:Double) {
        let f=frame(u)
        g.saveGState()
        defer {g.restoreGState()}
        g.clip(to:area)
        func pilot() {
            g.saveGState()
            if f.seated {
                // This opening follows the lower door in local coordinates.
                // Clip inside the opaque armour, never at the pilot's waist.
                g.concatenate(f.hull)
                g.clip(to:CGRect(x:-1300,y:-1700,width:2600,height:1700+f.coverY))
                g.concatenate(f.hull.inverted())
            }
            g.concatenate(f.pilot)
            Illustration.shared.draw(g,pose:f.pose,in:CGRect(x:-108,y:-225,width:1220,height:1710),joints:f.motion)
            if let edge=resting.edge {Illustration.shared.departingLock(g,edge:edge,amount:f.lock)}
            g.restoreGState()
        }
        if f.opacity == 0 && !f.seated {pilot();return}
        exhaust(g,at:u,sample:f)
        guard f.opacity>0 else {return}
        g.saveGState()
        if f.opacity<1 {
            g.setAlpha(f.opacity)
            let extent=CGRect(x:-1250,y:-1050,width:2500,height:2540).applying(f.hull)
            g.beginTransparencyLayer(in:extent,auxiliaryInfo:nil)
        }
        g.saveGState()
        g.concatenate(f.hull)
        ShuttleArt.back(g,closure:f.closure,power:f.power,boarding:f.boarding)
        g.restoreGState()
        if f.seated {pilot()}
        g.saveGState()
        g.concatenate(f.hull)
        ShuttleArt.front(g,closure:f.closure,power:f.power,boarding:f.boarding)
        g.restoreGState()
        if f.opacity<1 {g.endTransparencyLayer()}
        g.restoreGState()
        if !f.seated {pilot()}
    }

    /// Emit at the nozzles, so the two trails follow the pitched hull. Sample
    /// the flight path rather than the refresh rate of the monitor.
    private func exhaust(_ g:CGContext,at u:Double,sample f:Frame) {
        guard f.t>1.60 else {return}
        let amplitude=Beat(t:f.t).gate(1.60,1.90,2.17,2.45)
        guard amplitude>0 else {return}
        let pts=(0...15).map { i in frame(min(duration,u+(inbound ? 1:-1)*Double(i)*0.016)).hull }
        g.saveGState()
        g.setLineCap(.round)
        for jet in [CGPoint(x:-748,y:546),CGPoint(x:-474,y:654)] {
            for i in 1..<pts.count {
                let block=1-Double(i)/16
                let start=jet.applying(pts[i-1]), end=jet.applying(pts[i])
                for (width,alpha,ink) in [(72.0,0.22,0x05cedd),(25.0,0.85,0x35ecf3),(9.0,0.94,0xf7ffff)] {
                    g.setLineWidth(max(0.55,width*size*block))
                    g.setStrokeColor(CGColor(srgbRed:CGFloat(ink>>16)/255,green:CGFloat((ink>>8)&255)/255,
                                             blue:CGFloat(ink&255)/255,alpha:alpha*block*amplitude))
                    g.move(to:start);g.addLine(to:end);g.strokePath()
                }
            }
        }
        // Let the reflection stay for a beat after the ship is out of sight.
        let sparkle=Beat(t:f.t).gate(2.058,2.191,2.208,2.443)
        let q=CGPoint(x:495,y:-285).applying(frame(reveal+2.115).hull)
        g.translateBy(x:q.x,y:q.y)
        g.setFillColor(CGColor(srgbRed:1,green:0.72,blue:0.17,alpha:sparkle))
        let r=112*size*sparkle
        if r>0 {
            g.move(to:CGPoint(x:r,y:0))
            for _ in 0..<4 {
                g.addQuadCurve(to:CGPoint(x:0,y:r),control:CGPoint(x:r*0.075,y:r*0.075))
                g.rotate(by:.pi/2)
            }
            g.fillPath()
        }
        g.restoreGState()
    }
}
