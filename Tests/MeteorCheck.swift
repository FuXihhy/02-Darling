// Offline 60 Hz pass. Supply a directory for the light and dark review sheets.
import AppKit

@main struct MeteorCheck {
    @MainActor static func main() throws {
        func pose(_ t:Double)->PetPose {PetPose(routine:.stars,phase:t,time:t*Routine.stars.duration)}
        @MainActor func frame(_ t:Double,_ w:Double)->CGImage {
            Illustration.shared.frame(pose:pose(t),size:.init(width:w,height:w*1710/1220),scale:1)!
        }

        // Each pass must be visible in the actual composite, above the crown.
        // The alpha-weighted centroid includes the tail, so it trails the gaze.
        for times in [[0.153,0.247,0.320,0.396,0.47],[0.632,0.696,0.738,0.80,0.855]] {
            let xs=times.map { t -> Double in
                let image=frame(t,610),data=image.dataProvider!.data!
                defer {withExtendedLifetime(data){}}
                let base=CFDataGetBytePtr(data)!
                var sum=0,weight=0
                for y in 0..<100 {
                    let row=base+y*image.bytesPerRow
                    for x in 0..<image.width {
                        let a=Int(row[4*x+3])
                        weight+=a
                        sum+=x*a
                    }
                }
                precondition(weight>1000,"No visible meteor above the crown at phase \(t)")
                return Double(sum)/Double(weight)
            }
            let gaze=times.map{Motion(pose($0)).look.x}
            for i in 1..<xs.count {
                precondition((xs[i]-xs[i-1])*(gaze[i]-gaze[i-1])>0,
                             "Meteor moved against gaze at phase \(times[i])")
            }
            precondition(abs(xs.last!-xs.first!)>210)
            print("PASS sweep tracks gaze, upper sky alpha centroid",xs.map{Int($0)})
        }

        let steps=Int(round(Routine.stars.duration*60))
        for pixels in [102.0,205.0,410.0,884.0] {
            var edges=0
            for f in 0...steps {
                autoreleasepool {
                    let im=frame(Double(f)/Double(steps),pixels)
                    let data=im.dataProvider!.data!
                    withExtendedLifetime(data) {
                        let raw=CFDataGetBytePtr(data)!
                        let bottom=(im.height-1)*im.bytesPerRow
                        for x in 0..<im.width {
                            if raw[4*x+3]>31 || raw[bottom+4*x+3]>31 {edges+=1}
                        }
                        for y in 0..<im.height {
                            let row=raw+y*im.bytesPerRow
                            if row[3]>31 || row[im.width*4-1]>31 {edges+=1}
                        }
                    }
                }
            }
            precondition(edges==0,"Shooting star clipped at \(Int(pixels)) px")
            print("PASS \(steps+1) frames at width \(Int(pixels)) px, no perimeter contacts")
        }

        guard let dir=CommandLine.arguments.dropFirst().first else {return}
        let output=URL(fileURLWithPath:dir,isDirectory:true)
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let times=[0.124,0.217,0.30,0.376,0.455,0.516,0.619,0.689,0.741,0.788,0.843,0.899]
        for light in [true,false] {
            let w=3*488,h=4*340
            let g=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                            space:CGColorSpace(name:CGColorSpace.sRGB)!,
                            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            g.setFillColor(light ? CGColor(srgbRed:1,green:0.976,blue:0.969,alpha:1):CGColor(srgbRed:0.11,green:0.1,blue:0.19,alpha:1))
            g.fill(CGRect(x:0,y:0,width:w,height:h))
            g.interpolationQuality = .high
            for (i,t) in times.enumerated() {
                let face=frame(t,1220).cropping(to:.init(x:0,y:0,width:1220,height:850))!
                let x=i%3*488,y=h-(i/3+1)*340
                g.draw(face,in:CGRect(x:x,y:y,width:488,height:340))
            }
            let png=NSBitmapImageRep(cgImage:g.makeImage()!).representation(using:.png,properties:[:])!
            try png.write(to:output.appendingPathComponent(light ? "day.png":"night.png"))
        }
    }
}
