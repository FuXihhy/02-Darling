import AppKit

// The renderer uses premultiplied BGRA in an sRGB bitmap. Keep the provider alive
// for as long as we read the pixels, and skip any row padding when comparing.
private struct Raster {
    let image: CGImage
    let data: CFData
    var width: Int { image.width }
    var height: Int { image.height }
    var stride: Int { image.bytesPerRow }
    init(_ image: CGImage) {
        self.image = image
        precondition(image.bitsPerPixel == 32 && image.alphaInfo == .premultipliedFirst &&
                     image.bitmapInfo.contains(.byteOrder32Little))
        self.data = image.dataProvider!.data!
    }
}

private struct Sample {
    var coverage = 0
    var border = 0
    var crown: Int?
    var gripX: Double?
    var gripY: Double?
    var hairline = 0
    var isolated = 0
    var bottomL = 0
    var bottomR = 0
    var candyX: Double?
    var candyY: Double?
    var center = CGPoint.zero
    var delta = 0.0
    var t = 0.0
}

private func difference(_ a: Raster, _ b: Raster) -> Double {
    precondition(a.width == b.width && a.height == b.height)
    let pa = CFDataGetBytePtr(a.data)!, pb = CFDataGetBytePtr(b.data)!
    var total = 0, norm = 0
    for y in 0..<a.height {
        let row = pa + y * a.stride, prev = pb + y * b.stride
        for x in 0..<a.width {
            let j = x * 4
            let alpha = Int(row[j+3]), old = Int(prev[j+3])
            if alpha == 0 && old == 0 { continue }
            // Max-channel change divided by union alpha, as a percentage.
            let db = abs(Int(row[j]) - Int(prev[j]))
            let dg = abs(Int(row[j+1]) - Int(prev[j+1]))
            let dr = abs(Int(row[j+2]) - Int(prev[j+2]))
            total += max(max(db,dg), max(dr,abs(alpha-old)))
            norm += max(alpha,old)
        }
    }
    return 100 * Double(total) / Double(max(1,norm))
}

private func inspect(_ frame: Raster, previous: Raster?, at t: Double) -> Sample {
    let w = frame.width, h = frame.height, s = frame.stride
    let p = CFDataGetBytePtr(frame.data)!
    var sample = Sample()
    sample.t = t
    if let previous { sample.delta = difference(frame,previous) }
    var cx = 0, cy = 0
    var candy = 0, candyX = 0, candyY = 0
    var lowerContour = [Int](repeating: 0, count: w)
    let central = (w*40/100)..<(w*67/100)
    for y in 0..<h {
        let row = p + y*s
        let body = y >= h*30/100 && y < h*63/100
        let lower = y > h*79/100
        let prop = y > h*36/100 && y < h*64/100
        var rowCount = 0, crownPixels = 0
        for x in 0..<w {
            let k = 4*x, a = row[k+3]
            if body && central.contains(x) && a < 230 {
                // A translucent pixel between two opaque neighbours in an
                // otherwise solid region is worth a closer look at the join.
                if (row[k-5] > 244 && row[k+11] > 244) ||
                   (row[k+3-s*2] > 244 && row[k+3+s*2] > 244) { sample.hairline += 1 }
            }
            guard a >= 32 else { continue }
            if x == 0 || y == 0 || x == w-1 || y == h-1 { sample.border += 1 }
            if x > 0 && y > 0 && x < w-1 && y < h-1 && a >= 80 &&
                row[k-1] < 16 && row[k+7] < 16 && row[k+3-s] < 16 && row[k+3+s] < 16 &&
                row[k-1-s] < 16 && row[k+7-s] < 16 && row[k-1+s] < 16 && row[k+7+s] < 16 {
                sample.isolated += 1
            }
            guard a >= 128 else { continue }
            rowCount += 1
            if sample.crown == nil && central.contains(x) { crownPixels += 1 }
            cx += x
            if lower && x >= w/4 && x < w*4/5 { lowerContour[x] = y }
            if prop && x > w/2 && x < w*9/10 && row[k+1] > 148 && row[k] > 135 && row[k+2] < 52 {
                candyX += x
                candyY += y
                candy += 1
            }
        }
        if crownPixels >= 8 { sample.crown = y }
        sample.coverage += rowCount
        cy += rowCount*y
    }
    // Track the combined boot outline as it travels. A fixed screen midpoint
    // counts the same planted foot twice when the stride closes beneath the hips.
    if let lo = lowerContour.firstIndex(where: { $0 > 0 }),
       let hi = lowerContour.lastIndex(where: { $0 > 0 }), hi-lo >= 10 {
        let flank = (hi-lo)*4/10
        sample.bottomL = lowerContour[lo...(lo+flank)].max()!
        sample.bottomR = lowerContour[(hi-flank)...hi].max()!
    }
    if candy >= 10 {
        sample.candyX = Double(candyX)/Double(candy)
        sample.candyY = Double(candyY)/Double(candy)
        // Diagnostic only. Look for warm light pixels just below the cyan prop,
        // well away from the jaw. Hair, sleeve and background are cooler.
        var hits=0, sx=0, sy=0
        let propX=candyX/candy, propY=candyY/candy
        let bottom = min(h,propY+35)
        for y in min(bottom,max(h*48/100,propY+3))..<bottom {
            let row=p+y*s
            let end = min(w,propX+28)
            for x in min(end,max(w*58/100,propX-22))..<end {
                let k=4*x
                let r=Int(row[k+2]), g=Int(row[k+1]), b=Int(row[k])
                if r > 210 && g-b > 9 && g-b < 40 && r-g > 12 && r-g < 72 {
                    hits += 1
                    sx += x
                    sy += y
                }
            }
        }
        if hits >= 20 {
            sample.gripX=Double(sx)/Double(hits)
            sample.gripY=Double(sy)/Double(hits)
        }
    }
    if sample.coverage > 0 {
        sample.center = CGPoint(x:Double(cx)/Double(sample.coverage), y:Double(cy)/Double(sample.coverage))
    }
    return sample
}

private func number(_ value:Double) -> String { String(format:"%.4f",value) }
private func span(_ values:[Double]) -> Double { (values.max() ?? 0) - (values.min() ?? 0) }

// A contact sheet of actual frames. The background and labels live only on the
// sheet. All measurements use the unmodified transparent frame.
@MainActor
private func sheet(_ frames:[(CGImage, Double)], _ name:String, _ rect:CGRect?, _ url:URL, labels:[String] = []) throws {
    let columns = 6, rows = (frames.count+columns-1)/columns
    let tileW = rect == nil ? 229 : 265, tileH = rect == nil ? 312 : 247
    let W = columns * tileW, H = rows * tileH + 46
    let pixels = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:W,pixelsHigh:H,bitsPerSample:8,
        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let context=NSGraphicsContext(bitmapImageRep:pixels)!
    let g=context.cgContext
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    g.translateBy(x:0,y:CGFloat(H))
    g.scaleBy(x:1,y:-1)
    NSGraphicsContext.current=NSGraphicsContext(cgContext:g,flipped:true)
    g.setFillColor(CGColor(gray:1,alpha:1))
    g.fill(CGRect(x:0,y:0,width:W,height:H))
    let heading: [NSAttributedString.Key:Any] = [.font:NSFont.boldSystemFont(ofSize:18),.foregroundColor:NSColor.black]
    (name as NSString).draw(at:CGPoint(x:16,y:11),withAttributes:heading)
    for (index,(raw,sec)) in frames.enumerated() {
        let x = index % columns * tileW, y = index / columns * tileH + 46
        let dark = (index/columns)%2 != 0
        let tile = CGRect(x:x+2,y:y+2,width:tileW-4,height:tileH-4)
        g.setFillColor(dark ? CGColor(gray:0.19,alpha:1) : CGColor(gray:0.957,alpha:1))
        g.fill(tile)
        let im = rect.flatMap { raw.cropping(to:$0) } ?? raw
        let scale = min((tile.width-6)/Double(im.width),(tile.height-26)/Double(im.height))
        let width = scale*Double(im.width), height = scale*Double(im.height)
        g.saveGState()
        g.translateBy(x:tile.midX-width/2,y:tile.midY-11+height/2)
        g.scaleBy(x:1,y:-1)
        g.interpolationQuality = .high
        g.draw(im,in:CGRect(x:0,y:0,width:width,height:height))
        g.restoreGState()
        let stamp = labels.isEmpty ? String(format:"%02d    %.3f s",index+1,sec) as NSString :
            (labels[index/columns]+"     "+String(format:"%.3f s",sec)) as NSString
        let style:[NSAttributedString.Key:Any] = [
            .font:NSFont.monospacedDigitSystemFont(ofSize:13,weight:.semibold),
            .foregroundColor:dark ? NSColor.white : NSColor.darkGray]
        stamp.draw(at:CGPoint(x:tile.minX+12,y:tile.maxY-22),withAttributes:style)
    }
    try pixels.representation(using:.png,properties:[:])!.write(to:url)
}

@main
struct MotionQA {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let args = CommandLine.arguments
        let out = URL(fileURLWithPath:args[1],isDirectory:true)
        let quick = args.contains("--metrics")
        let strict = args.contains("--strict")
        let width=244, height=342
        let size=CGSize(width:width,height:height)
        let offset=1.25
        var csv = "action,seconds,maxChannelDeltaPct,visiblePixels,borderPixels,possibleSeamPixels,isolatedPixels,leftBottomY,rightBottomY,candyX,candyY,centerX,centerY,gripX,gripY,crownY\n"
        var failures = [String](), totalFrames=0
        func render(_ action:Routine?, _ t:Double, scale:Double=1) -> Raster {
            var pose = PetPose()
            pose.routine = action
            pose.phase = action.map { min(t/$0.duration,1) } ?? 0
            pose.time = offset+t
            pose.breathing = true
            guard let image = Illustration.shared.frame(pose:pose,size:size,scale:scale),
                image.width == Int(Double(width)*scale), image.height == Int(Double(height)*scale) else {
                fatalError("Missing renderer output at \(t) for \(String(describing:action))")
            }
            return Raster(image)
        }
        print("Offline renderer at 60 Hz, endpoint included. \(width) × \(height) px, natural breath, fixed gaze, no automatic blink.")
        print("Delta values are max-channel differences as % of union alpha. Begin/end use the same-time idle frame.")
        print("action\tframes\tborderFrames\tbegin%\tend%\tp95%\tmax%\tpeakTime(s)\tstill(s)\tcentroidStep(px)\tseamMax(px)\tspecksMax(px)")
        let idle=render(nil,0)
        for action in Routine.gallery {
            let count = Int(ceil(action.duration*60))
            var previous: Raster?
            var samples = [Sample]()
            var firstDiff=0.0, lastDiff=0.0, longest=0.0, still=0.0, maxStep=0.0
            for index in 0...count {
                let t = min(Double(index)/60,action.duration)
                let frame = autoreleasepool { render(action,t) }
                let s = inspect(frame,previous:previous,at:t)
                if s.coverage < width*height/16 { failures.append("\(action.rawValue) near-empty frame at \(number(t))") }
                if index == 0 { firstDiff=difference(frame,idle) }
                if index == count { lastDiff=difference(frame,render(nil,t)) }
                if let prev = samples.last {
                    still = s.delta == 0 ? still+(t-prev.t) : 0
                    longest=max(longest,still)
                    maxStep=max(maxStep,hypot(s.center.x-prev.center.x,s.center.y-prev.center.y))
                }
                var row: [String] = [action.rawValue,number(t),number(s.delta),String(s.coverage),String(s.border),
                           String(s.hairline),String(s.isolated),String(s.bottomL),String(s.bottomR)]
                row += [s.candyX.map(number) ?? "",s.candyY.map(number) ?? "",number(s.center.x),number(s.center.y)]
                row += [s.gripX.map(number) ?? "",s.gripY.map(number) ?? "",s.crown.map { String($0) } ?? ""]
                csv += row.joined(separator:",")+"\n"
                previous = frame
                samples.append(s)
            }
            totalFrames += samples.count
            let changes = samples.dropFirst().sorted { $0.delta < $1.delta }
            let p95 = changes[Int(Double(changes.count-1)*0.95)].delta
            let peak = changes.last!
            let touches = samples.filter { $0.border > 0 }.count
            let seams = samples.map(\.hairline).max()!
            let dots = samples.map(\.isolated).max()!
            print([action.rawValue,String(samples.count),String(touches),number(firstDiff),number(lastDiff),
                   number(p95),number(peak.delta),number(peak.t),number(longest),number(maxStep),
                   String(seams),String(dots)].joined(separator:"\t"))
            // Compare each step against its local neighbourhood. Fast intentional
            // movement should not be confused with a single-frame discontinuity.
            let spikes = samples.indices.dropFirst().filter { i in
                let lo=max(1,i-4), hi=min(count,i+4)
                let values=(lo...hi).filter { $0 != i }.map { samples[$0].delta }.sorted()
                guard !values.isEmpty else {return false}
                let median=(values[(values.count-1)/2]+values[values.count/2])*0.5
                return samples[i].delta > max(1.0,4.0*median)
            }
            if !spikes.isEmpty {
                let times=spikes.prefix(6).map { number(samples[$0].t) }.joined(separator:", ")
                print("  Inspect abrupt changes at \(times) s (above 1% and 4× local median).")
            }
            if touches > 0 { failures.append("\(action.rawValue) touched frame boundary") }
            if max(firstDiff,lastDiff) > 0.05 { failures.append("\(action.rawValue) endpoint mismatch above 0.05%") }
            if longest >= 0.35 { failures.append("\(action.rawValue) identical frame hold longer than 350 ms") }
            if action.isRun {
                let l = samples.filter { $0.bottomL - $0.bottomR > 5 }.count
                let r = samples.filter { $0.bottomR - $0.bottomL > 5 }.count
                let ground = max(samples[0].bottomL,samples[0].bottomR)
                let air = samples.filter { max($0.bottomL,$0.bottomR) < ground-1 }.count
                let deltas = samples.map { $0.bottomL - $0.bottomR }
                print("  Foot-height proxy: left lower \(l), right lower \(r) (>5 px), range \(deltas.min()!)…\(deltas.max()!) px; both raised >1 px in \(air) frames.")
                if min(l,r) == 0 { failures.append("run lacks distinct alternating foot height") }
            }
            if action == .sweet {
                let x = samples.compactMap(\.candyX), y = samples.compactMap(\.candyY)
                print("  Cyan centroid proxy: \(x.count)/\(samples.count) frames, span \(number(span(x))) × \(number(span(y))) px.")
            }
            if action == .sleepy {
                let crown = samples.compactMap(\.crown)
                let middle = samples.filter { $0.t > action.duration*0.25 && $0.t < action.duration*0.75 }.compactMap(\.crown)
                print("  Crown Y range: \(span(crown.map(Double.init))) px over full action, \(span(middle.map(Double.init))) px in central half.")
            }
            if action == .sweet {
                let x = samples.compactMap(\.gripX), y = samples.compactMap(\.gripY)
                print("  Grip colour proxy: \(x.count)/\(samples.count) frames, span \(number(span(x))) × \(number(span(y))) px.")
            }
            if !quick {
                let key = String(describing:action)
                var images = [(CGImage,Double)]()
                for i in 0..<18 {
                    let stages=[0.0,0.21,0.45,0.67,0.91,1.16,1.48,1.88,2.25,2.61,7.0,Nap.wakingAt,
                                Nap.wakingAt+0.53,Nap.wakingAt+0.84,Nap.wakingAt+1.54,Nap.wakingAt+2.26,Nap.wakingAt+2.93,Nap.duration]
                    let t=action == .sleepy ? stages[i] : Double(i)*action.duration/17
                    images.append((autoreleasepool { render(action,t,scale:2.5).image },t))
                }
                let title = action.rawValue+"    ·    "+String(format:"%.2f s",action.duration)
                try sheet(images,title,nil,out.appendingPathComponent(key+".png"))
                let crop:CGRect?
                switch action {
                case .run,.runLeft: crop=CGRect(x:128,y:502,width:385,height:353)
                case .sweet: crop=CGRect(x:281,y:261,width:280,height:279)
                case .sleepy: crop=CGRect(x:94,y:90,width:448,height:407)
                default: crop=nil
                }
                if let crop {
                    try sheet(images,title+"    ·    局部",crop,out.appendingPathComponent(key+"-detail.png"))
                }
            }
        }
        if !quick {
            // Use a consecutive section of the stride cycle in the centre row
            // instead of sampling only every second step by accident.
            let selected: [(Routine,[Double])] = [
                (.pout,[0.025,0.18,0.31,0.56,0.74,0.945]),
                (.runLeft,[0.295,0.321,0.354,0.37,0.40,0.428]),
                (.run,[0.295,0.321,0.354,0.37,0.40,0.428]),
                (.sleepy,[0.32,0.95,1.76,5.54,Nap.wakingAt+1.50,Nap.wakingAt+2.76].map { $0/Nap.duration })
            ]
            let frames = selected.flatMap { action, phases in
                phases.map { phase in
                    let t = phase*action.duration
                    return (autoreleasepool { render(action,t,scale:2.5).image }, t)
                }
            }
            if args.contains("--details") {
                // Selected full-resolution frames can reveal colour fringes,
                // opaque patches, or cut lines that alpha tests cannot detect.
                let details = out.appendingPathComponent("details",isDirectory:true)
                try FileManager.default.createDirectory(at:details,withIntermediateDirectories:true)
                let probes:[(Routine?,Double)] = [(nil,0),(.pout,0.32),(.pout,0.76),(.nod,0.29),(.sweet,0.26),(.sweet,0.41),(.runLeft,0.295),(.run,0.295),
                                                 (.run,0.37),(.sleepy,0.78),(.wake,0.46),(.grumpyWake,0.72),(.cheer,0.42),(.tilt,0.4)]
                for (action,phase) in probes {
                    try autoreleasepool {
                        let raw=render(action,phase*(action?.duration ?? 0),scale:5).image
                        let name=(action.map { String(describing:$0) } ?? "idle")+String(format:"-%.3f.png",phase)
                        let rect=CGRect(x:0,y:0,width:raw.width,height:raw.height)
                        let ctx=CGContext(data:nil,width:raw.width,height:raw.height,bitsPerComponent:8,
                            bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,
                            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                        ctx.setFillColor(CGColor(gray:0.25,alpha:1))
                        ctx.fill(rect)
                        ctx.draw(raw,in:rect)
                        let rep=NSBitmapImageRep(cgImage:ctx.makeImage()!)
                        try rep.representation(using:.png,properties:[:])!.write(to:details.appendingPathComponent(name))
                    }
                }
            }
            let stages:[(Routine,[Double])]=[
                (.sleepy,[0,0.50,0.86,1.16,1.61,2.6]),
                (.wake,[0.0,0.15,0.31,0.47,0.67,0.98].map{$0*Routine.wake.duration}),
                (.grumpyWake,[0.28,0.48,0.60,0.70,0.83,0.945].map{$0*Routine.grumpyWake.duration})
            ]
            let closeups=stages.flatMap { action,times in
                times.map { sec in (autoreleasepool { render(action,sec,scale:3).image },sec) }
            }
            try sheet(closeups,"打盹    /    入睡与叫醒反应",CGRect(x:54,y:109,width:606,height:650),
                      out.appendingPathComponent("wake-review.png"),labels:["入睡","睡醒了","起床气"])
            try sheet(frames,"动作图鉴    /    局部时段取样",nil,out.appendingPathComponent("review.png"),
                      labels:selected.map { $0.0.rawValue })
        }
        if args.contains("--sizes") {
            // In this extra pass sample the actual min/default/max desktop point
            // dimensions on standard and Retina displays. Check the outer alpha
            // perimeter. Do not assume that the rounded pixel sizes share a ratio.
            var extra = 0
            for points in [120.0,242.0,520.0] {
                for scale in [1.0,2.0] {
                    let bounds=CGSize(width:points*1220/1435,height:points*1710/1435)
                    var contacts=0, endpoint=0.0
                    for action in Routine.gallery {
                        var rest = PetPose()
                        rest.breathing=false
                        rest.headset=action == .music
                        rest.glance=CGPoint(x:-0.28,y:0.46)
                        let idle=Raster(Illustration.shared.frame(pose:rest,size:bounds,scale:scale)!)
                        for index in 0...12 {
                            autoreleasepool {
                                var pose = rest
                                pose.routine=action
                                pose.phase=Double(index)/12
                                pose.time=pose.phase*action.duration
                                let frame=Raster(Illustration.shared.frame(pose:pose,size:bounds,scale:scale)!)
                                let bytes=CFDataGetBytePtr(frame.data)!
                                let lastRow=(frame.height-1)*frame.stride
                                let lastColumn=4*(frame.width-1)
                                let across=(0..<frame.width).contains { x in
                                    bytes[4*x+3] >= 32 || bytes[lastRow+4*x+3] >= 32
                                }
                                let down=(0..<frame.height).contains { y in
                                    bytes[y*frame.stride+3] >= 32 || bytes[y*frame.stride+lastColumn+3] >= 32
                                }
                                if across || down {
                                    contacts += 1
                                    failures.append("\(action.rawValue) frame boundary at \(points) pt @\(Int(scale))x, t=\(number(pose.time))")
                                }
                                if index == 0 || index == 12 {
                                    let error=difference(frame,idle)
                                    if error>0.05 {
                                        failures.append("\(action.rawValue) endpoint \(index/12) differs at \(Int(points)) pt @\(Int(scale))x by \(number(error))%")
                                    }
                                    endpoint=max(endpoint,error)
                                }
                                extra += 1
                            }
                        }
                    }
                    print("  \(Int(points)) pt @\(Int(scale))x: \(contacts) boundary contacts, max idle mismatch \(number(endpoint))%")
                }
            }
            print("Inspected \(extra) extra samples at configured desktop sizes, breath disabled, gaze offset, headset enabled for music.")
        }
        // Joint equality cannot detect a missing butterfly, music note or
        // sleep mark. Compare the rendered boundaries as well as the rig.
        var boundaries=0, worst=0.0
        func picture(_ pose:PetPose)->Raster {
            Raster(Illustration.shared.frame(pose:pose,size:CGSize(width:412,height:578),scale:1)!)
        }
        for from in Routine.gallery {
            for to in Routine.gallery where Routine.additions.contains(from) || Routine.additions.contains(to) {
                autoreleasepool {
                    var h=PoseHandoff()
                    let a=h.sample(PetPose(routine:from,phase:0.515,time:1),start:0,animated:true)
                    let b=h.sample(PetPose(routine:to,time:1.012),start:1.012,animated:true)
                    let c=h.sample(PetPose(routine:to,phase:0.07/to.duration,time:1.082),start:1.012,animated:true)
                    let d=h.sample(PetPose(time:1.096),start:1.096,animated:true)
                    let e=h.sample(PetPose(time:1.171),start:1.096,animated:true)
                    let f=h.sample(PetPose(routine:from,time:1.185),start:1.185,animated:true)
                    for (x,y) in [(a,b),(c,d),(e,f)] {
                        let delta=difference(picture(x),picture(y))
                        if delta>0.05 {
                            failures.append("\(from.rawValue) → \(to.rawValue) at \(x.time) jumped by \(number(delta))%")
                        }
                        worst=max(worst,delta)
                        boundaries+=1
                    }
                }
            }
        }
        print("Compared \(boundaries) start/stop/restart boundaries at 412 × 578; largest difference \(number(worst))%.")
        try csv.write(to:out.appendingPathComponent("frames.csv"), atomically:true,encoding:.utf8)
        print("Inspected \(totalFrames) rendered samples across \(Routine.gallery.count) routines. Seam, speck, candy and foot measurements are visual review aids.")
        for reason in failures { print("REVIEW \(reason)") }
        if strict && !failures.isEmpty { exit(1) }
    }
}
