// Offline coverage for both entry points. Supply an output directory for the review sheet.
import AppKit

@main struct HeadsetCheck {
    @MainActor static func main() throws {
        var failures=0
        func check(_ condition:Bool,_ message:String) {
            print(condition ? "PASS":"FAIL",message)
            if !condition {failures+=1}
        }
        func smooth(_ weights:[Double],limit:Double,sign:Double=0)->Bool {
            zip(weights,weights.dropFirst()).allSatisfy { a,b in
                (0...1).contains(b) && (b-a)*sign >= -1e-8 && abs(b-a)<limit
            }
        }
        func gallery(_ phase:Double)->PetPose {
            PetPose(routine:.music,phase:phase,time:phase*Routine.music.duration,breathing:false)
        }
        let n=Int(round(Routine.music.duration*60))
        let cycle=(0...n).map { Motion(gallery(Double($0)/Double(n))).earphones }
        check(cycle.first==0 && cycle[n/2]==1 && cycle.last==0 &&
              smooth(Array(cycle.prefix(n/2+1)),limit:0.055,sign:1) &&
              smooth(Array(cycle.suffix(n/2+1)),limit:0.055,sign:-1),"gallery fade, \(n+1) samples")
        var handoff=PoseHandoff()
        let prior=handoff.sample(gallery(0.4),start:0,animated:true)
        let stop=(0...18).map { i in
            let pose=PetPose(routine:.pat,phase:Double(i)/60/Routine.pat.duration,
                             time:prior.time+Double(i+1)/60,breathing:false)
            return Motion(handoff.sample(pose,start:prior.time+1/60,animated:true)).earphones
        }
        check(stop[0]==1 && stop.last==0 && smooth(stop,limit:0.16,sign:-1),"interrupt music with a head pat")

        // No player, timer or window. Simulate the Bool delivered by the audio store,
        // through the same handoff as the desktop and the dashboard.
        func playback(_ frames:Int,hz:Double=60,_ active:(Int)->Bool)->[PetPose] {
            var screen=PoseHandoff()
            return (0...frames).map { i in
                let pose=PetPose(time:12+Double(i)/hz,breathing:false,headset:active(i))
                return screen.sample(pose,start:0,animated:true)
            }
        }
        let levels=playback(148){(10..<82).contains($0)}.map{Motion($0).earphones}
        let up=Array(levels[9...81]),down=Array(levels[81...])
        check(up[0]==0 && (0.3...0.7).contains(up[26]) && up.last==1 &&
              smooth(up,limit:0.045,sign:1),"audio on, 0.85 s fade")
        check(down[0]==1 && (0.3...0.7).contains(down[20]) && down.last==0 &&
              smooth(down,limit:0.055,sign:-1),"audio off, 0.65 s fade")
        let rapid=playback(164){(2..<26).contains($0) || (38..<66).contains($0) || (68..<94).contains($0)}
            .map {Motion($0).earphones}
        check(rapid[25]>rapid[37] && rapid[65]>rapid[37] && rapid.last==0 &&
              smooth(rapid,limit:0.07),"reverse partial fades without jumping")

        // Same pose, breathing disabled, head in B coordinates. Render actual
        // intermediate frames, not a synthetic blend of the endpoint pictures.
        let poses=playback(610,hz:600){$0>=10}
        let amounts=poses.map{Motion($0).earphones}
        let indices=[9]+[0.25,0.5,0.75].map { target in
            (10...609).min {abs(amounts[$0]-target)<abs(amounts[$1]-target)}!
        }+[610]
        @MainActor func frame(_ p:PetPose)->CGImage {
            Illustration.shared.frame(pose:p,size:.init(width:1220,height:1710),scale:1)!
        }
        let frames=indices.map{frame(poses[$0])}
        let data=frames.map{$0.dataProvider!.data!}
        defer {withExtendedLifetime(data){}}
        let bytes=data.map{CFDataGetBytePtr($0)!}
        let stride=frames[0].bytesPerRow
        // A small tolerance avoids counting rounding in a transparent group.
        func changes(_ xr:ClosedRange<Int>,_ yr:ClosedRange<Int>,_ index:Int=4)->(Int,Int) {
            var changed=0,total=0
            for y in yr {for x in xr {
                let i=(225+y)*stride+4*(108+x)
                var delta=0
                for k in 0...3 {delta+=abs(Int(bytes[index][i+k])-Int(bytes[0][i+k]))}
                if delta>12 {changed+=1}
                total+=delta
            }}
            return (changed,total)
        }
        let regions:[(String,[(ClosedRange<Int>,ClosedRange<Int>)])]=[
            ("horns",[(455...465,75...110),(436...455,104...129),(748...772,149...171),(779...787,134...146)]),
            ("headband",[(409...426,133...147),(489...530,106...131),(551...591,105...131),
                          (626...653,117...138),(703...721,150...164)]),
            ("front locks",[(333...359,382...435),(348...369,453...490),(760...778,394...464)])]
        for (name,boxes) in regions {
            let count=boxes.reduce(0){$0+changes($1.0,$1.1).0}
            check(count==0,"\(name) in front, \(count) covered pixels")
        }
        for (name,x,y) in [("near",275,440),("far",806,445)] {
            let stats=frames.indices.map{changes((x-19)...(x+19),(y-24)...(y+24),$0)}
            check(stats[4].0>500,"\(name) earcup, \(stats[4].0) changed pixels")
            let intensities=stats.map{Double($0.1)/Double(max(1,stats[4].1))}
            check(indices.indices.allSatisfy{abs(intensities[$0]-Double($0)/4)<0.075},
                  "\(name) earcup stays seated, measured opacity \(intensities.map{Int(($0*100).rounded())})%")
        }

        // Test registration throughout the fade. A sliding band could land
        // correctly at full opacity while crossing the horns on the way in.
        var maxError=0.0
        for stage in 1...3 {
            let weight=amounts[indices[stage]]
            for y in -40...560 {
                let start=(225+y)*stride+4*(108+120)
                for i in start..<(start+780*4) {
                    let expected=Double(bytes[0][i])*(1-weight)+Double(bytes[4][i])*weight
                    maxError=max(maxError,abs(Double(bytes[stage][i])-expected))
                }
            }
        }
        check(maxError<5,"registration through all three intermediate frames, peak channel error \(maxError)")

        if let directory=CommandLine.arguments.dropFirst().first {
            let destination=URL(fileURLWithPath:directory,isDirectory:true)
            try FileManager.default.createDirectory(at:destination,withIntermediateDirectories:true)
            let w=1188,h=706
            let g=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                            space:CGColorSpace(name:CGColorSpace.sRGB)!,
                            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            g.setFillColor(CGColor(srgbRed:1,green:0.975,blue:0.965,alpha:1))
            g.fill(CGRect(x:0,y:0,width:w,height:h))
            g.interpolationQuality = .high
            let song=frame(gallery(0.4))
            for (i,picture) in (frames+[song]).enumerated() {
                let face=picture.cropping(to:.init(x:184,y:174,width:860,height:708))!
                let x=i%3*396,y=h-(i/3+1)*353
                g.draw(face,in:CGRect(x:x,y:y+27,width:396,height:326))
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current=NSGraphicsContext(cgContext:g,flipped:false)
                let caption=i<5 ? "\(Int((amounts[indices[i]]*100).rounded()))%":"♫   2.64 s"
                let style:[NSAttributedString.Key:Any]=[.font:NSFont.monospacedDigitSystemFont(ofSize:15,weight:.semibold),
                    .foregroundColor:NSColor(srgbRed:0.48,green:0.22,blue:0.27,alpha:1)]
                let label=caption as NSString
                label.draw(at:.init(x:Double(x+198)-label.size(withAttributes:style).width/2,y:Double(y+6)),withAttributes:style)
                NSGraphicsContext.restoreGraphicsState()
            }
            for (name,image) in [("headset",g.makeImage()!),("music",song)] {
                let png=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
                try png.write(to:destination.appendingPathComponent(name+".png"))
            }
        }
        if failures>0 {exit(1)}
    }
}
