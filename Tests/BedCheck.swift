// Exercise the controller, handoff and rendered frame without opening a pet window.
import AppKit

@main @MainActor struct BedCheck {
    static var errors=Set<String>()
    static func expect(_ ok:Bool,_ issue:String) {
        if !ok {errors.insert(issue)}
    }

    static func selection(_ defaults:UserDefaults) {
        // Force all three equiprobable outcomes. A second tap while asleep
        // must extend this nap without consuming the next draw.
        let outcomes=[0,2,1,2,0,1]
        var draws=0
        let pet=PetControls(defaults,chooseBed:{
            defer {draws+=1}
            return outcomes[draws%outcomes.count]
        })
        var beds=0
        for (i,outcome) in outcomes.enumerated() {
            let t=Double(i*60)
            pet.play(.sleepy,at:t)
            if pet.inBed {beds+=1}
            expect(draws==i+1 && pet.inBed==(outcome<2),"Wrong selection on nap \(i+1)")
            let renew=PetPose(routine:.sleepy,phase:12/Nap.duration,time:t+12,inBed:pet.inBed)
            expect(Motion(renew).bed==(outcome<2 ? 1:0),"Selection did not reach motion")
            pet.play(.sleepy,at:t+12)
            expect(draws==i+1 && pet.inBed==(outcome<2),"Repeated tap rerolled the nap")
            expect(pet.sleeping(at:t+Nap.wakingAt+1),"Nap not extended")
            pet.tick(t+12+Nap.duration)
            expect(pet.now==nil && !pet.inBed,"Sleep state leaked into idle")
        }
        expect(draws==outcomes.count && beds==4,"Expected four side naps from two complete sets of outcomes")
        print("Selection",beds,"side naps in",draws,"draws, six taps to extend")
        // A diagnostic with the default generator supplements the deterministic
        // branch checks above. Avoid a flaky sample-percentage assertion.
        if CommandLine.arguments.contains("--random") {
            let live=PetControls(defaults)
            var selected=0
            for i in 0..<3000 {
                let t=Double(i)*60
                live.play(.sleepy,at:t)
                if live.inBed {selected+=1}
                live.tick(t+Nap.duration+0.5)
            }
            print("Default generator",selected,"side naps in 3000 trials")
            expect(selected>0 && selected<3000,"Default generator only produced one variant")
        }
    }

    enum Scenario:String,CaseIterable {
        case natural="自然醒", wake="提前叫醒", grumpy="起床气", drag="拎起与落地"
    }

    static func timeline(_ kind:Scenario,_ defaults:UserDefaults,
                         grip:CGPoint = .init(x:410,y:740),step:Double=6)->[PetPose] {
        let pet=PetControls(defaults,chooseGrumpy:{kind == .grumpy},chooseBed:{0})
        pet.play(.sleepy,at:0)
        var handoff=PoseHandoff(), swing=CarrySwing()
        var frames=[PetPose](), previous=0.0, maxStep=0.0, asleep=0
        let natural=kind == .natural, drag=kind == .drag
        let end=natural ? Nap.duration+0.1:9.0
        for i in 0...Int((end*60).rounded()) {
            let t=Double(i)/60
            if i==300 && !natural {
                pet.play(drag ? .lifted:.pat,at:t)
                if drag {swing=CarrySwing(grip:grip,point:.zero,height:242,at:t)}
                else {expect(pet.now == (kind == .grumpy ? .grumpyWake:.wake),"Missing \(kind.rawValue) reaction")}
            }
            if drag && (301..<324).contains(i) {swing.move(to:.init(x:step*Double(i-300),y:0),at:t)}
            if drag && i==324 {swing.release(at:t);pet.play(.land,at:t)}
            pet.tick(t)
            let action=pet.now
            let phase=min(1,max(0,(t-pet.start)/(action?.duration ?? 1)))
            var pose=PetPose(routine:action,phase:phase,time:t,carriedAsleep:pet.carriedAsleep,inBed:pet.inBed)
            if drag {pose.carry=swing.sample(at:t)}
            pose=handoff.sample(pose,start:pet.start,animated:true)
            let m=Motion(pose)
            frames.append(pose)
            expect((0...1).contains(m.bed),"Invalid bed blend")
            if t<Nap.entry {
                expect(m.bed+0.00001>=previous,"Reversed motion during entry")
            } else if pet.sleeping(at:t) {
                expect(m.bed>0.99999 && m.lids==1 && m.otherLid==1 && m.lip==1,"Resting pose lost")
                asleep+=1
            } else {
                expect(m.bed<=previous+0.00001,"Returned to bed while waking")
            }
            if !natural && i==300 {expect(m.bed>0.99999,"Snap on interruption")}
            if action?.isWake == true && !drag {expect(pet.inBed,"Lost sleep variant during wake")}
            if drag && (action == .lifted || action == .land) {
                expect(pose.carriedAsleep && m.lids==1 && m.otherLid==1,"Opened eyes during carry")
                if t>=5.25 {expect(m.bed<0.00001,"Still in bed after pickup")}
            }
            maxStep=max(maxStep,abs(m.bed-previous));previous=m.bed
        }
        if natural {expect(abs(Double(asleep)/60-Nap.rest)<0.02 && Nap.rest>=30,"Unexpected sleep duration")}
        let expected:Routine?=natural || drag ? nil:.pat
        expect(previous<0.00001 && !pet.inBed && pet.now==expected,"Incomplete recovery for \(kind.rawValue)")
        expect(maxStep<(drag ? 0.15:0.06),"Jump in bed motion for \(kind.rawValue)")
        if step==6 {
            print(kind.rawValue,String(format:"%d motion samples, %d at rest, largest bed step %.4f",frames.count,asleep,maxStep))
        }
        return frames
    }

    static func render(_ pose:PetPose,_ height:Double,_ scale:Double)->CGImage {
        let s=height/1435
        return Illustration.shared.frame(pose:pose,size:.init(width:1220*s,height:1710*s),scale:scale)!
    }

    // Check the borders even for translucent blanket corners. Use the alpha
    // centroid to detect a rendered jump independent of the scalar pose track.
    static func inspect(_ image:CGImage,body:Bool,context:String)->CGPoint {
        let data=image.dataProvider!.data!, w=image.width,h=image.height
        return withExtendedLifetime(data) {
            let pixels=CFDataGetBytePtr(data)!
            func alpha(_ x:Int,_ y:Int)->Int {Int(pixels[y*image.bytesPerRow+x*4+3])}
            let clipped=(0..<w).contains{alpha($0,0)>24 || alpha($0,h-1)>24}
                || (0..<h).contains{alpha(0,$0)>24 || alpha(w-1,$0)>24}
            if clipped {expect(false,"Clipped \(context)")}
            guard body else {return .zero}
            var mass=0,cx=0,cy=0
            for y in stride(from:0,to:h,by:2) {
                for x in stride(from:0,to:w,by:2) {
                    let a=alpha(x,y)
                    mass+=a;cx+=x*a;cy+=y*a
                }
            }
            expect(mass>w*h*2,"Missing body during \(context)")
            return CGPoint(x:Double(cx)/Double(max(1,mass)*h),y:Double(cy)/Double(max(1,mass)*h))
        }
    }

    static func checkFrames(_ kind:Scenario,_ frames:[PetPose]) {
        var last:CGPoint?, start=CGPoint.zero, greatest=0.0, count=0
        let natural=kind == .natural
        for (i,p) in frames.enumerated() {
            if natural && p.time>Nap.entry && p.time<Nap.wakingAt && i%15 != 0 {continue}
            if !natural && i<299 {continue}
            autoreleasepool {
                let c=inspect(render(p,242,1),body:true,context:"\(kind.rawValue) \(i) at 242×1")
                if let prev=last {greatest=max(greatest,hypot(c.x-prev.x,c.y-prev.y))}
                if i==0 {start=c}
                if natural && i==240 {expect(c.y-start.y>0.10,"No visible change from standing to lying")}
                last=c;count+=1
                // Sample the small, default and maximum height at both scales.
                if i%10==0 || i==frames.count-1 || (kind == .drag && (300...316).contains(i)) {
                    for h in [120.0,242,520] {
                        for scale in [1.0,2] where h != 242 || scale != 1 {
                            _=inspect(render(p,h,scale),body:false,context:"\(kind.rawValue) \(i) at \(Int(h))×\(Int(scale))")
                            count+=1
                        }
                    }
                }
            }
        }
        expect(greatest<(kind == .drag ? 0.105:0.05),"Visible jump in \(kind.rawValue)")
        print(kind.rawValue,String(format:"%d renders, max centroid step %.3f of panel height",count,greatest))
    }

    // Fast pickup can start on the face, pillow, quilt, bed feet or window.
    // Its pivot may be far beyond the silhouette of the standing drawing.
    static func pickups(_ defaults:UserDefaults) {
        let grips=[CGPoint(x:225,y:985),.init(x:48,y:1050),.init(x:553,y:1108),
                   .init(x:916,y:1240),.init(x:690,y:540),.init(x:980,y:1430),
                   .init(x:25,y:1430),.init(x:-55,y:902),.init(x:1063,y:1220)]
        var count=0
        for grip in grips {
            for step in [-38.0,38.0] {
                let frames=timeline(.drag,defaults,grip:grip,step:step)
                for i in 300...346 {
                    autoreleasepool {
                        let p=frames[i]
                        let pin=grip.applying(p.carry.transform)
                        expect(hypot(pin.x-grip.x,pin.y-grip.y)<0.00001,"Lost drag pivot")
                        let h=i%2==0 ? 120.0:242.0
                        let scale=i%2==0 ? 1.0:2.0
                        _=inspect(render(p,h,scale),body:false,context:"pickup \(grip), step \(step), frame \(i-300)")
                        count+=1
                    }
                }
            }
        }
        print(count,"fast pickup and landing renders at",grips.count,"grips in both directions")
    }

    static func review(_ rows:[(String,[PetPose])],_ url:URL) throws {
        let w=156,h=218,margin=95
        let ctx=CGContext(data:nil,width:w*7+margin,height:h*rows.count,bitsPerComponent:8,bytesPerRow:0,
                          space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray:1,alpha:1));ctx.fill(CGRect(x:0,y:0,width:ctx.width,height:ctx.height))
        ctx.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        defer {NSGraphicsContext.restoreGraphicsState()}
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:false)
        for (i,row) in rows.enumerated() {
            let y=h*(rows.count-i-1)
            (row.0 as NSString).draw(at:CGPoint(x:13,y:y+h/2-8),withAttributes:[
                .font:NSFont.systemFont(ofSize:13,weight:.semibold),.foregroundColor:NSColor(srgbRed:0.51,green:0.14,blue:0.25,alpha:1)])
            for (j,pose) in row.1.enumerated() {
                let tile=CGRect(x:margin+j*w,y:y,width:w,height:h)
                ctx.setFillColor(CGColor(srgbRed:1,green:0.965,blue:0.95,alpha:1));ctx.fill(tile.insetBy(dx:1,dy:1))
                ctx.draw(render(pose,365,1),in:tile)
            }
        }
        let data=NSBitmapImageRep(cgImage:ctx.makeImage()!).representation(using:.png,properties:[:])!
        try data.write(to:url)
    }

    static func main() throws {
        let out=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/bed",isDirectory:true)
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let domain="local.darling.bedcheck."+UUID().uuidString
        let defaults=UserDefaults(suiteName:domain)!
        defer {defaults.removePersistentDomain(forName:domain)}
        selection(defaults)
        var rows=[(String,[PetPose])]()
        for kind in Scenario.allCases {
            let frames=timeline(kind,defaults)
            checkFrames(kind,frames)
            func strip(_ ts:[Double])->[PetPose] {ts.map {frames[Int(($0*60).rounded())]}}
            if kind == .natural {
                rows.append(("准备入睡",strip([0,0.5,0.95,1.3,1.65,2.1,2.6])))
                rows.append((kind.rawValue,strip([34,34.4,34.8,35.2,35.6,36.3,37.4])))
            } else if kind == .drag {
                rows.append((kind.rawValue,strip([5,5.05,5.1,5.15,5.4,6.5,8.7])))
            } else {
                rows.append((kind.rawValue,strip([5,5.25,5.55,5.95,6.45,7.05,7.95])))
            }
        }
        pickups(defaults)
        try review(rows,out.appendingPathComponent("bed.png"))
        for message in errors.sorted().prefix(10) {print(message)}
        if !errors.isEmpty {defaults.removePersistentDomain(forName:domain);exit(1)}
        print("PASS per-nap selection, extension, natural wake, both early wakes, carry and recovery")
    }
}
