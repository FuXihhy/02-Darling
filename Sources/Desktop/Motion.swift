import Foundation

/// All distances are measured in the source drawing. Rotation units are radians.
/// A keyed curve is monotone between extrema, with a shared velocity across
/// intermediate samples. Holds, anticipation and overshoot are intentional keys.
struct Beat {
    let t: Double
    func curve(_ keys: (Double,Double)...) -> Double {
        if t <= keys[0].0 {return keys[0].1}
        guard let j = keys.firstIndex(where: { $0.0 >= t }) else {return keys.last!.1}
        let i=j-1, h=keys[j].0-keys[i].0, u=(t-keys[i].0)/h
        func slope(_ k:Int) -> Double {
            guard k>0 && k+1<keys.count else {return 0}
            let a=(keys[k].1-keys[k-1].1)/(keys[k].0-keys[k-1].0)
            let b=(keys[k+1].1-keys[k].1)/(keys[k+1].0-keys[k].0)
            return a*b>0 ? 2*a*b/(a+b):0
        }
        return keys[i].1+(keys[j].1-keys[i].1)*u*u*(3-2*u)
            + h*u*(1-u)*((1-u)*slope(i)-u*slope(j))
    }
    func gate(_ a:Double,_ b:Double,_ c:Double,_ d:Double) -> Double {
        curve((a,0),(b,1),(c,1),(d,0))
    }
}

struct Footfall {
    var lift=0.0, travel=0.0, toe=0.0
    var forward=0.0, bearing=0.0
    init() {}
    init(cycle:Double, power:Double, heading:Double, turn:Double) {
        let u=cycle-floor(cycle), beat=Beat(t:u)
        // The supporting sole travels back at constant belt speed through
        // phase zero. Continue that velocity on both sides of the seam.
        let back=u<0.5 ? -760*u : 760*(1-u)
        let swing=beat.curve((0.095,-72.2),(0.15,-114),(0.325,-208),
                            (0.468,-145),(0.615,30),(0.755,157),(0.85,114),(0.905,72.2))
        travel=heading*turn*((0.15...0.85).contains(u) ? swing:back)
        lift=power*beat.curve((0.15,0),(0.252,77),(0.39,181),(0.49,170),(0.635,118),(0.75,60),(0.85,0))
        toe=heading*turn*power*beat.curve((0.16,0),(0.293,0.51),(0.394,0.84),(0.526,0.61),
                                     (0.646,0.17),(0.76,-0.135),(0.85,0))
        forward=turn
        bearing=heading*turn
    }
}

struct Motion {
    var hipsX=0.0, hipsY=0.0, roll=0.0, ribOffset=0.0
    var headTilt=0.0, hair=0.0, puff=0.0, frown=0.0
    var leftArm=0.0, leftElbow=0.0, rightArm=0.0, rightElbow=0.0, wrist=0.0, spin=0.0
    var heading=0.0, turn=0.0, bed=0.0
    var left=Footfall(), right=Footfall()
    var look=CGPoint.zero, lids=0.0, lip=0.0, sleepy=0.0
    var yawn=0.0, grumpy=0.0, freeWrist=0.0
    var fond=0.0, restingLids=0.0, cheeks=0.0, otherLid=0.0
    var cover=0.0
    // Only the boarding gesture fans the fingers of the free hand.
    var palm=0.0
    private var music=0.0, audio=0.0
    var earphones:Double {max(music,audio)}
    init(_ p:PetPose) {
        self.init(source:p)
        if p.carriedAsleep {
            // Keep sleeping through a drag. The feet still swing and land,
            // but a smile must not flash between sleep and the first yawn.
            var nap=p
            nap.routine = .sleepy
            nap.phase = Nap.entry / Nap.duration
            nap.carriedAsleep=false
            let rest=Motion(source:nap)
            let feet=(left,right), drop=hipsY
            self=rest
            left=feet.0; right=feet.1; hipsY += drop
        }
        otherLid = p.routine == .wink ? 0:lids
        audio=p.audioMix ?? (p.headset ? 1:0)
        defer {
            p.carry.flex(&left,side:-1)
            p.carry.flex(&right,side:1)
        }
        guard let old=p.leaving, p.previousWeight>0 else {return}
        // Blend the joint configuration, never the two rasterized figures.
        let w=p.previousWeight
        func mix(_ a:Double,_ b:Double)->Double {a+(b-a)*w}
        func foot(_ a:Footfall,_ b:Footfall)->Footfall {
            var f=Footfall()
            f.lift=mix(a.lift,b.lift); f.travel=mix(a.travel,b.travel)
            f.toe=mix(a.toe,b.toe); f.bearing=mix(a.bearing,b.bearing)
            f.forward=mix(a.forward,b.forward)
            return f
        }
        heading=mix(heading,old.heading); turn=mix(turn,old.turn)
        bed=mix(bed,old.bed)
        left=foot(left,old.left);right=foot(right,old.right)
        hipsX=mix(hipsX,old.hipsX);hipsY=mix(hipsY,old.hipsY)
        roll=mix(roll,old.roll);ribOffset=mix(ribOffset,old.ribOffset)
        headTilt=mix(headTilt,old.headTilt);puff=mix(puff,old.puff)
        frown=mix(frown,old.frown);hair=mix(hair,old.hair)
        leftArm=mix(leftArm,old.leftArm);leftElbow=mix(leftElbow,old.leftElbow)
        rightArm=mix(rightArm,old.rightArm);rightElbow=mix(rightElbow,old.rightElbow)
        wrist=mix(wrist,old.wrist)
        // A finished turn is equivalent to zero. Use the short arc when
        // interrupted so the candy doesn't unwind in a fraction of a second.
        spin += (old.spin-spin).remainder(dividingBy:2 * .pi)*w
        look=CGPoint(x:mix(look.x,old.look.x),y:mix(look.y,old.look.y))
        lids=mix(lids,old.lids);otherLid=mix(otherLid,old.otherLid)
        lip=mix(lip,old.lip);cheeks=mix(cheeks,old.cheeks)
        fond=mix(fond,old.fond)
        restingLids=mix(restingLids,old.restingLids)
        yawn=mix(yawn,old.yawn); grumpy=mix(grumpy,old.grumpy)
        freeWrist=mix(freeWrist,old.freeWrist)
        cover=mix(cover,old.cover)
        sleepy=mix(sleepy,old.sleepy)
        music=mix(music,old.music)
    }
    private init(source p:PetPose) {
        let b=Beat(t:p.phase), t=p.phase
        let w=b.gate(0,0.18,0.78,1)
        look=p.glance
        lids=p.blink
        headTilt=p.glance.x*0.017
        ribOffset = -p.breath*0.80
        hair = -0.004*p.glance.x
        rightElbow = -0.004*p.breath
        wrist = 0.002*p.breath
        if p.routine == .music {music=w}
        func gaze(_ x:Double,_ y:Double,_ f:Double) {
            look.x += (x-look.x)*f
            look.y += (y-look.y)*f
        }
        guard let action=p.routine else {return}
        switch action {
        case .taste: taste(b)
        case .tiptoe: tiptoe(b)
        case .sneeze: sneeze(b)
        case .butterfly: followButterfly(b)
        case .sweet:
            // Look first. Lift the whole forearm, test the weight, roll the
            // stick between the fingers twice, follow through and lower it.
            let attend=b.gate(0,0.075,0.79,0.94)
            let raise=b.curve((0.03,0),(0.12,-0.12),(0.275,1),(0.38,0.9),(0.65,1),(0.76,0.87),(0.93,-0.06),(1,0))
            let turn=b.curve((0.15,0),(0.25,-0.33),(0.41,1),(0.52,0.53),(0.635,-0.31),(0.765,0.64),(0.88,-0.055),(0.98,0))
            rightArm -= 0.235*raise
            rightElbow += -0.15*raise+0.095*turn
            wrist += 0.42*turn+0.76*raise
            spin=b.curve((0.23,0),(0.45,3.8),(0.56,4.35),(0.72,7.1),(0.87,2*Double.pi))
            gaze(0.80+0.16*turn,0.74-0.33*raise,attend)
            headTilt += 0.052*raise - 0.014*turn
            roll += 0.017*raise
            hipsY += 3*turn
            hair += 0.035*raise
            lids=max(lids, b.gate(0.754,0.775,0.78,0.81))
        case .sleepy, .wake, .grumpyWake:
            // Three separate clocks. In particular, lengthening sleep must
            // never slow down the lip closure, breathing, or the two blinks.
            let nap=action == .sleepy
            let cross=action == .grumpyWake
            let elapsed=t*action.duration
            let settle=Beat(t:nap ? min(elapsed,Nap.entry):Nap.entry)
            let rise=Beat(t:nap ? max(0,(elapsed-Nap.wakingAt)/Nap.rise):t)
            if p.inBed {
                bed=settle.curve((0.14,0),(0.59,0.12),(1.71,0.81),(2.44,1))
                    * rise.curve((0.028,1),(0.12,0.88),(0.36,0.08),(0.44,0))
            }
            let d=settle.curve((0,0),(0.43,0.08),(1.21,0.51),(1.57,0.46),(2.55,1))
                * rise.curve((0,1),(0.08,0.92),(0.31,0.11),(0.51,0),(1,0))
            let loose=settle.curve((0.16,0),(1.35,0.43),(2.56,1))
                * rise.curve((0,1),(0.19,0.83),(0.45,0.18),(0.86,0))
            let sleep=settle.curve((0.55,0),(2.51,1))*rise.curve((0,1),(0.285,0))
            let lookDown=settle.curve((0,0),(0.63,1))*rise.curve((0,1),(0.74,0))
            let fatigue=settle.curve((0,0),(0.54,1))*rise.curve((0.64,1),(0.96,0))
            let eyes=settle.curve((0,0),(0.51,0.16),(1.16,0.74),(1.49,0.57),(2.14,1))
            let opening=rise.curve((0,1),(0.075,0.91),(0.16,0.49),(0.28,1),(0.52,1),
                                   (0.664,0.30),(0.76,0.17),(0.791,0.95),(0.844,0),(1,0))
            let stretch=rise.curve((0.066,0),(0.245,0.43),(0.409,0.96),(0.499,1),
                                   (0.588,0.89),(0.786,0.15),(0.91,0))
            let release=rise.gate(0.54,0.746,0.79,0.95)
            yawn=rise.curve((0.146,0),(0.266,0.49),(0.41,1),(0.51,0.93),(0.61,0.25),(0.696,0))
            grumpy=cross ? rise.gate(0.50,0.655,0.833,0.969):0
            let sigh=0.5-0.5*cos(p.time*(2 * .pi/4.5))
            let exhale=sigh*sleep
            // Chin and collar share one pivot. Once asleep, the cursor may
            // move freely without steering the head or tugging at the hair.
            headTilt *= 1-lookDown
            hair *= 1-lookDown
            headTilt += 0.083*d+0.008*exhale-0.050*stretch-0.030*grumpy
            roll += 0.053*d+0.039*stretch-0.024*grumpy
            hipsX += 21*d+7*stretch-5*grumpy
            hipsY += 25*d+8*exhale-18*stretch+4*release
            ribOffset *= 1-0.92*sleep
            // The free arm leads with the shoulder. The elbow extends later,
            // folds back first, and brings the relaxed fist back to the waist.
            leftArm += -0.17*loose + 1.83*stretch
            leftElbow += 0.66*loose + 1.36*rise.curve((0.124,0),(0.33,0.64),(0.462,1),
                                                    (0.545,0.95),(0.72,0.24),(0.879,0))
            freeWrist=rise.curve((0.091,0),(0.24,0.52),(0.36,0.81),(0.505,0.93),(0.68,0.78),(0.81,0.18),(0.905,0))
            rightArm += 0.17*loose-0.24*stretch
            rightElbow += 0.52*loose+0.027*exhale+0.27*stretch
            wrist += 0.34*loose+0.23*stretch
            if bed>0 {
                // Fold the forearms in before the blanket reaches the chest.
                let tuck=p.smooth((bed-0.02)/0.57)
                let curl=p.smooth((bed-0.42)/0.54)
                headTilt -= 0.164*curl
                leftArm += (0.05-leftArm)*tuck - 0.81*curl
                leftElbow += (-0.47-leftElbow)*tuck - 1.04*curl
                freeWrist += (0.52-freeWrist)*curl
                rightArm += (0.95-rightArm)*tuck
                rightElbow += (1.13-rightElbow)*tuck
                wrist += (1.06-wrist)*tuck
                left.lift += 112*sin(.pi*bed)
                right.lift += 93*sin(.pi*bed)
            }
            hair += -0.055*loose-0.021*stretch+0.017*release
            gaze(0.12,0.71,lookDown)
            gaze(-0.83,0.08,grumpy)
            lids=max(lids,eyes*opening,0.45*grumpy)
            restingLids=fatigue*(1-0.77*stretch)*(1-0.81*grumpy)
            sleepy=sleep
            // The smile settles once, just ahead of the final eyelid drop.
            // No pulse or lip parting on the 31.5 s hold.
            lip=settle.curve((0.08,0),(0.71,0.41),(1.35,0.90),(1.71,1))
                * rise.curve((cross ? 0.882:0.775,1),(1,0))
            frown=0.92*grumpy
            cheeks=0.29*yawn+0.63*grumpy
        case .run,.runLeft:
            // Orthographic three-quarter view. Turn each boot during its
            // first swing and return it to the drawn stance on the last.
            let d:Double=action == .run ? 1:-1
            let drive=b.gate(0.025,0.16,0.79,0.953)
            let cycle=(t-0.15)/0.145
            let angle=cycle*2*Double.pi
            left=Footfall(cycle:cycle,power:drive,heading:d,turn:b.gate(0.049,0.119,0.769,0.842))
            right=Footfall(cycle:cycle+0.5,power:drive,heading:d,turn:b.gate(0.119,0.19,0.84,0.912))
            heading=d*drive
            // Lead the launch with the face. Keep the chin oriented along
            // the stride until the last supporting foot comes back to rest.
            if d<0 {
                turn=b.gate(0.005,0.123,0.831,0.977)
                // A brief anticipatory blink releases the gaze as she turns.
                lids=max(lids,b.gate(0.035,0.052,0.070,0.091),b.gate(0.878,0.893,0.907,0.93))
            }
            let prep=b.curve((0,0),(0.073,19),(0.15,0),(0.89,0),(0.946,12),(0.984,-1.8),(1,0))
            hipsX = (d>0 ? -32:-49)*heading
            hipsY = prep+(23*cos(2*angle-0.16)-7)*drive
            roll = heading*(0.172+0.012*cos(2*angle-0.49))
            headTilt -= heading*(0.076+0.011*cos(2*angle-1.06))
            hair += heading*(0.33+0.048*cos(2*angle-1.48))
            gaze(0.985*d,0.03,b.gate(0,0.09,0.85,1))
            // The elbow leads the wrist. Both forearms fold toward the
            // heading, with the trailing hand dropping down by the hip.
            let swing=d*sin(angle+0.17), follow=d*sin(angle-0.11)
            leftArm = drive*(-0.56-0.69*swing)
            rightArm = drive*(0.51+0.69*swing)
            let foreL=d>0 ? -0.36-0.77*follow : 3.50-0.73*follow
            let foreR=d>0 ? -0.23+0.48*follow : -3.01+0.48*follow
            leftElbow = (foreL-0.973)*drive-leftArm
            rightElbow += (foreR+0.561)*drive-rightArm
            freeWrist = drive*(d>0 ? 0.85:1.095)
            let grip=0.15+d*0.60+0.13*follow
            wrist += drive*(grip-foreR-0.561)
        case .hop,.cheer:
            let high=action == .cheer
            let launch=high ? 0.23:0.205, touch=high ? 0.61:0.72
            let air=max(0,min(1,(t-launch)/(touch-launch)))
            let flight=4*air*(1-air)
            // Take longer to straighten after the short hop. The feet
            // remain planted through compression and recovery.
            let recovery=high ? 0.17:0.218
            let crouch=b.curve((0,0),(launch*0.69,38),(launch,0),(touch,0),
                               (touch+0.08,high ? 33:28),(touch+recovery,high ? -3:-1.5),(1,0))
            let height=flight*(high ? 162:131)
            hipsY = crouch-height
            headTilt += (high ? 0.042:-0.029)*flight
            roll += (high ? -0.042:0.023)*flight
            hair += flight*0.051-crouch*0.0008
            left.lift=height+(high ? 102:25)*flight
            right.lift=height+(high ? 21:43)*flight
            left.toe=0.22*flight
            right.toe = -0.18*flight
            left.travel = -31*flight
            right.travel = 21*flight
            leftArm = flight*0.46
            leftElbow = -flight*(high ? 2.48:0.44)
            rightArm = -flight*(high ? 0.41:0.29)
            rightElbow += flight*(high ? -0.23:0.4)
            wrist += (high ? 0.98:0.32)*flight
            if high {lids=max(lids,b.gate(0.25,0.30,0.48,0.55))}
            gaze(0,-0.7,flight)
        case .music:
            let a=2*Double.pi*6*t, sway=sin(a)*w
            hipsX=26*sway; roll=0.046*sway
            headTilt += sin(a-0.75)*w*0.038
            hipsY += w*9*cos(2*a)
            hair += 0.047*w*sin(a-1.34)
            rightElbow += 0.14*w*sin(2*a-0.45)
            wrist += 0.14*w*sin(2*a-0.94)
            lids=max(lids,b.gate(0.29,0.32,0.48,0.52),b.gate(0.69,0.72,0.77,0.81))
        case .stars:
            let scan=b.curve((0,0),(0.115,0.96),(0.545,-0.99),(0.635,-0.83),(0.9,0.92),(1,0))
            let watch=b.gate(0,0.11,0.90,1)
            gaze(scan,-1,watch)
            headTilt += 0.069*scan
            hipsY -= watch*5
            roll += 0.026*scan
            rightElbow += 0.22*watch
            hair += 0.035*scan
        case .nod:
            let dip=b.curve((0,0),(0.095,-0.21),(0.29,1),(0.465,0.13),(0.64,0.73),(0.87,-0.056),(1,0))
            hipsY += 15*dip;roll += 0.012*dip
            hair -= dip*0.022; headTilt += 0.033*dip
            gaze(0,0.73,max(0,dip))
            lids=max(lids,b.gate(0.21,0.285,0.32,0.404))
        case .tilt,.ask,.busy:
            let lean=b.curve((0.03,0),(0.19,0.17),(0.38,1),(0.62,0.89),(0.735,0.99),(0.96,-0.05),(1,0))
            let dir=action == .tilt ? -1.0:0.74
            gaze(dir*0.79,action == .busy ? -0.65:-0.17,b.gate(0,0.13,0.74,0.98))
            headTilt += dir*0.097*lean
            roll += dir*0.04*lean
            rightElbow += 0.23*lean
            hair -= dir*0.051*lean
            lip=action == .busy ? w:0
        case .shy,.wink:
            let shy=action == .shy
            let flick=b.curve((0,0),(0.14,-0.17),(0.398,1),(0.68,0.72),(1,0))
            headTilt += (shy ? -0.064:0.052)*flick
            roll += 0.025*flick
            rightElbow += (shy ? -0.22:0.13)*flick
            cheeks=w*(shy ? 1:0.45)
            if shy {
                gaze(-0.81,0.62,b.gate(0,0.145,0.68,0.94))
                hipsY += flick*9
                lids=max(lids,b.gate(0.26,0.29,0.36,0.435))
            } else { lids=LidMotion.wink.amount(t*action.duration-0.105) }
        case .pout:
            // Seal the lips, fill the cheeks, avert the eyes, then let the
            // air out. No side-to-side head translation or oscillation.
            let seal=b.gate(0.018,0.174,0.795,0.971)
            let fill=b.curve((0.132,0),(0.34,0.36),(0.56,0.33),(0.704,0.29),(0.862,0))
            let turn=b.curve((0.09,0),(0.41,1),(0.69,0.93),(0.934,-0.03),(1,0))
            lip=seal; frown=0.62*seal; puff=fill; cheeks=0.23*seal+0.86*fill
            headTilt -= 0.036*turn
            roll -= 0.012*turn
            hipsX -= 6*turn;hipsY -= 5*fill
            rightElbow += 0.086*turn
            wrist += 0.045*fill
            hair += 0.017*turn
            gaze(-0.83,-0.15,b.gate(0.052,0.204,0.706,0.913))
            lids=max(lids,b.gate(0.702,0.73,0.74,0.79))
        case .upset:
            cheeks=w*0.6
            lip=b.gate(0,0.14,0.81,1);frown=lip
            headTilt -= 0.034*w
            hipsY += 16*w
            rightElbow += 0.19*w
            gaze(-0.55,0.75,w)
        case .pat:
            // Locate the touch, lean into the hand, then peek up before
            // straightening. The smile and blush outlast the closed eyes.
            let side=p.patSide
            let reach=b.curve((0,0),(0.11,-0.085),(0.34,1),(0.48,0.65),
                              (0.62,0.93),(0.84,0.18),(0.94,-0.035),(1,0))
            let settle=b.curve((0,0),(0.12,5),(0.32,-8),(0.50,6),(0.65,-4),(0.85,2),(1,0))
            let follow=b.gate(0.05,0.38,0.57,0.98)
            gaze(0.64*side,-0.66,b.gate(0,0.085,0.77,1))
            headTilt += side*0.109*reach
            roll += side*0.041*follow
            hipsX += side*9*follow
            hipsY += settle
            hair += side*0.069*(follow-reach)
            rightElbow -= 0.071*follow
            wrist += 0.10*follow
            lids=max(lids,b.curve((0.115,0),(0.20,0.66),(0.265,1),(0.55,1),
                                  (0.69,0.46),(0.79,0.26),(0.925,0)))
            fond=b.curve((0.055,0),(0.28,0.90),(0.41,1),(0.59,0.91),(0.78,0.67),(1,0))
            cheeks=b.curve((0.09,0),(0.28,0.91),(0.45,1),(0.66,0.85),(0.88,0.38),(1,0))
            lip=b.curve((0.055,0),(0.21,0.65),(0.35,1),(0.55,1),(0.75,0.60),(1,0))
        case .lifted:
            let ease=p.smooth(t*action.duration/0.14)
            let freedom=p.smooth((1110-p.carry.grip.y)/230)
            let lift=freedom*ease, drag=p.carry.trail*freedom
            left.travel = -13*lift+18*drag; right.travel=13*lift+21*drag
            left.toe = 0.078*lift; right.toe = -0.078*lift
            left.lift = 14*lift;right.lift=19*lift
            hair -= 0.028*drag
            if p.carry.grip.y<510 {
                leftArm -= 0.043*drag
                rightElbow += 0.072*drag
            }
        case .land:
            let settle=b.curve((0,0),(0.21,34),(0.47,-6),(0.72,3),(1,0))
            hipsY=settle; hair += 0.00038*settle
            rightElbow += settle*0.003
        case .look:break
        }
    }
}


// Each surface remembers its own gaze, since preview and desktop may be on
// different screens. A second interruption samples the already blended pose.
struct PoseHandoff {
    private var last: PetPose?
    private var lastStart:Double?
    private var source:PetPose?
    private var began=0.0
    private var duration=0.185
    // Playback belongs to the surface and can change while the action stays
    // idle. A reversal starts at the exact displayed opacity.
    private var audioTarget=false
    private var fadeFrom=0.0, fadeStart=0.0
    private(set) var fading=false
    var isSettling:Bool { source != nil || fading }
    private mutating func playback(_ p:PetPose, animated:Bool)->Double {
        if !animated {
            audioTarget=p.headset;fading=false
            return p.headset ? 1:0
        }
        let target=audioTarget ? 1.0:0
        let t=(p.time-fadeStart)/(audioTarget ? 0.85:0.65)
        let current=fading ? fadeFrom+(target-fadeFrom)*p.smooth(t):target
        if p.headset != audioTarget {
            fadeFrom=current;fadeStart=p.time;audioTarget=p.headset
            fading=abs(current-(audioTarget ? 1:0))>0.00001
        } else if t>=1 {fading=false}
        return current
    }
    mutating func sample(_ input:PetPose,start:Double,animated:Bool) -> PetPose {
        var next=input
        next.audioMix=playback(input,animated:animated)
        if !animated || input.edge != nil { source=nil }
        else if let prior=last, lastStart != start || prior.routine != input.routine {
            let elapsed=input.time-prior.time
            let unfinished = prior.routine.map { (1-prior.phase)*$0.duration > 0.025 } ?? false
            // A stop still has a pose while the arm is coming down. A new
            // click in that interval starts at the already blended joints.
            if prior.edge == nil, elapsed>=0, elapsed<0.20,
               unfinished || prior.leaving != nil || prior.carriedAsleep {
                source=prior
                began=input.time
                let m=Motion(prior)
                let reach=max(abs(m.leftArm),abs(m.rightArm),abs(m.leftArm+m.leftElbow)*0.57,
                              abs(m.rightArm+m.rightElbow)*0.72)
                // Long reaches need room to retract. Pickup and landing
                // must remain responsive to the pointer.
                duration = input.routine == .lifted || input.routine == .land ? 0.185 :
                    0.185 + 0.175*input.smooth((reach-0.28)/1.50)
            } else {source=nil}
        }
        if let previous=source {
            let dt=max(0,input.time-began)
            if dt<duration {
                var prior=previous
                // Brake the outgoing movement over the first 60 ms instead
                // of abruptly freezing its velocity on a fast keyframe.
                if let action=prior.routine, prior.leaving == nil, !prior.carriedAsleep {
                    let u=min(dt,0.06)
                    let coast=u*(1-u/0.12)
                    prior.phase=min(1,prior.phase+coast/action.duration)
                    prior.time+=coast
                }
                next.leaving=Motion(prior)
                next.previousWeight=1-next.smooth(dt/duration)
                var effects=previous.fadingEffects
                if let a=previous.routine {
                    // A normal wake already draws the same sleep marks. On
                    // stop or pickup, leave them drifting above the pillow.
                    let leavingSleep=(a == .sleepy || a.isWake) &&
                        input.routine != .sleepy && input.routine?.isWake != true
                    if leavingSleep || [.pat,.shy,.cheer,.music,.stars,.butterfly,.sneeze].contains(a) {
                        effects.append(PetEffect(routine:a,phase:previous.phase,time:previous.time,
                                                side:previous.patSide,opacity:1,bed:next.leaving?.bed ?? 0))
                    }
                }
                next.fadingEffects=effects.compactMap { old in
                    var e=old
                    e.phase+=dt/e.routine.duration
                    e.time+=dt
                    e.opacity*=next.previousWeight
                    return e.phase<1 && e.opacity>0.002 ? e:nil
                }
            } else {source=nil}
        }
        last=next
        lastStart=start
        return next
    }
}
