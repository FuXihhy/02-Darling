// Compile with Illustration, Performance, Gestures, Motion* and Rig*.
// Optional argument chooses the directory for the visual review strips.
import AppKit
@main struct ExpressionCheck {
    @MainActor static func main() throws {
        let directory=CommandLine.arguments.dropFirst().first ?? "build/expression"
        let output=URL(fileURLWithPath:directory,isDirectory:true)
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        func pose(_ action:Routine,_ phase:Double)->PetPose { PetPose(routine:action,phase:phase) }
        func nap(_ t:Double)->PetPose {pose(.sleepy,t/Routine.sleepy.duration)}
        // Quantify the iris that actually made it into the BGRA frame.
        // Restrict the sample to the eyes, away from the candy and hairband.
        @MainActor func turquoise(_ pose:PetPose,height:Int)->Int {
            let size=CGSize(width:Int(round(Double(height)*1220/1710)),height:height)
            let image=Illustration.shared.frame(pose:pose,size:size,scale:1)!
            let data=image.dataProvider!.data!
            return withExtendedLifetime(data) {
                let bytes=CFDataGetBytePtr(data)!
                var count=0
                for y in (height*485/1710)..<(height*745/1710) {
                    let row=bytes+y*image.bytesPerRow
                    for x in (height*434/1710)..<(height*862/1710) {
                        let r=Int(row[4*x+2]), g=Int(row[4*x+1]), b=Int(row[4*x])
                        if g>r+55 && b>r+50 {count+=1}
                    }
                }
                return count
            }
        }
        for h in [120,242,484,1710] {
            let open=turquoise(PetPose(),height:h)
            precondition(open>0)
            for pose in [PetPose(blink:1),nap(4),nap(28),pose(.wake,0.415),pose(.pat,0.5)] {
                let m=Motion(pose)
                precondition(m.lids==1 && m.otherLid==1)
                let remaining=turquoise(pose,height:h)
                precondition(remaining==0,"\(remaining) iris pixels left at height \(h)")
            }
        }
        // Inspect the rendered lashes in source coordinates, undoing the
        // head tilt before comparing them to the nose on the B artwork.
        for side in [-1.0,1.0] {
            func rub(_ t:Double)->PetPose {
                PetPose(routine:.pat,phase:t,breathing:false,patSide:side)
            }
            let start=Motion(rub(0.10)), end=Motion(rub(0.77))
            precondition(start.look.x*side>0.5 && start.look.y < -0.55 && start.lids==0)
            precondition(end.look.x*side>0.5 && end.lids<0.4 && end.cheeks>0.4)
            for t in [0.30,0.38,0.45,0.54] {
                let pose=rub(t), m=Motion(pose)
                precondition(m.headTilt*side>0.065 && m.lids==1 && m.otherLid==1 && m.lip>0.89)
                let image=Illustration.shared.frame(pose:pose,size:.init(width:1220,height:1710),scale:1)!
                let data=image.dataProvider!.data!
                withExtendedLifetime(data) {
                    let bytes=CFDataGetBytePtr(data)!
                    func dark(_ x:Int,_ y:Int)->Bool {
                        let c=CGPoint(x:x,y:y).applying(m.skull)
                        let pixel=bytes+Int(c.y+225)*image.bytesPerRow+Int(c.x+108)*4
                        return pixel[2]<83 && pixel[1]<70 && pixel[0]<85
                    }
                    func top(_ x:Int,from y:Int)->Int {
                        (y...490).first{dark(x,$0)} ?? 0
                    }
                    let nose=top(595,from:470)
                    let a=top(451,from:366), b=top(673,from:400)
                    precondition((478...485).contains(nose))
                    precondition((68...84).contains(nose-a) && (41...55).contains(nose-b),
                                 "smile jumped away from nose at phase \(t)")
                    precondition((427...445).contains(top(520,from:410)))
                    precondition((445...463).contains(top(625,from:410)))
                }
            }
        }
        print("PASS pat gaze, nuzzle and reopening on both sides, 8 rendered eye-to-nose and inner corner checks")
        let sweep=(0...30).map {turquoise(PetPose(blink:Double($0)/30),height:484)}
        print("Blink coverage",sweep)
        precondition(zip(sweep,sweep.dropFirst()).allSatisfy { $1 <= $0+max(2,sweep[0]/50) })
        print("PASS 20 fully closed samples at 4 sizes, 31 blink samples")
        let samples=[PetPose(),nap(1.16),nap(4),pose(.wake,0.415),pose(.grumpyWake,0.73),pose(.upset,0.5),pose(.pout,0.45),pose(.pat,0.5),pose(.wink,0.4)]
        @MainActor func sheet(_ file:String,_ poses:[PetPose],_ cols:Int,_ sourceHeight:Int,_ width:Int,_ height:Int,_ x:Int,_ y:Int) throws {
            let w=cols*width, h=((poses.count+cols-1)/cols)*height
            let dst=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            dst.setFillColor(CGColor(gray:0.96,alpha:1));dst.fill(CGRect(x:0,y:0,width:w,height:h))
            for (index,pose) in poses.enumerated() {
                let size=CGSize(width:Int(round(Double(sourceHeight)*1220/1710)),height:sourceHeight)
                let image=Illustration.shared.frame(pose:pose,size:size,scale:1)!
                let face=image.cropping(to:CGRect(x:x,y:y,width:width,height:height))!
                dst.draw(face,in:CGRect(x:index%cols*width,y:h-(index/cols+1)*height,width:face.width,height:face.height))
            }
            let data=NSBitmapImageRep(cgImage:dst.makeImage()!).representation(using:.png,properties:[:])!
            try data.write(to:output.appendingPathComponent(file+".png"))
        }
        let rub=[0.0,0.11,0.19,0.28,0.43,0.55,0.65,0.72,0.81,0.92].map{pose(.pat,$0)}
        try sheet("pat",rub,5,1368,432,318,268,350)
        try sheet("pat-edges",PeekEdge.allCases.flatMap { edge in [0.11,0.35,0.55,0.75].map { t in
            var q=pose(.pat,t);q.edge=edge;return q
        } },4,326,232,326,0,0)
        try sheet("neutral", [PetPose()],1,3420,1000,500,800,955)
        try sheet("summary",samples,3,1710,506,390,391,441)
        try sheet("stage",[0.19,0.5,0.8,1.16,1.5,1.8,2.1,3].map(nap)+[0.16,0.28,0.4,0.58,0.67,0.78,0.86,0.93].map{pose(.grumpyWake,$0)},4,1026,330,240,218,262)
        try sheet("blink",[0.0,0.02,0.1,0.25,0.45,0.62,0.82,1.0].map{PetPose(blink:$0)},2,1710,506,215,391,500)
        for h in [120,242] {try sheet("size-\(h)",samples,9,h,Int(Double(h)*1220/1710),h,0,0)}
        try sheet("edge",PeekEdge.allCases.flatMap { edge in samples[1..<5].map {p in var q=p;q.edge=edge;return q} },4,326,232,326,0,0)
    }
}
