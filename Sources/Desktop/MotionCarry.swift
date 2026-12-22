import Foundation

/// Source coordinates are y-down. A negative angle sends the feet to the right.
struct CarryPose {
    var grip = CGPoint(x:502,y:345)
    var angle = 0.0
    var trail = 0.0
    var transform:CGAffineTransform {
        CGAffineTransform(translationX:grip.x,y:grip.y).rotated(by:angle)
            .translatedBy(x:-grip.x,y:-grip.y)
    }
    // A pillow or blanket corner can be beyond both legs. Keep a boot
    // fixed only when the grip falls on that side of the lower body.
    static func canFlex(_ grip:CGPoint,_ side:Double)->Bool {
        grip.y<1090 || (grip.x-502)*side<0 || !(280...735).contains(grip.x)
    }
    func flex(_ foot:inout Footfall, side:Double) {
        guard angle != 0, Self.canFlex(grip,side) else {return}
        // A pivot outside the stance can lower both boots. Project the low
        // end of each sole, including the boot's rotation around its opening.
        let left=side<0, top=CGPoint(x:left ? 402:635,y:left ? 1232:1236)
        let rightLow=angle+foot.toe>0
        let edge=left ? (rightLow ? 460.0:317.0):(rightLow ? 699.0:540.0)
        let boot=CGAffineTransform(translationX:top.x+foot.travel,y:top.y-foot.lift)
            .rotated(by:foot.toe).translatedBy(x:-top.x,y:-top.y)
        let sole=CGPoint(x:edge,y:1455).applying(boot)
        let extra=max(0,sole.applying(transform).y-1455)
        foot.lift += extra*extra/(extra+6)/cos(angle)
    }
    func applying(to base:EdgePlacement) -> EdgePlacement {
        guard base.open>0.58, angle != 0 else {return base}
        let t=min(1,(base.open-0.58)/0.42)
        var result=base
        result.angle += angle*t*t*(3-2*t)
        result.pin(grip,to:base.screen(grip))
        return result
    }
}

/// A damped pendulum driven by mouse displacement. Input and display refresh
/// are independent clocks. Only drag events add impulses. When the hand stops
/// the remaining velocity dissipates, including while the button stays down.
struct CarrySwing {
    private(set) var pose=CarryPose()
    private var last=0.0, speed=0.0, velocity=0.0, theta=0.0
    private var height=242.0, lever=1.0, offset=0.0
    private var lastPoint=CGPoint.zero
    private var released:Double?
    private var positive=0.0, negative=0.0
    private static let smoothing=0.043
    private(set) var active=false

    init() {}
    init(grip:CGPoint, point:CGPoint, height:Double, at time:Double) {
        active=true
        pose.grip=grip
        lastPoint=point
        self.height=max(1,height)
        last=time
        // Below the centre of mass it is the head that lags behind the hand.
        lever=tanh((815-grip.y)/140)
        offset=max(-1,min(1,(502-grip.x)/375))
        positive=Self.limit(grip,1)
        negative=Self.limit(grip,-1)
    }
    // Stay inside the existing transparent panel, even when held by one
    // strand at the side. These contour points include the loose hair and
    // soles, with clearance for secondary motion. No rescaling or recentering.
    private static func limit(_ grip:CGPoint,_ sign:Double) -> Double {
        let frame=CGRect(x:-89,y:-206,width:1182,height:1670)
        // The sleeping head is tilted towards the candy. Even after the
        // bed has faded, the far horn and lock project well past the awake
        // outline. Bound both silhouettes for grips on the pillow or quilt.
        let outline:[(Double,Double)]=[(99,1060),(98,812),(202,190),
                     (362,0),(688,0),(816,120),(912,145),(914,492),
                     (943,700),(940,968),(906,1060),
                     (sign<0 ? 306:470,CarryPose.canFlex(grip,-1) ? 1399:1455),
                     (sign<0 ? 530:713,CarryPose.canFlex(grip,1) ? 1399:1455)]
        var low=0.0,high=0.46
        for _ in 0..<9 {
            let m=(low+high)/2
            let t=CarryPose(grip:grip,angle:sign*m).transform
            let fits=outline.allSatisfy { x,y in
                frame.contains(CGPoint(x:x,y:y).applying(t))
            }
            if fits {low=m} else {high=m}
        }
        return low
    }
    mutating func move(to point:CGPoint, at time:Double) {
        guard active, released==nil else {return}
        _=sample(at:time)
        let dx=point.x-lastPoint.x, dy=point.y-lastPoint.y
        lastPoint=point
        let input=lever*dx + offset*dy*0.53
        speed=max(-14,min(14,speed + input/(height*Self.smoothing)))
    }
    mutating func release(at time:Double) {
        guard active, released==nil else {return}
        _=sample(at:time)
        released=last
        speed=0
    }
    mutating func sample(at time:Double) -> CarryPose {
        guard active, time>last else {return pose}
        if let released, time-released >= 0.34 {
            self=CarrySwing()
            return pose
        }
        var remaining=min(1.5,time-last)
        last=time
        let held=released == nil
        while remaining>0 {
            let dt=min(remaining,1.0/240)
            remaining-=dt
            let drive=0.31*tanh(speed/2.65)
            speed *= exp(-dt/Self.smoothing)
            let spring=held ? 182.0:305.0
            let damping=held ? 9.2:21.0
            velocity += (spring*(drive-sin(theta))-damping*velocity)*dt
            theta += velocity*dt
        }
        let cap=theta<0 ? negative:positive
        let u=min(1,max(0,(time-(released ?? time))/0.34))
        let weight=1-u*u*(3-2*u)
        pose.angle=weight*cap*tanh(theta/max(0.001,cap))
        pose.trail=weight*tanh(velocity/3)
        return pose
    }
}
