import AppKit

@main struct ArtCheck {
  @MainActor private static func checkRunningFeet() {
    // Pin contact to a moving ground plane. A planted boot travels back
    // at the belt speed, while its pitch and sole height remain constant.
    for action:Routine in [.runLeft,.run] {
        let direction:Double=action == .run ? 1:-1
        var contacts=0, heights=[Int](), offsets=[Double]()
        for n in 1...3 {
            for side:Double in [-1,1] {
                for j in -14...14 {
                    let u=Double(j)/100
                    let cycle=Double(n)+(side<0 ? 0:0.5)+u
                    let pose=PetPose(routine:action,phase:0.15+cycle*0.145)
                    let m=Motion(pose)
                    let foot=side<0 ? m.left:m.right, free=side<0 ? m.right:m.left
                    precondition(foot.lift==0 && foot.toe==0 && foot.bearing==direction)
                    precondition(abs(foot.travel+760*direction*u)<0.00001)
                    precondition(free.lift>95 && m.look.x*direction>0.9)
                    contacts+=1
                    if n==1 {
                        // Locate the actual sole, relative to this ankle.
                        // Fixed left/right image lanes fail when legs pass.
                        autoreleasepool {
                            let image=Illustration.shared.frame(pose:pose,size:CGSize(width:610,height:855),scale:1)!
                            let bytes=image.dataProvider!.data!
                            withExtendedLifetime(bytes) {
                                let data=CFDataGetBytePtr(bytes)!
                                func centre(_ y:Int) -> Double? {
                                    let row=data+y*image.bytesPerRow
                                    let opaque={ (x:Int) in row[x*4+3]>=128 }
                                    let lane=0..<image.width
                                    guard let lo=lane.first(where:opaque),let hi=lane.last(where:opaque) else {return nil}
                                    return Double(lo+hi+1)-108
                                }
                                let base=(785..<855).last(where:{centre($0) != nil})!
                                let toe=centre(base-4)!
                                let ankleX=542+side*39+foot.travel
                                heights.append(base)
                                offsets.append(direction*(toe-ankleX))
                            }
                        }
                    }
                }
            }
        }
        var leftSpan=[Double](), rightSpan=[Double]()
        var lastGrip:CGPoint?, largestStep=0.0
        for i in 0...1000 {
            let t=Double(i)/1000
            let m=Motion(PetPose(routine:action,phase:t))
            for foot in [m.left,m.right] where foot.forward>0 && foot.forward<1 {
                precondition(foot.lift>0, "Only turn a boot while off the ground")
            }
            // The two forearms may not unwind through the back of the elbow
            // on entry or landing. The candy and wrist share one rigid grip,
            // even as the hand turns away from the viewer.
            let freeTurn=m.leftArm+m.leftElbow
            let gripTurn=m.rightArm+m.rightElbow
            precondition(abs(freeTurn)<3.4 && abs(gripTurn)<3.0)
            let socket=CGPoint(x:761,y:712)
            let anchor=socket.applying(m.palmR)
            let projected=socket.applying(m.cuffProjection)
            let wrist=socket.applying(m.elbowR)
            precondition(hypot(projected.x-wrist.x,projected.y-wrist.y)<0.001)
            let elbow=CGPoint(x:675,y:766).applying(m.cuffProjection)
            precondition(hypot(elbow.x-675,elbow.y-766)<0.001)
            precondition((59.0...102.0).contains(hypot(elbow.x-wrist.x,elbow.y-wrist.y)))
            precondition(hypot(anchor.x-socket.x,anchor.y-socket.y)<0.001)
            let centre=CGPoint(x:741,y:581).applying(m.palmR)
            precondition(abs(hypot(centre.x-anchor.x,centre.y-anchor.y)-hypot(20.0,131.0))<0.001)
            // A fixed sugar centre alone misses a hand that abruptly
            // switches sides. Track the projected knuckles relative to cuff.
            let knuckles=CGPoint(x:779-m.gripInset,y:678+m.gripInset*20/131)
            let grip=knuckles.applying(m.palmR).applying(m.elbowR).applying(m.shoulderR)
            let cuff=wrist.applying(m.shoulderR)
            let delta=CGPoint(x:grip.x-cuff.x,y:grip.y-cuff.y)
            if let lastGrip {
                largestStep=max(largestStep,hypot(delta.x-lastGrip.x,delta.y-lastGrip.y))
            }
            lastGrip=delta
            guard (0.2...0.74).contains(t) else {continue}
            precondition(direction*cos(freeTurn+0.973)>0.37 && direction*cos(gripTurn-0.561)>0.68)
            precondition(abs(m.freeWrist-0.973)<0.16)
            precondition(delta.x*direction>18)
            precondition(direction*m.roll>0 && direction*m.hair>0)
            for side:Double in [-1,1] {
                let leg=StrideLeg(side:side,foot:side<0 ? m.left:m.right,m:m)
                let knee=leg.knee
                let thigh=hypot(leg.hip.x-knee.x,leg.hip.y-knee.y)
                let calf=hypot(leg.ankle.x-knee.x,leg.ankle.y-knee.y)
                precondition(abs(thigh-StrideLeg.segment)<0.01 && abs(calf-thigh)<0.01)
                precondition((knee.x-(leg.hip.x+leg.ankle.x)*0.5)*direction>0)
            }
            let elbowL=CGPoint(x:325,y:757).applying(m.shoulderL).x
            let elbowR=CGPoint(x:675,y:766).applying(m.shoulderR).x
            leftSpan.append(elbowL);rightSpan.append(elbowR)
            // At maximum extension each arm leads its opposite leg.
            if abs(m.left.travel)>140 && abs(m.right.travel)>140 {
                precondition((elbowL-395)*m.left.travel<0 && (elbowR-620)*m.right.travel<0)
            }
        }
        let l=leftSpan.max()!-leftSpan.min()!, r=rightSpan.max()!-rightSpan.min()!
        precondition(l>140 && r>140 && largestStep<2.0)
        precondition(heights.max()!-heights.min()!<=1 && offsets.allSatisfy{(40...64).contains($0)})
        print("PASS",action.rawValue,contacts,"contacts",offsets.count,"rendered toes",
              offsets.min()!,offsets.max()!,"source px ahead, sole rows",heights.min()!,heights.max()!,
              "elbow spans",Int(l),Int(r),"largest grip step",largestStep)
    }
  }

  @MainActor private static func checkSleep() {
    let domain="local.darling.nap."+UUID().uuidString
    let store=UserDefaults(suiteName:domain)!
    defer {store.removePersistentDomain(forName:domain)}
    let pet=PetControls(store,chooseGrumpy:{true})
    let clock=ProcessInfo.processInfo.systemUptime
    precondition(Nap.rest>=30)
    pet.play(.sleepy,at:clock)
    var lastLip=0.0, minY=Double.infinity, maxY=0.0, stable=0
    func motion(_ action:Routine,_ elapsed:Double)->Motion {
        Motion(PetPose(routine:action,phase:elapsed/action.duration,time:elapsed+1.25,glance:.init(x:0.8,y:0.6)))
    }
    for i in 0...Int((Nap.wakingAt*60).rounded()) {
        let s=Double(i)/60
        pet.tick(clock+s)
        precondition(pet.now == .sleepy)
        let m=motion(.sleepy,s)
        precondition(m.lip>=lastLip && m.yawn==0 && m.grumpy==0)
        lastLip=m.lip
        if s>=Nap.entry {
            precondition(m.lids==1 && m.otherLid==1 && m.lip==1 && m.sleepy==1)
            precondition(abs(m.look.x-0.12)<0.0001)
            minY=min(m.hipsY,minY);maxY=max(m.hipsY,maxY)
            stable+=1
        }
    }
    precondition(stable>1800 && maxY-minY > 6)
    let stretching=motion(.sleepy,Nap.wakingAt+0.45*Nap.rise)
    precondition(stretching.yawn>0.9 && stretching.leftArm>1.65 && stretching.grumpy==0)
    pet.tick(clock+Nap.duration+0.01)
    precondition(pet.now==nil)
    print("PASS",stable,"sleep samples over",Nap.rest,"s, closed eyes, one lip closure, breathing and natural stretch")
    for action:Routine in [.wake,.grumpyWake] {
        let m=motion(action,action.duration*0.44)
        precondition(m.yawn>0.9 && m.freeWrist>0.78 && m.lids==1)
        let end=motion(action,action.duration)
        precondition(end.lip==0 && end.grumpy==0 && end.yawn==0 && end.lids==0)
        let temper=motion(action,action.duration*0.71)
        precondition((temper.grumpy>0.96)==(action == .grumpyWake))
        var handoff=PoseHandoff()
        _=handoff.sample(PetPose(routine:.sleepy,phase:0.4,time:1),start:0,animated:true)
        let start=Motion(handoff.sample(PetPose(routine:action,time:1.01),start:1.01,animated:true))
        precondition(start.lids==1 && start.lip==1 && start.yawn==0)
        for tick in 0...Int(ceil(action.duration*60)) {
            autoreleasepool {
                let sec=min(action.duration,Double(tick)/60)
                let p=PetPose(routine:action,phase:sec/action.duration,time:sec)
                let image=Illustration.shared.frame(pose:p,size:.init(width:244,height:342),scale:1)!
                let bytes=image.dataProvider!.data!
                withExtendedLifetime(bytes) {
                    let data=CFDataGetBytePtr(bytes)!
                    for y in 0..<image.height {
                        let row=data+y*image.bytesPerRow
                        precondition(row[3]==0 && row[image.width*4-1]==0)
                        if y==0 || y==image.height-1 {
                            for x in 0..<image.width {precondition(row[x*4+3]==0)}
                        }
                    }
                }
            }
        }
    }
    print("PASS both wake reactions at 60 Hz, no clipped frame, stretch, expression, clear and recover")
    let t=clock+60
    pet.play(.sleepy,at:t)
    pet.play(.busy,at:t+5,automatic:true)
    precondition(pet.sleeping(at:t+5.1))
    pet.play(.pat,at:t+6)
    precondition(pet.now == .grumpyWake)
    pet.play(.sweet,at:t+6.4)
    precondition(pet.now == .grumpyWake && pet.start==t+6)
    pet.tick(t+9)
    precondition(pet.now == .sweet)
    pet.play(.sleepy,at:t+10)
    pet.play(.run,at:t+16)
    precondition(pet.now == .wake)
    pet.tick(t+19)
    precondition(pet.now == .run)
    pet.play(.sleepy,at:t+20)
    pet.play(.sleepy,at:t+27)
    precondition(pet.sleeping(at:t+27.1))
    pet.playAll(at:t+28)
    precondition(pet.now == .grumpyWake && pet.playlist)
    pet.tick(t+31)
    precondition(pet.now == .sweet && pet.playlist)
    pet.play(.sleepy,at:t+32)
    pet.play(.pat,at:t+39)
    pet.play(nil,at:t+39.2)
    pet.tick(t+43)
    precondition(pet.now==nil && !pet.playlist)
    pet.play(.sleepy,at:t+44)
    pet.play(.hop,at:t+44+Nap.wakingAt+0.4)
    precondition(pet.now == .sleepy)
    pet.tick(t+44+Nap.duration+0.01)
    precondition(pet.now == .hop)
    precondition((0...210).contains { i in
        let n=t+44+Nap.duration+0.02+Double(i)/60
        pet.tick(n);return pet.blink(n)>0.1
    })
    let puff=(0...240).map{ motion(.pout,Double($0)/240*Routine.pout.duration).puff }.max()!
    precondition((0.3...0.37).contains(puff))
    print("PASS mild puff, repeated nap, latest pending choice, playlist, non-consecutive grumps, stop, blink reschedule")
  }


  @MainActor static func main() {
    _=NSApplication.shared
    checkSleep()
    let chosen:[Routine?]=[nil,.wink,.tilt,.sweet,.pout,.runLeft,.run,.music,.sleepy,.cheer,.stars,.hop,.lifted,.shy,.nod,.pat]
    let w=320,h=433
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w*4,pixelsHigh:h*4,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let context=NSGraphicsContext(bitmapImageRep:bitmap)!
    NSGraphicsContext.saveGraphicsState()
    let g=context.cgContext
    g.translateBy(x:0,y:CGFloat(h*4));g.scaleBy(x:1,y:-1)
    NSGraphicsContext.current=NSGraphicsContext(cgContext:g,flipped:true)
    for (index,action) in chosen.enumerated() {
      let frame=CGRect(x:index%4*w,y:index/4*h,width:w,height:h)
      g.setFillColor((index/4==1 ? NSColor.darkGray:NSColor(red:1,green:0.93,blue:0.91,alpha:1)).cgColor)
      g.fill(frame)
      let p=PetPose(routine:action,phase:action?.isRun == true ? 0.331:(action == .wink ? 0.31:0.42),time:1.9,glance:index==0 ? CGPoint(x:1,y:0):.zero)
      Illustration.shared.draw(g,pose:p,in:frame)
    }
    NSGraphicsContext.restoreGraphicsState()
    try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/check.png"))
    precondition(!Illustration.shared.contains(.zero) && Illustration.shared.contains(.init(x:502,y:300)))
    print("B art / 16 poses / hit test OK")
    for edge in PeekEdge.allCases {
        let size=edge.designSize.applying(.init(scaleX:0.45,y:0.45))
        let pose=PetPose(phase:0.5,time:1.9,glance:.init(x:0.35,y:-0.75),edge:edge)
        let frame=Illustration.shared.frame(pose:pose,size:size,scale:1)!
        let rep=NSBitmapImageRep(cgImage:frame)
        try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"Preview/peek-"+edge.rawValue+".png"))
    }
    // Look for exposed body pixels at either end of a breath and during
    // the transition from dragging to peeking, on the actual rendering path.
    let edges=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1050,pixelsHigh:840,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let edgeContext=NSGraphicsContext(bitmapImageRep:edges)!.cgContext
    NSGraphicsContext.saveGraphicsState()
    edgeContext.translateBy(x:0,y:840);edgeContext.scaleBy(x:1,y:-1)
    NSGraphicsContext.current=NSGraphicsContext(cgContext:edgeContext,flipped:true)
    for (row,edge) in [PeekEdge.left,.right,.top,.bottom].enumerated() {
        let samples=[PetPose(time:0),PetPose(time:1.63),PetPose(time:0,blink:1),PetPose(routine:.pat,phase:0.5),PetPose(routine:.land,phase:0.68,time:1.63)]
        for (col,var pose) in samples.enumerated() {
            pose.edge=edge
            pose.glance=CGPoint(x:0.10,y:-0.70)
            let tile=CGRect(x:col*210+3,y:row*210+3,width:204,height:204)
            edgeContext.setFillColor(CGColor(gray:col%2==0 ? 0.96:0.23,alpha:1));edgeContext.fill(tile)
            let size=edge.designSize.applying(.init(scaleX:0.198,y:0.198))
            let origin=CGPoint(x:edge == .right ? tile.maxX-size.width:tile.minX,y:edge == .bottom ? tile.maxY-size.height:tile.minY)
            Illustration.shared.draw(edgeContext,pose:pose,in:CGRect(origin:origin,size:size))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try! edges.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/peek-states.png"))
    print("PASS rendered four edges at rest, breathing, blinking, head pat and landing")
    let motion=LidMotion.blink
    let sampleTimes=[0.0,0.016,0.033,0.050,0.067,0.083,0.100,0.117,0.133,0.150]
    for offset in [0.0,0.005,0.010,0.015] {
        let values=(0..<14).map{motion.amount(Double($0)/60+offset)}
        precondition(values.filter{$0>0.92}.count<=2)
        precondition(values.filter{$0>0.04 && $0<0.95}.count>=4)
        precondition(values.last==0 && values.max()!>0.96)
    }
    let strip=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1200,pixelsHigh:306,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let out=NSGraphicsContext(bitmapImageRep:strip)!.cgContext
    NSGraphicsContext.saveGraphicsState()
    out.translateBy(x:0,y:306);out.scaleBy(x:1,y:-1)
    NSGraphicsContext.current=NSGraphicsContext(cgContext:out,flipped:true)
    for (i,t) in sampleTimes.enumerated() {
        out.saveGState()
        let cell=CGRect(x:i%5*240,y:i/5*153,width:240,height:153)
        out.clip(to:cell)
        out.translateBy(x:cell.minX,y:cell.minY)
        out.setFillColor(CGColor(gray:0.97,alpha:1));out.fill(CGRect(x:0,y:0,width:240,height:153))
        let label=String(format:"%3d ms",Int(t*1000))
        (label as NSString).draw(at:.init(x:91,y:129),withAttributes:[.font:NSFont.monospacedDigitSystemFont(ofSize:12,weight:.medium),.foregroundColor:NSColor.darkGray])
        out.clip(to:CGRect(x:1,y:0,width:238,height:124))
        out.translateBy(x:120,y:62)
        out.scaleBy(x:0.53,y:0.53);out.translateBy(x:-669,y:-640)
        let pose=PetPose(time:0,glance:.init(x:0.35,y:-0.5),blink:motion.amount(t))
        Illustration.shared.draw(out,pose:pose,in:CGRect(x:0,y:0,width:1220,height:1710))
        out.restoreGState()
    }
    NSGraphicsContext.restoreGraphicsState()
    try! strip.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"Preview/blink.png"))
    let winkAmount=(0...680).map {PetPose(routine:.wink,phase:Double($0)/680).lidAmount}
    precondition(winkAmount.filter{$0==1}.count<=67 && winkAmount.last==0)
    print("PASS blink at four 60 Hz offsets, intermediate frames, release and short wink")
    let smile=Illustration.shared.frame(pose:PetPose(routine:.pat,phase:0.51,time:1.5),size:.init(width:366,height:513),scale:1)!
    try! NSBitmapImageRep(cgImage:smile).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"Preview/head-pat.png"))
    func idle(_ time:Double,_ enabled:Bool) -> NSBitmapImageRep {
        let pose=PetPose(time:time,breathing:enabled)
        let image=Illustration.shared.frame(pose:pose,size:.init(width:206,height:289),scale:2)!
        return NSBitmapImageRep(cgImage:image)
    }
    func pixels(_ image:NSBitmapImageRep,_ row:Int) -> Data {
        Data(bytes:image.bitmapData!.advanced(by:row*image.bytesPerRow),count:(image.pixelsHigh-row)*image.bytesPerRow)
    }
    let rest=idle(0,true),peak=idle(PetPose.period*0.43,true)
    precondition(pixels(rest,0) != pixels(peak,0))
    precondition(pixels(rest,460) == pixels(peak,460))
    precondition(pixels(rest,0) == pixels(idle(PetPose.period,true),0))
    precondition(pixels(idle(0,false),0) == pixels(idle(PetPose.period*0.43,false),0))
    print("PASS idle inhale and exhale differ, feet identical, seamless cycle and no movement with breathing off")
    // Check each interruption twice. The second should start at the current
    // blended configuration, even when the first return is not complete.
    func samePose(_ a:Motion,_ b:Motion) {
        let values:[Double]=[a.left.lift-b.left.lift,a.right.lift-b.right.lift,
            a.hipsX-b.hipsX,a.hipsY-b.hipsY,a.roll-b.roll,a.cover-b.cover,
            a.leftArm-b.leftArm,a.leftElbow-b.leftElbow,a.rightArm-b.rightArm,a.wrist-b.wrist,
            a.hair-b.hair,a.fond-b.fond,a.look.x-b.look.x,a.look.y-b.look.y,
            a.left.forward-b.left.forward,a.right.forward-b.right.forward,a.heading-b.heading,
            a.left.bearing-b.left.bearing,a.right.bearing-b.right.bearing,
            a.left.travel-b.left.travel,a.right.travel-b.right.travel,
            a.yawn-b.yawn,a.grumpy-b.grumpy,a.freeWrist-b.freeWrist,a.lip-b.lip,a.puff-b.puff,
            a.headTilt-b.headTilt,a.ribOffset-b.ribOffset,a.rightElbow-b.rightElbow,
            a.candyCenter.x-b.candyCenter.x,a.candyCenter.y-b.candyCenter.y,
            a.lids-b.lids,a.otherLid-b.otherLid,a.earphones-b.earphones,
            sin(a.spin)-sin(b.spin),cos(a.spin)-cos(b.spin)]
        precondition(values.allSatisfy{abs($0)<0.00001})
    }
    // Assert the two independently applied drawing transforms coincide
    // throughout each action. An endpoint-only check missed the sliding jaw.
    var seen=0
    var slip=0.0, jawLengthError=0.0
    let skullCentre=CGPoint(x:523,y:310),socket=Motion.collar
    func length(_ a:CGPoint,_ b:CGPoint)->CGFloat {hypot(a.x-b.x,a.y-b.y)}
    let reference=length(socket,skullCentre)
    func checkJoint(_ m:Motion) {
        let coat=socket.applying(m.trunk)
        slip=max(slip,length(coat,socket.applying(m.skull)))
        jawLengthError=max(jawLengthError,abs(reference-length(coat,skullCentre.applying(m.skull))))
        precondition(abs(m.trunk.a*m.trunk.d-m.trunk.b*m.trunk.c-1)<0.000001)
        precondition(abs(m.headTilt)<0.13)
        seen+=1
    }
    for action in Routine.allCases {
        for step in 0...240 {
            let f=Double(step)/240
            let pose=PetPose(routine:action,phase:f,time:f*action.duration,glance:CGPoint(x:cos(f*19),y:sin(f*6)))
            let source=Motion(pose)
            checkJoint(source)
            checkJoint(Motion(PetPose(routine:.sleepy,phase:0.71,time:4,leaving:source,previousWeight:f)))
        }
    }
    precondition(slip<0.000001 && jawLengthError<0.000001)
    print("PASS",seen,"joint samples at all phases and during handoff, maximum socket slip and skull radius error (source px)",slip,jawLengthError)
    for action in Routine.gallery {
        for next:Routine? in [nil,action,.sleepy] {
            var handoff=PoseHandoff()
            let run=handoff.sample(PetPose(routine:action,phase:0.44,time:2),start:0,animated:true)
            let transition=handoff.sample(PetPose(routine:next,time:2.01),start:2.01,animated:true)
            precondition(handoff.isSettling)
            samePose(Motion(run),Motion(transition))
            let part=handoff.sample(PetPose(routine:next,phase:0.08,time:2.09),start:2.01,animated:true)
            if next != nil {
                let stop=handoff.sample(PetPose(time:2.105),start:2.105,animated:true)
                samePose(Motion(part),Motion(stop))
            }
            let idle=handoff.sample(PetPose(time:2.475),start:2.105,animated:true)
            precondition(!handoff.isSettling && idle.leaving == nil)
            samePose(Motion(idle),Motion(PetPose(time:2.475)))
        }
    }
    print("PASS",Routine.gallery.count,"actions × stop, restart and switch, including a second interruption and full recovery")
    var pairs=0
    for action in Routine.gallery {
        for next in Routine.gallery {
            var handoff=PoseHandoff()
            let origin=handoff.sample(PetPose(routine:action,phase:0.49,time:3),start:0,animated:true)
            let first=handoff.sample(PetPose(routine:next,time:3.01),start:3.01,animated:true)
            samePose(Motion(origin),Motion(first))
            let mixed=handoff.sample(PetPose(routine:next,phase:0.08/next.duration,time:3.09),start:3.01,animated:true)
            let stop=handoff.sample(PetPose(time:3.10),start:3.10,animated:true)
            samePose(Motion(mixed),Motion(stop))
            let lowering=handoff.sample(PetPose(time:3.15),start:3.10,animated:true)
            let restart=handoff.sample(PetPose(routine:next,time:3.16),start:3.16,animated:true)
            samePose(Motion(lowering),Motion(restart))
            let final=handoff.sample(PetPose(routine:next,phase:0.37/next.duration,time:3.53),start:3.16,animated:true)
            precondition(!handoff.isSettling && final.leaving == nil && final.fadingEffects.isEmpty)
            pairs+=1
        }
    }
    print("PASS",pairs,"ordered transitions, each with a stop and restart during recovery")
    for action:Routine in [.ask,.busy,.upset,.land] {
        var handoff=PoseHandoff()
        let a=handoff.sample(PetPose(routine:action,phase:0.4,time:1),start:0,animated:true)
        let b=handoff.sample(PetPose(routine:.taste,time:1.01),start:1.01,animated:true)
        samePose(Motion(a),Motion(b))
    }
    // Objectives in drawing space. Include live breathing and nonzero gaze
    // so these do not just prove alignment in the neutral pose.
    for i in 0...600 {
        let t=Double(i)/600
        func daily(_ a:Routine)->Motion {
            Motion(PetPose(routine:a,phase:t,time:1.2+t*a.duration,glance:.init(x:cos(t*4),y:sin(t*9))))
        }
        if (0.40...0.54).contains(t) {
            let m=daily(.taste)
            precondition(length(m.candyCenter,CGPoint(x:570,y:534).applying(m.skull))<0.001)
        }
        if (0.48...0.66).contains(t) {
            let m=daily(.butterfly)
            let perch=Butterfly.position(phase:t,candy:m.candyCenter)
            precondition(length(perch,CGPoint(x:m.candyCenter.x,y:m.candyCenter.y-65))<0.001)
            precondition(m.look.x>0.9)
        }
        let m=daily(.tiptoe)
        for (f,top,ball) in [(m.left,CGPoint(x:402,y:1232),CGPoint(x:430,y:1443)),
                             (m.right,CGPoint(x:635,y:1236),CGPoint(x:578,y:1444))] {
            let axis=CGAffineTransform(translationX:top.x+f.travel,y:top.y-f.lift)
                    .rotated(by:f.toe).translatedBy(x:-top.x,y:-top.y)
            precondition(length(ball.applying(axis),ball)<0.001)
            if (0.31...0.68).contains(t) {precondition(abs(f.toe)>0.155 && m.hipsY < -23)}
        }
        if (0.445...0.555).contains(t) {
            let s=daily(.sneeze)
            precondition(s.lids==1 && s.cover==1 && s.leftArm < -1.76)
        }
    }
    for action:Routine in [.butterfly,.sneeze,.cheer,.pat,.stars,.music,.shy,.sleepy] {
        var h=PoseHandoff()
        _=h.sample(PetPose(routine:action,phase:0.5,time:2),start:0,animated:true)
        var opacity=1.0
        for i in 0...23 {
            let p=h.sample(PetPose(time:2.01+Double(i)/60),start:2.01,animated:true)
            let weight=p.fadingEffects.first?.opacity ?? 0
            precondition(weight<=opacity && opacity-weight<0.16)
            if i==0 {precondition(weight==1)}
            opacity=weight
        }
        precondition(opacity==0 && !h.isSettling)
    }
    print("PASS candy-to-lip contact, toe support, raised sleeve, butterfly landing and eight effect fades")
    checkRunningFeet()
    let viewport=CGRect(x:0,y:0,width:244,height:342)
    for action:Routine in [.sweet,.sleepy,.run,.runLeft,.hop,.cheer] {
        for step in 0...40 {
            autoreleasepool {
                let pose=PetPose(routine:action,phase:Double(step)/40,time:1.9)
                let lollipop=Motion(pose).candyCenter
                let p=CGPoint(x:(lollipop.x-502)*0.2+122,y:(lollipop.y-630)*0.2+171)
                let frame=Illustration.shared.frame(pose:pose,size:viewport.size,scale:2)!
                precondition(Illustration.hit(frame,at:p,in:viewport))
                precondition(!Illustration.hit(frame,at:.zero,in:viewport))
                let sampled=NSBitmapImageRep(cgImage:frame).colorAt(x:Int(p.x*2),y:Int(p.y*2))!.usingColorSpace(.deviceRGB)!
                precondition(sampled.greenComponent>sampled.redComponent && sampled.blueComponent>sampled.redComponent)
            }
        }
    }
    print("PASS projected candy centre tracks 246 actual cyan pixels across 6 motions; transparent corner passes through")
    let released=PetPose(breathing:false)
    let standing=NSBitmapImageRep(cgImage:Illustration.shared.frame(pose:released,size:viewport.size,scale:2)!)
    for edge in PeekEdge.allCases {
        let last=Illustration.shared.frame(pose:released,size:viewport.size,scale:2,exitingEdge:edge,reveal:1)!
        precondition(pixels(NSBitmapImageRep(cgImage:last),0) == pixels(standing,0))
    }
    print("PASS full reveal matches upright standing pixels on all four edges with breathing held still")
    let start=ProcessInfo.processInfo.systemUptime
    for index in 0..<180 {
        autoreleasepool {
            let pose=PetPose(routine:index<60 ? nil:index<120 ? .run:.music,phase:Double(index%60)/60,time:Double(index)/60,glance:.init(x:0.3,y:0.5))
            let image=Illustration.shared.frame(pose:pose,size:.init(width:206,height:289),scale:2)!
            precondition(image.width==412 && image.height==578)
            if index==20 {
                let rep=NSBitmapImageRep(cgImage:image)
                try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"Preview/pet.png"))
            }
        }
    }
    let ms=(ProcessInfo.processInfo.systemUptime-start)*1000/180
    print("PASS 180 offscreen frames at 412 × 578; mean time per frame (ms)",String(format:"%.2f",ms))
  }
}
