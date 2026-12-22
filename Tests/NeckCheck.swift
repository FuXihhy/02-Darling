// Register the actual frame to the jaw. A correct mathematical neck pivot
// can still leave the hair or the background showing through the collar.
import AppKit

@main @MainActor struct NeckCheck {
    private struct Sample {
        let transform:CGAffineTransform
        let image:CGImage

        @MainActor init(_ p:PetPose) {
            let m=Motion(p)
            transform=BedScene.head(m,p.time).concatenating(.init(translationX:108,y:225))
            image=Illustration.shared.frame(pose:p,size:.init(width:1220,height:1710),scale:1)!
        }

        // Each ray must cross actual ink at the jaw, the peach shadow of
        // the neck, the upper seam and the grey-white fabric, in that order.
        // Count only neighbouring rays so a stray highlight cannot pass.
        func collar()->(width:Int,depth:Int) {
            let data=image.dataProvider!.data!
            return withExtendedLifetime(data) {
                let bytes=CFDataGetBytePtr(data)!
                var width=0,run=0,depths=[Int]()
                for x in stride(from:472,through:516,by:2) {
                    let dx=Double(x-500)
                    // Lower contour on B-anime.png. Locate the outline again
                    // in the frame, allowing for resampling of the tilted head.
                    let y0=Int((580.3+0.246*dx-0.002*dx*dx).rounded())
                    func first(_ ys:ClosedRange<Int>,_ match:(Int,Int,Int)->Bool)->Int? {
                        ys.first { y in
                            let pt=CGPoint(x:x,y:y).applying(transform)
                            let b=bytes+Int(pt.y)*image.bytesPerRow+4*Int(pt.x)
                            return b[3]>225 && match(Int(b[2]),Int(b[1]),Int(b[0]))
                        }
                    }
                    func ink(_ r:Int,_ g:Int,_ b:Int)->Bool {r<105 && g<82 && b<98}
                    func skin(_ r:Int,_ g:Int,_ b:Int)->Bool {abs(r-239)+abs(g-175)+abs(b-147)<46}
                    func shirt(_ r:Int,_ g:Int,_ b:Int)->Bool {g>143 && b>145 && abs(r-g)<42 && abs(g-b)<32}
                    guard let jaw=first(y0-5...y0+4,ink),
                          let neck=first(jaw+3...y0+9,skin),
                          let seam=first(neck+3...y0+24,ink),
                          first(seam+3...seam+15,shirt) != nil else {
                        run=0
                        continue
                    }
                    depths.append(seam-jaw)
                    run+=1
                    width=max(width,run)
                }
                return (width,depths.isEmpty ? 0:depths.sorted()[depths.count/2])
            }
        }
    }

    static func sleep(_ t:Double)->PetPose {
        PetPose(routine:.sleepy,phase:t/Nap.duration,time:t,inBed:true)
    }

    // Use the production easing for both a deliberate wake and an abrupt
    // interruption. No pointer displacement here, to isolate the neck.
    static func interrupt(_ action:Routine?,at t:Double)->[PetPose] {
        var handoff=PoseHandoff()
        let old=handoff.sample(sleep(t-1/60),start:0,animated:true)
        let duration=action.flatMap {$0.isWake ? $0.duration:nil} ?? 0.25
        return [old]+(0...Int((duration*60).rounded())).map { i in
            let dt=Double(i)/60
            let input=PetPose(routine:action,phase:dt/(action?.duration ?? 1),time:t+dt,
                              carriedAsleep:action == .lifted,inBed:action?.isWake == true)
            return handoff.sample(input,start:t,animated:true)
        }
    }

    // Each cell shows the shoulder as rendered above a stabilized close-up.
    private static func review(_ rows:[(String,[PetPose])],to file:URL) throws {
        let w=170,h=180,label=90
        let ctx=CGContext(data:nil,width:label+w*6,height:h*rows.count,bitsPerComponent:8,bytesPerRow:0,
                          space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray:1,alpha:1))
        ctx.fill(CGRect(x:0,y:0,width:ctx.width,height:ctx.height))
        ctx.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        defer {NSGraphicsContext.restoreGraphicsState()}
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:false)
        for (i,row) in rows.enumerated() {
            let y=h*(rows.count-1-i)
            (row.0 as NSString).draw(at:CGPoint(x:12,y:y+h/2-8),withAttributes:[
                .font:NSFont.systemFont(ofSize:13,weight:.semibold),.foregroundColor:NSColor(srgbRed:0.51,green:0.14,blue:0.25,alpha:1)])
            for (j,p) in row.1.enumerated() {
                autoreleasepool {
                    let x=label+w*j,s=Sample(p)
                    let c=CGPoint(x:510,y:548).applying(s.transform)
                    let k=hypot(s.transform.a,s.transform.b)
                    let crop=CGRect(x:c.x-326*k,y:c.y-180*k,width:652*k,height:360*k)
                    ctx.draw(s.image.cropping(to:crop)!,in:CGRect(x:x+1,y:y+87,width:w-2,height:92))
                    ctx.saveGState()
                    ctx.clip(to:CGRect(x:x+1,y:y+1,width:w-2,height:85))
                    ctx.translateBy(x:CGFloat(x-425),y:CGFloat(y+641))
                    ctx.scaleBy(x:1,y:-1)
                    ctx.concatenate(s.transform.inverted())
                    ctx.translateBy(x:0,y:1710);ctx.scaleBy(x:1,y:-1)
                    ctx.draw(s.image,in:CGRect(x:0,y:0,width:1220,height:1710))
                    ctx.restoreGState()
                }
            }
        }
        try NSBitmapImageRep(cgImage:ctx.makeImage()!).representation(using:.png,properties:[:])!.write(to:file)
    }

    static func main() throws {
        let out=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/neck",isDirectory:true)
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let entry=(0...Int((Nap.entry*60).rounded())).map {sleep(Double($0)/60)}
        let rise=(0...Int((Nap.rise*60).rounded())).map {sleep(Nap.wakingAt+Double($0)/60)}
        let scenarios=[("侧躺",entry+[3,4,5,6.5,27].map(sleep)),("自然醒",rise),
                       ("提前叫醒",interrupt(.wake,at:5)),("起床气",interrupt(.grumpyWake,at:5)),
                       ("中途停止",interrupt(nil,at:1.92)),("拎起",interrupt(.lifted,at:5))]
        var rows=[(String,[PetPose])](),failures=0
        for (label,poses) in scenarios {
            let result=poses.map {p in autoreleasepool {Sample(p).collar()}}
            let broken=poses.indices.filter {result[$0].width<8 || !(8...26).contains(result[$0].depth)}
            let jump=zip(result,result.dropFirst()).map {abs($0.depth-$1.depth)}.max() ?? 0
            let first=broken.first.map {String(format:" first break %.3f s",poses[$0].time)} ?? ""
            print(label,"\(broken.count)/\(poses.count) broken, min adjacent rays \(result.map(\.width).min()!), max seam step \(jump) px\(first)")
            if !broken.isEmpty || jump>6 {failures+=1}
            if poses.last?.routine==nil || poses.last?.routine == .lifted {
                // Handoffs last only eleven refresh intervals. Show distinct
                // ticks, including the recovered pose, even on a partial stop.
                rows.append((label,[0,3,5,7,9,12].map {poses[$0]}))
            } else {
                let targets=[0.62,0.76,0.81,0.856,0.92,1.0]
                let order=Motion(poses[0]).bed<0.5 ? targets:Array(targets.reversed())
                let amounts=poses.map {Motion($0).bed}
                let chosen=order.map {v in amounts.indices.min {abs(amounts[$0]-v)<abs(amounts[$1]-v)}!}
                rows.append((label,chosen.map {poses[$0]}))
            }
        }
        try review(rows,to:out.appendingPathComponent("neck.png"))
        if failures>0 {exit(1)}
        print("PASS rendered jaw, skin, collar seam and fabric remain joined through sleep, wake and interruption")
    }
}
