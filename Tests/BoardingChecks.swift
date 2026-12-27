import AppKit

@MainActor func checkBoarding() {
    // Compare real pixels on either side of the instant the pilot passes
    // behind the near door. Geometry alone won't detect a clipped lock of hair.
    func bitmap(_ scene:FlightScene,at time:Double)->CGContext {
        let width=800,height=500
        let g=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x:0,y:CGFloat(height))
        g.scaleBy(x:CGFloat(width)/scene.area.width,y:-CGFloat(height)/scene.area.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:g,flipped:true)
        scene.draw(g,at:time)
        NSGraphicsContext.restoreGraphicsState()
        return g
    }
    let region=CGRect(x:0,y:0,width:1216,height:760)
    var seams=0, maxChanged=0, samples=0, maxShift=0.0, maxSlip=0.0
    for edge: PeekEdge? in [nil,.left,.top,.right,.bottom] {
        for height:Double in [120,242,520] {
            for anchor:Double in [0,0.5,1] {
                let s=height/1435
                var rect=CGRect(x:(region.width-1220*s)*anchor,y:(region.height-1710*s)*anchor,width:1220*s,height:1710*s)
                if let edge {
                    rect=edge.frame(center:CGPoint(x:anchor*region.width,y:region.height*anchor),height:height,in:region)
                    rect.origin.y=region.maxY-rect.maxY
                }
                for inbound in [false,true] {
                    let pose=PetPose(routine:nil,time:1.55,edge:edge)
                    let scene=FlightScene(area:region,home:rect,pose:pose,inbound:inbound)
                    let when=FlightScene.seam+scene.reveal
                    let changed=autoreleasepool {
                        let a=bitmap(scene,at:when-0.0000001)
                        let b=bitmap(scene,at:when+0.0000001)
                        let first=a.data!.assumingMemoryBound(to:UInt8.self)
                        let second=b.data!.assumingMemoryBound(to:UInt8.self)
                        var count=0
                        for y in 0..<a.height {
                            let row = y * a.bytesPerRow
                            // Identical rows contribute exactly zero, including
                            // in unoptimized AppKit integration builds.
                            if memcmp(first + row,second + row,a.bytesPerRow) == 0 {continue}
                            for i in stride(from:row,to:row+a.bytesPerRow,by:4) {
                                if (0..<4).contains(where:{abs(Int(first[i+$0])-Int(second[i+$0]))>36}) {count+=1}
                            }
                        }
                        return count
                    }
                    maxChanged=max(changed,maxChanged)
                    if changed>8 {print("Check boarding",edge?.rawValue ?? "full",height,anchor,inbound,changed)}
                    seams+=1
                    var prior:CGPoint?
                    for i in 0...146 {
                        let f=scene.frame(scene.reveal+Double(i)/60)
                        let neck=Motion.collar.applying(f.motion.trunk).applying(f.pilot)
                        let jaw=Motion.collar.applying(f.motion.skull).applying(f.pilot)
                        let eye=FlightScene.eye.applying(f.pilot)
                        precondition(hypot(neck.x-jaw.x,neck.y-jaw.y)<1e-7)
                        if f.t<0.56 {
                            for foot in [f.motion.left,f.motion.right] {
                                precondition(foot.lift==0 && foot.travel==0)
                            }
                        }
                        if f.t>1.28 {
                            let seat=CGPoint.zero.applying(f.hull)
                            maxSlip=max(maxSlip,hypot(eye.x-seat.x,eye.y-seat.y))
                        }
                        if let prior, f.t<1.4 {
                            maxShift=max(maxShift,hypot(eye.x-prior.x,eye.y-prior.y)/height)
                        }
                        prior=eye
                        samples+=1
                    }
                }
            }
        }
    }
    print("Flight samples",samples,"seams",seams,"max changed pixels",maxChanged,
          "seated slip",maxSlip,"boarding shift per frame / height",maxShift)
    precondition(maxSlip<0.000001 && maxChanged<12 && maxShift<0.10)
    print("PASS contact, seam pixels, planted feet, seat and neck registration on departure and return")
}
