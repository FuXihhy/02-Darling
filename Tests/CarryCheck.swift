import AppKit

@MainActor @main struct CarryCheck {
    static func clearBorder(_ frame:CGImage)->Bool {
        let data=frame.dataProvider!.data!, w=frame.width,h=frame.height
        return withExtendedLifetime(data) {
            let b=CFDataGetBytePtr(data)!
            func solid(_ x:Int,_ y:Int)->Bool { b[y*frame.bytesPerRow+4*x+3] > 24 }
            return !(0..<w).contains{solid($0,0) || solid($0,h-1)}
                && !(0..<h).contains{solid(0,$0) || solid(w-1,$0)}
        }
    }
    static func main() throws {
        _=NSApplication.shared
        let centre=CGPoint(x:502,y:220)
        func response(_ fps:Int,_ direction:Double,_ grip:CGPoint,_ height:Double)->Double {
            var swing=CarrySwing(grip:grip,point:.zero,height:height,at:0)
            for n in 1...(fps/5) {
                let t=Double(n)/Double(fps)
                swing.move(to:CGPoint(x:direction*t*height*2.5,y:0),at:t)
            }
            let pose=swing.sample(at:0.215)
            let moved=grip.applying(pose.transform)
            precondition(hypot(moved.x-grip.x,moved.y-grip.y)<1e-8)
            let mass=CGPoint(x:502,y:750).applying(pose.transform)
            precondition((mass.x-502)*direction < -10,"incorrect lag \(grip) \(pose)")
            let edge=EdgePlacement.upright(.left,frame:CGRect(x:100,y:100,width:206,height:289))
            let a=edge.screen(grip), b=pose.applying(to:edge).screen(grip)
            precondition(hypot(a.x-b.x,a.y-b.y)<1e-8)
            let stopped=swing.sample(at:0.50)
            precondition(pose.angle*stopped.angle<0,"no rebound")
            precondition(abs(swing.sample(at:1.9).angle)<0.001)
            return pose.angle
        }
        let rates=[30,60,120]
        for grip in [centre,CGPoint(x:369,y:636),CGPoint(x:604,y:1240)] {
            for h in [120.0,242.0,520.0] {
                let angles=rates.map{response($0,1,grip,h)}
                precondition(angles.max()!-angles.min()!<0.022)
                for fps in rates {_=response(fps,-1,grip,h)}
            }
        }
        print("PASS carry grip fixed, mass lags then rebounds at 30/60/120 Hz × 3 heights × 3 grips × 2 directions")
        let grips=[centre,CGPoint(x:180,y:403),CGPoint(x:773,y:226),CGPoint(x:742,y:581),
                   CGPoint(x:387,y:768),CGPoint(x:152,y:940),CGPoint(x:589,y:1328)]
        var checks=0
        for grip in grips {
            for sign in [-1.0,1.0] {
                var swing=CarrySwing(grip:grip,point:.zero,height:242,at:0)
                for j in 1...30 {
                    let t=Double(j)/60
                    if j<=16 {swing.move(to:CGPoint(x:Double(j)*sign*48,y:0),at:t)}
                    if j==17 {swing.release(at:t)}
                    let value=swing.sample(at:t)
                    let landing=j>=17
                    let action:Routine=landing ? .land:.lifted
                    let pose=PetPose(routine:action,phase:(landing ? t-17.0/60:t)/action.duration,time:t,breathing:false,carry:value)
                    for size in [120.0,242.0,520.0] {
                        let s=size/1435
                        autoreleasepool {
                            let frame=Illustration.shared.frame(pose:pose,size:.init(width:1220*s,height:1710*s),scale:j%2==0 ? 2:1)!
                            precondition(clearBorder(frame),"clipped \(grip), \(sign), \(j) \(size) \(value.angle)")
                        }
                        checks += 1
                    }
                }
                precondition(swing.sample(at:0.65).angle==0 && !swing.active)
            }
        }
        print("PASS \(checks) unclipped lift/release frames at 120/242/520 points, including hair and boot grips")
        let width=1220,height=404
        let g=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.setFillColor(CGColor(gray:1,alpha:1)); g.fill(CGRect(x:0,y:0,width:width,height:height))
        var swing=CarrySwing(grip:centre,point:.zero,height:242,at:0)
        for n in 0...80 {
            let t=Double(n)/60
            let x=Double(min(n,12))*(-10)+Double(max(0,min(23,n-22)))*10
            swing.move(to:CGPoint(x:x,y:0),at:t)
            if n==46 {swing.release(at:t)}
            guard let i=[0,13,26,44,65].firstIndex(of:n) else {continue}
            let release=n>=46
            let action:Routine=release ? .land:.lifted
            let angle=swing.sample(at:t)
            let pose=PetPose(routine:action,phase:(release ? t-46.0/60:t)/action.duration,time:t,breathing:false,carry:angle)
            let tile=CGRect(x:i*244,y:0,width:244,height:404)
            let image=Illustration.shared.frame(pose:pose,size:tile.size,scale:2)!
            g.setFillColor(CGColor(red:1,green:0.955,blue:0.94,alpha:1)); g.fill(tile.insetBy(dx:2,dy:2))
            g.draw(image,in:tile)
            if !release {
                let s=tile.width/1220
                g.setFillColor(CGColor(red:0,green:0.59,blue:0.54,alpha:1))
                g.fillEllipse(in:CGRect(x:tile.midX-4,y:tile.midY-(centre.y-630)*s-4,width:8,height:8))
            }
        }
        try NSBitmapImageRep(cgImage:g.makeImage()!).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"Preview/carry.png"))
    }
}
