import Foundation

extension Motion {
    private mutating func attend(_ x: Double, _ y: Double, _ weight: Double) {
        look.x += (x - look.x) * weight
        look.y += (y - look.y) * weight
    }

    // The sugar, stick and fingers are one piece. Work backwards from the
    // sugar to the wrist, then solve the two fixed-length bones on the
    // elbow-out branch. The target is in the coat's coordinate system.
    private mutating func holdCandy(at target: CGPoint, angle: Double, weight: Double) {
        let dx = target.x + 20*cos(angle) - 131*sin(angle) - 604
        let dy = target.y + 20*sin(angle) + 131*cos(angle) - 657
        let upper = hypot(71.0,109.0), lower = hypot(86.0,54.0)
        let range = hypot(dx,dy)
        let cosine = (upper*upper + range*range - lower*lower)/(2*upper*range)
        let shoulder = atan2(dy,dx) + acos(max(-1,min(1,cosine)))
        let forearm = atan2(dy - upper*sin(shoulder),dx - upper*cos(shoulder))
        let lift = shoulder - atan2(109.0,71.0)
        let bend = forearm - atan2(-54.0,86.0)
        rightArm = lift*weight
        rightElbow += (bend - lift - rightElbow)*weight
        wrist += (angle - bend - wrist)*weight
    }

    mutating func taste(_ b: Beat) {
        // Check the candy, bring it in a shallow arc, taste, then savour it.
        let reach = b.curve((0,0),(0.10,-0.045),(0.29,0.78),(0.393,1),(0.544,1),
                            (0.616,0.79),(0.77,0.18),(0.88,-0.024),(1,0))
        let lean = b.curve((0,0),(0.09,-0.09),(0.37,1),(0.51,0.93),(0.69,-0.52),(0.8,-0.40),(1,0))
        let enjoy = b.gate(0.42,0.605,0.752,0.984)
        attend(0.82,0.82,b.gate(0.008,0.076,0.51,0.70))
        headTilt += 0.071*lean
        roll += 0.038*lean
        hipsX += 10*lean
        hipsY += 10*lean - 8*enjoy
        hair += b.curve((0,0),(0.29,-0.021),(0.492,0.045),(0.78,-0.032),(0.92,0.008),(1,0))
        leftElbow += 0.044*reach
        lip = b.curve((0.078,0),(0.238,0.53),(0.346,0.26),(0.432,0.77),(0.62,1),(0.80,1),(1,0))
        cheeks = b.gate(0.32,0.59,0.743,0.993)*0.79
        fond = enjoy
        lids = max(lids,b.curve((0.328,0),(0.39,0.53),(0.44,1),(0.648,1),(0.712,0.22),(0.766,0)))
        let touch = CGPoint(x:570,y:534).applying(skull).applying(trunk.inverted())
        let arc = reach*(1-reach)
        let target = CGPoint(x:741+(touch.x-741)*reach+27*arc,
                             y:581+(touch.y-581)*reach-69*arc)
        holdCandy(at:target, angle:-0.84*reach+0.14*arc, weight:b.gate(0,0.09,0.89,1))
    }

    mutating func tiptoe(_ b: Beat) {
        let reach = b.curve((0.036,0),(0.122,-0.095),(0.268,0.98),(0.38,0.86),(0.58,0.91),
                            (0.70,1),(0.858,0),(0.91,-0.08),(1,0))
        let scan = b.curve((0,0),(0.08,-0.96),(0.305,-0.84),(0.433,0.03),(0.522,1),
                           (0.708,0.82),(0.85,0.2),(0.95,0))
        let weight = b.curve((0,0),(0.13,-0.14),(0.306,-0.84),(0.47,-0.58),(0.66,1),
                             (0.76,0.85),(0.935,-0.06),(1,0))
        let tilt = b.curve((0,0),(0.19,-0.82),(0.325,-0.95),(0.572,0.87),(0.703,1),(0.933,-0.09),(1,0))
        attend(scan,-0.87,b.gate(0,0.084,0.789,0.96))
        headTilt += 0.068*tilt
        roll += 0.070*weight
        hipsX += 32*weight
        hipsY -= 35*reach
        hair += 0.083*weight - 0.055*tilt
        leftArm += 0.14*reach
        leftElbow -= 0.22*reach
        rightArm += 0.18*reach
        rightElbow += 0.33*reach
        wrist -= 0.35*reach
        lip = b.gate(0.05,0.18,0.73,0.94)*0.91
        lids = max(lids,LidMotion.blink.amount((b.t-0.385)*Routine.tiptoe.duration))
        // Rotate the boots about the ball of each foot, not the top of
        // the boot. The two heels leave the ground a little out of phase.
        let a = b.gate(0.137,0.265,0.719,0.86)
        let c = b.gate(0.155,0.30,0.695,0.84)
        left = .onToes(left:true, angle:a*(0.201+0.032*weight))
        right = .onToes(left:false, angle:-c*(0.201-0.032*weight))
    }

    mutating func sneeze(_ b: Beat) {
        // A first catch of breath, a stronger inhale, then a single release.
        // The sleeve reaches the cheek before the downward impulse.
        let breath = b.curve((0,0),(0.116,0.47),(0.185,0.14),(0.336,1),(0.396,0.87),(0.49,0))
        let dip = b.curve((0.387,0),(0.49,1),(0.556,0.64),(0.628,0.71),(0.817,-0.08),(1,0))
        let recoil = b.curve((0.407,0),(0.518,1),(0.602,0.52),(0.68,0.56),(0.854,-0.07),(1,0))
        let fold = b.curve((0.072,0),(0.19,0.17),(0.27,0.64),(0.393,0.99),(0.497,1),
                           (0.605,0.96),(0.676,0.91),(0.872,0.094),(0.956,-0.016),(1,0))
        attend(-0.53,0.58,b.gate(0,0.107,0.68,0.93))
        hipsY += 44*dip-21*breath
        hipsX -= 13*dip
        roll += 0.025*breath-0.075*dip
        headTilt += 0.043*breath-0.105*recoil
        hair += 0.025*breath+0.106*dip-0.15*recoil
        leftArm = -1.91*fold
        leftElbow = -0.678*fold
        freeWrist = 1.47*fold
        cover = b.gate(0.121,0.209,0.833,0.919)
        rightArm -= 0.23*fold
        rightElbow += 0.51*fold + 0.14*recoil
        wrist += 0.16*fold-0.08*recoil
        lids = max(lids,b.curve((0,0),(0.142,0.68),(0.213,0.30),(0.359,0.73),(0.42,1),
                                (0.58,1),(0.683,0.52),(0.731,0.63),(0.828,0)))
        lip = b.gate(0,0.155,0.706,0.978)
        yawn = 0.55*breath + 0.73*dip
        frown = 0.84*fold
        cheeks = b.gate(0.251,0.5,0.723,1)*0.71
    }

    mutating func followButterfly(_ b: Beat) {
        // She notices the first sweep before moving her shoulders. Offer a
        // perch on the sugar, keep it still, then follow the departure.
        let raise = b.curve((0.202,0),(0.26,-0.062),(0.394,0.93),(0.451,1),(0.486,0.975),
                            (0.563,1),(0.659,0.974),(0.726,1.034),(0.903,0.04),(0.956,-0.033),(1,0))
        let tilt = b.curve((0.027,0),(0.134,-0.93),(0.247,-0.09),(0.392,0.99),(0.563,0.55),
                           (0.619,0.79),(0.771,0.99),(0.844,0.58),(0.947,-0.51),(1,0))
        let shift = b.curve((0.055,0),(0.19,-0.71),(0.299,0),(0.432,0.8),(0.631,0.66),
                            (0.793,1),(0.966,-0.14),(1,0))
        headTilt += 0.087*tilt
        roll += 0.043*shift
        hipsX += 16*shift
        hipsY += 8*raise - 19*b.gate(0.67,0.763,0.816,0.957)
        hair += 0.092*shift-0.053*tilt
        leftElbow += 0.055*shift
        holdCandy(at:CGPoint(x:741+111*raise,y:581-96*raise),
                  angle:0.525*raise, weight:b.gate(0.19,0.278,0.913,1))
        let focus = Butterfly.position(phase:b.t,candy:candyCenter).applying(skull.inverted())
        let dx = (focus.x-548)/288, dy = (focus.y-410)/325
        let distance = max(1,hypot(dx,dy))
        attend(dx/distance,dy/distance,b.gate(0,0.069,0.913,1))
        lids = max(lids,LidMotion.blink.amount((b.t-0.619)*Routine.butterfly.duration))
        lip = b.curve((0,0),(0.133,0.62),(0.316,0.29),(0.49,0.99),(0.649,1),(0.733,0.041),(1,0))
        fond = b.gate(0.419,0.56,0.645,0.78)
        cheeks = 0.52*fond
    }
}

extension Footfall {
    static func onToes(left: Bool, angle: Double) -> Footfall {
        let toe = left ? CGPoint(x:430,y:1443) : CGPoint(x:578,y:1444)
        let top = left ? CGPoint(x:402,y:1232) : CGPoint(x:635,y:1236)
        let dx = top.x-toe.x, dy = top.y-toe.y
        var foot = Footfall()
        foot.toe = angle
        foot.travel = dx*(cos(angle)-1) - dy*sin(angle)
        foot.lift = dy*(1-cos(angle)) - dx*sin(angle)
        return foot
    }
}
