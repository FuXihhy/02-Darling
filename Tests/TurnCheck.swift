// Compile with Illustration, Performance, Gestures, Motion* and Rig*.
// Report the visible pose rather than the requested direction in Motion.look.
import AppKit

private struct Marks {
    var nose=0.0, mouth=0.0, leftIris=0.0, rightIris=0.0, horns=0.0
}

@main @MainActor struct TurnCheck {
    static func run(_ action:Routine,_ time:Double)->PetPose {
        PetPose(routine:action,phase:time/action.duration,time:time,breathing:false)
    }
    static func render(_ pose:PetPose)->CGImage {
        Illustration.shared.frame(pose:pose,size:.init(width:1220,height:1710),scale:1)!
    }
    // Stabilize against the collar and undo the whole skull's roll. Scan
    // only the region of each landmark that stays clear of hair and candy.
    private static func landmarks(_ pose:PetPose)->Marks {
        let transform=Motion(pose).skull
        let image=render(pose)
        let data=image.dataProvider!.data!
        return withExtendedLifetime(data) {
            let bytes=CFDataGetBytePtr(data)!
            func center(_ xs:Range<Int>,_ ys:Range<Int>,_ match:(Int,Int,Int)->Bool)->Double {
                var n=0,sum=0
                for y in ys {
                    for x in xs {
                        let q=CGPoint(x:x,y:y).applying(transform)
                        let p=bytes+Int(q.y+225)*image.bytesPerRow+Int(q.x+108)*4
                        if p[3]>230 && match(Int(p[2]),Int(p[1]),Int(p[0])) {
                            n+=1;sum+=x
                        }
                    }
                }
                return n==0 ? .nan : Double(sum)/Double(n)
            }
            func turquoise(_ r:Int,_ g:Int,_ b:Int)->Bool {g>r+55 && b>r+50}
            let l=center(272..<508,356..<464,turquoise), r=center(508..<744,356..<464,turquoise)
            let nose=center(409..<607,473..<494) { $0<120 && $1<107 && $2<116 }
            let mouth=center(426..<590,510..<556) { $0>130 && $0-$1>55 && $2<166 }
            // Each horn changes apparent area as it turns away. Track each
            // independently so a disappearing horn cannot pass this test.
            func red(_ r:Int,_ g:Int,_ b:Int)->Bool {r>155 && g<62 && b<83}
            let horns=(center(178..<508,45..<201,red)+center(508..<838,45..<201,red))/2
            return Marks(nose:nose,mouth:mouth,leftIris:l,rightIris:r,horns:horns)
        }
    }

    private static func interruption(_ next:Routine?)->[PetPose] {
        var handoff=PoseHandoff()
        let prior=handoff.sample(run(.runLeft,2),start:0,animated:true)
        let begin=prior.time+1/60
        return [prior]+(0...18).map { i in
            let t=Double(i)/60
            let input=PetPose(routine:next,phase:t/(next?.duration ?? 1),time:begin+t,breathing:false)
            return handoff.sample(input,start:begin,animated:true)
        }
    }

    // Keep the real head tilt in this contact sheet. Only recenter the crop.
    private static func review(_ rows:[[PetPose]],at url:URL) throws {
        let count=8,w=190,h=168
        let ctx=CGContext(data:nil,width:w*count,height:h*rows.count,bitsPerComponent:8,bytesPerRow:0,
                          space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed:1,green:0.97,blue:0.96,alpha:1))
        ctx.fill(CGRect(x:0,y:0,width:ctx.width,height:ctx.height))
        ctx.interpolationQuality = .high
        for (row,poses) in rows.enumerated() {
            for col in 0..<count {
                autoreleasepool {
                    let pose=poses[(poses.count-1)*col/(count-1)]
                    let c=CGPoint(x:508,y:321).applying(Motion(pose).skull)
                    let rect=CGRect(x:Int(c.x)+108-w*2,y:Int(c.y)+225-h*2,width:w*4,height:h*4)
                    let image=render(pose).cropping(to:rect)!
                    ctx.draw(image,in:CGRect(x:w*col,y:h*(rows.count-row-1),width:w,height:h))
                }
            }
        }
        let data=NSBitmapImageRep(cgImage:ctx.makeImage()!).representation(using:.png,properties:[:])!
        try data.write(to:url)
    }

    static func main() throws {
        let output=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/turn",isDirectory:true)
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        var errors=[String](), rows=[[PetPose]]()
        // A reversed look vector on the unturned face used to pass signed
        // joint checks. Require the actual iris locations on each eye as well.
        for action in [Routine.runLeft,.run] {
            let steady=(0...10).map {run(action,0.93+0.25*Double($0))}
            let samples=steady.map {p in autoreleasepool {landmarks(p)}}
            let matches=samples.filter {m in
                if action == .runLeft {
                    return m.nose<440 && m.mouth<490 && m.horns<440 &&
                        (328...348).contains(m.leftIris) && (540...561).contains(m.rightIris)
                }
                return m.nose>576 && m.mouth>526 && m.horns>576 &&
                    (455...476).contains(m.leftIris) && (668...688).contains(m.rightIris)
            }
            let m=samples[0]
            print(action.rawValue,String(format:"%d/%d aligned frames, x nose %.1f mouth %.1f horns %.1f irises %.1f, %.1f",
                matches.count,samples.count,m.nose,m.mouth,m.horns,m.leftIris,m.rightIris))
            if matches.count != samples.count {errors.append("\(action.rawValue) face or gaze opposes the stride")}
            rows.append((0...36).map {run(action,Double($0)/60)})
            rows.append((0...48).map {run(action,action.duration-Double(48-$0)/60)})
        }
        rows.append(interruption(nil))
        rows.append(interruption(.run))
        let names=["left start","left finish","right start","right finish","left → idle","left → right"]
        for (i,poses) in rows.enumerated() {
            let samples=poses.map {p in autoreleasepool {landmarks(p)}}
            let start=samples.first!, end=samples.last!
            let distance=end.nose-start.nose
            let turn=i==0 ? -1.0 : (i==2 || i==3 ? 0.0 : 1.0)
            let interrupt=i>=4
            var jumps=[Double](repeating:0,count:3), backward=0.0
            for (a,b) in zip(samples,samples.dropFirst()) {
                let dx=b.nose-a.nose
                backward=max(backward,-dx*turn)
                let changes=[dx,b.mouth-a.mouth,b.horns-a.horns]
                for j in jumps.indices {jumps[j]=max(jumps[j],abs(changes[j]))}
            }
            print(names[i],String(format:"%d frames, nose %.1f → %.1f, max steps (nose, mouth, horns) %.1f, %.1f, %.1f",
                samples.count,start.nose,end.nose,jumps[0],jumps[1],jumps[2]))
            if samples.contains(where:{!$0.nose.isFinite || !$0.mouth.isFinite || !$0.horns.isFinite}) ||
               abs(distance-173*turn)>24 || backward>5 ||
               jumps[0]>(interrupt ? 36:21) || jumps[1]>(interrupt ? 22:14) || jumps[2]>(interrupt ? 42:26) {
                errors.append("\(names[i]) incomplete or discontinuous turn")
            }
            if interrupt && abs(samples[0].nose-samples[1].nose)>2 {errors.append("Jump on interruption")}
        }
        try review([rows[0],rows[1],rows[4],rows[5]],at:output.appendingPathComponent("turn.png"))
        if !errors.isEmpty {print(errors.joined(separator:"\n"));exit(1)}
        print("PASS 22 steady poses and 60 Hz rendered starts, finishes, stop and direction change")
    }
}
