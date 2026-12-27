import AppKit
import AVFoundation

// Offline inspection of the same renderer used by the desktop window.
// No app delegate, user preferences, microphone, capture or live cursor.
private let fps: Int32 = 60
private let flight = CommandLine.arguments.contains("--flight")
private let width = flight ? 1440:960, height = flight ? 960:1280
private let bounds = CGRect(x: 0, y: 0, width: width, height: height)
private func timestamp(_ n: Int) -> CMTime { CMTime(value: Int64(n), timescale: fps) }
private struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ reason: String) { description = reason }
}

@main @MainActor
struct Playback {
    private static let carrying = CommandLine.arguments.contains("--carry")
    private static let grip=CGPoint(x:438,y:204)
    private static let panel=CGSize(width:522,height:732)
    private static var swing=CarrySwing(grip:grip,point:.zero,height:panel.width*1435/1220,at:0)
    private static var handoff=PoseHandoff()
    private static let scenes=CommandLine.arguments.contains("--scenes")
    private static let daily=CommandLine.arguments.contains("--daily")
    private static let switches=CommandLine.arguments.contains("--switches")
    private static let changes: [(Routine, Double)] = [
        (.butterfly, 3.12), (.taste, 1.62), (.tiptoe, 1.27), (.sneeze, 1.42),
        (.music, 1.95), (.cheer, 0.54), (.pat, 1.50)
    ]
    private static let patDemo=CommandLine.arguments.contains("--pat")
    private static let interrupted = CommandLine.arguments.contains("--wake")
    private static let nap = CommandLine.arguments.contains("--nap")
    // Skip the long resting interval. Slow shots sample the actual rig at 240 Hz.
    private static let cuts: [(name: String, start: Double, duration: Double, speed: Double)] = [
        ("躺下 · 原速", 0, Nap.entry + 0.8, 1),
        ("起身 · 原速", Nap.wakingAt - 0.1, Nap.rise + 0.1, 1),
        ("躺下 · 0.25×", 1.33, 4.4, 0.25),
        ("起身 · 0.25×", Nap.wakingAt, 3.2, 0.25)
    ]
    private static func span(_ routine:Routine, _ action:Int) -> Double {
        if flight {return [2.75,3.20,3.15,3.60][action]}
        if switches {return changes[action].1}
        if nap {return cuts[action].duration}
        if carrying && routine == .lifted {return 4.5}
        return (interrupted || scenes) && routine == .sleepy ? (scenes ? 6.1:4.0):routine.duration
    }
    private static let gallery: [Routine] = {
        if flight {return [.wink,.land,.wink,.land]}
        if daily {return Routine.additions}
        if switches {return changes.map { $0.0 }}
        if nap {return Array(repeating: .sleepy, count: cuts.count)}
        if scenes {return [.sleepy,.wake,.music,.stars,.runLeft,.run]}
        if patDemo {return [.pat,.pat]}
        if carrying {return [.lifted,.land]}
        if interrupted {return [.pout,.runLeft,.run,.sleepy,.wake,.pat,.sleepy,.grumpyWake,.tilt]}
        let first: [Routine] = [.runLeft, .run, .sleepy, .pout, .sweet]
        return first + Routine.gallery.filter { !first.contains($0) }
    }()
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let accent = NSColor(srgbRed: 0.80, green: 0.22, blue: 0.30, alpha: 1)
    private static let ink = NSColor(srgbRed: 0.23, green: 0.16, blue: 0.18, alpha: 1)
    private static let muted = NSColor(srgbRed: 0.49, green: 0.38, blue: 0.38, alpha: 1)
    private static let paper = CGGradient(colorSpace: space, colorComponents: [
        1, 0.980, 0.951, 1, 1, 0.938, 0.906, 1
    ], locations: [0, 1], count: 2)!

    private static let flightNames=["离场","召回","右侧探头 · 离场","右侧探头 · 召回"]
    private static func drawFlight(_ buffer:CVPixelBuffer,_ action:Int,_ elapsed:Double) throws {
        CVPixelBufferLockBaseAddress(buffer,[])
        defer {CVPixelBufferUnlockBaseAddress(buffer,[])}
        guard let base=CVPixelBufferGetBaseAddress(buffer),
              let g=CGContext(data:base,width:width,height:height,bitsPerComponent:8,
                bytesPerRow:CVPixelBufferGetBytesPerRow(buffer),space:space,
                bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
            else {throw Failure("Missing flight preview context")}
        g.translateBy(x:0,y:bounds.height);g.scaleBy(x:1,y:-1)
        NSGraphicsContext.saveGraphicsState()
        defer {NSGraphicsContext.restoreGraphicsState()}
        NSGraphicsContext.current=NSGraphicsContext(cgContext:g,flipped:true)
        let dark=action>1, edge:PeekEdge?=dark ? .right:nil
        let inbound=action%2==1
        let field=CGRect(x:0,y:0,width:720,height:480)
        g.scaleBy(x:2,y:2)
        NSGradient(starting:dark ? NSColor(red:0.13,green:0.13,blue:0.28,alpha:1):NSColor(red:0.72,green:0.76,blue:0.92,alpha:1),
                   ending:dark ? NSColor(red:0.51,green:0.37,blue:0.57,alpha:1):NSColor(red:1,green:0.89,blue:0.84,alpha:1))!.draw(in:field,angle:90)
        let home=edge?.frame(center:CGPoint(x:0,y:240),height:242,in:field) ??
            CGRect(x:177,y:108,width:206,height:289)
        let scene=FlightScene(area:field,home:home,pose:PetPose(routine:nil,breathing:false,edge:edge),inbound:inbound)
        scene.draw(g,at:inbound ? max(0,scene.duration-elapsed*0.94):max(0,elapsed-0.2))
        let caption="02   /   "+flightNames[action]
        (caption as NSString).draw(at:CGPoint(x:20,y:441),withAttributes:[
            .font:NSFont.systemFont(ofSize:14,weight:.semibold),.foregroundColor:dark ? NSColor.white:ink])
    }
    private static func draw(_ buffer: CVPixelBuffer, action: Int, elapsed: Double, frame: Int) throws {
        if flight {try drawFlight(buffer,action,elapsed);return}
        let routine = gallery[action]
        let sample = nap ? cuts[action].start + elapsed * cuts[action].speed : elapsed
        let phase = min(1, sample / routine.duration)
        var pose = PetPose(routine: routine, phase: phase, time: 1.25 + (nap ? sample : timestamp(frame).seconds))
        if routine == .sleepy || routine.isWake {
            pose.inBed = !interrupted || action==3 || action==4
        }
        if patDemo {pose.patSide=action==0 ? -1:1}
        if daily || switches {
            let start = (1.25 + gallery.indices.prefix(action).reduce(0.0) { $0 + span(gallery[$1],$1) })
            pose = handoff.sample(pose,start:start,animated:true)
        }
        let closeup = nap && action >= 2
        let size = closeup ? CGSize(width:1220,height:1710) : (carrying ? panel:CGSize(width:790,height:1108))
        var target = CGRect(x:bounds.midX-size.width/2,y:40,width:size.width,height:size.height)
        if carrying {
            let time=timestamp(frame).seconds
            func ramp(_ begin:Double,_ end:Double)->Double {
                let t=min(1,max(0,(time-begin)/(end-begin)))
                return t*t*(3-2*t)
            }
            // Move left, pause, reverse, then make two quick direction
            // changes and let go. The mint dot marks the pointer, not a bone.
            let dx = -224*ramp(0.30,0.63)+440*ramp(1.31,1.78)
                    - 416*ramp(2.55,2.94)+375*ramp(3.03,3.41)-175*ramp(4.25,4.50)
            let dy = 90*ramp(0.1,0.6)-60*ramp(1.1,1.68)+48*ramp(2.58,3.45)-78*ramp(4.18,4.5)
            target.origin=CGPoint(x:bounds.midX+dx-size.width/2,y:130+dy)
            swing.move(to:CGPoint(x:dx,y:dy),at:time)
            if routine == .land {swing.release(at:time)}
            pose.breathing=false
            pose.carry=swing.sample(at:time)
            pose=handoff.sample(pose,start:routine == .lifted ? 0:4.5,animated:true)
        }
        guard let rendered = Illustration.shared.frame(pose: pose, size: size, scale: 1) else {
            throw Failure("Renderer returned no image at frame \(frame)")
        }
        guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { throw Failure("Buffer lock failed") }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer),
              let g = CGContext(data: base, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { throw Failure("No video bitmap context") }
        g.drawLinearGradient(paper, start: CGPoint(x: 0, y: height), end: .zero, options: [])
        if closeup {
            guard let detail = rendered.cropping(to: CGRect(x:98,y:713,width:760,height:900))
            else { throw Failure("Missing nap detail") }
            g.draw(detail, in: CGRect(x:30,y:26,width:900,height:1066))
        } else {
            g.draw(rendered,in:target)
        }
        if carrying && routine == .lifted {
            let s=min(size.width/1220,size.height/1710)
            let x=target.midX+(grip.x-502)*s, y=target.midY-(grip.y-630)*s
            g.setFillColor(CGColor(gray:1,alpha:1))
            g.fillEllipse(in:CGRect(x:x-12,y:y-12,width:24,height:24))
            g.setFillColor(CGColor(red:0,green:0.55,blue:0.49,alpha:1))
            g.fillEllipse(in:CGRect(x:x-9,y:y-9,width:18,height:18))
        }
        g.translateBy(x: 0, y: bounds.height)
        g.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
        func label(_ text: String, x: CGFloat, font: NSFont, color: NSColor, right: Bool = false) {
            let item = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
            let size = item.size()
            item.draw(at: CGPoint(x: x - (right ? size.width : 0), y: (82 - size.height / 2).rounded()))
        }
        if carrying {
            let legend=NSAttributedString(string:"绿色圆点标出鼠标按下的位置",
                attributes:[.font:NSFont.systemFont(ofSize:31,weight:.medium),.foregroundColor:muted])
            legend.draw(at:CGPoint(x:(bounds.width-legend.size().width)/2,y:228))
        }
        let inset: CGFloat = 68
        let digits = NSFont.monospacedDigitSystemFont(ofSize: 29, weight: .medium)
        label(String(format: "%02d / %02d", action + 1, gallery.count), x: inset, font: digits, color: accent)
        let name=patDemo ? (action==0 ? "左侧摸头":"右侧摸头") :
            (routine == .sleepy ? (pose.inBed ? "打盹 · 侧睡":"打盹 · 站睡"):routine.rawValue)
        label(nap ? cuts[action].name : name, x: 215, font: .systemFont(ofSize: 42, weight: .semibold), color: ink)
        label(String(format: "%.2f / %.2f s", elapsed, span(routine, action)),
              x: bounds.maxX - inset, font: digits, color: muted, right: true)
        let gap: CGFloat = 9
        let length = (bounds.width - inset * 2 + gap) / CGFloat(gallery.count) - gap
        for i in gallery.indices {
            let bar = CGRect(x: inset + CGFloat(i) * (length + gap), y: 135, width: length, height: 7)
            let track = CGPath(roundedRect: bar, cornerWidth: 3.5, cornerHeight: 3.5, transform: nil)
            g.setFillColor(NSColor(srgbRed: 0.93, green: 0.87, blue: 0.84, alpha: 1).cgColor)
            g.addPath(track)
            g.fillPath()
            if i <= action {
                g.saveGState()
                g.addPath(track)
                g.clip()
                g.setFillColor(accent.cgColor)
                g.fill(CGRect(x: bar.minX, y: bar.minY, width: length * (i == action ? elapsed/span(routine, action) : 1), height: bar.height))
                g.restoreGState()
            }
        }
    }

    private static func record(_ url: URL) async throws -> Int {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 15_000_000, AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoMaxKeyFrameIntervalKey: fps, AVVideoAllowFrameReorderingKey: false
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.mediaTimeScale = fps
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw Failure("No suitable H.264 encoder") }
        writer.add(input)
        writer.shouldOptimizeForNetworkUse = true
        guard writer.startWriting() else { throw writer.error ?? Failure("Cannot start recording") }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw Failure("No video buffer pool") }
        var frame = 0, offset = 0.0
        for (action, routine) in gallery.enumerated() {
            // Round cumulative times, preventing per-action rounding drift.
            let stop = Int(ceil((offset + span(routine, action)) * Double(fps) - 1e-8))
            print(String(format: "%02d  %6.3f – %6.3f s   %3d frames   ", action + 1,
                         timestamp(frame).seconds, timestamp(stop).seconds, stop - frame) + (flight ? flightNames[action] : nap ? cuts[action].name : routine.rawValue))
            while frame < stop {
                let timeout = ProcessInfo.processInfo.systemUptime + 30
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing, ProcessInfo.processInfo.systemUptime < timeout else {
                        throw writer.error ?? Failure("Encoder stalled at frame \(frame)")
                    }
                    try await Task.sleep(nanoseconds: 2_000_000)
                }
                try autoreleasepool {
                    var cell: CVPixelBuffer?
                    guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &cell) == kCVReturnSuccess,
                          let pixel = cell else { throw Failure("Cannot acquire video frame") }
                    try draw(pixel, action: action, elapsed: max(0, timestamp(frame).seconds - offset), frame: frame)
                    guard adaptor.append(pixel, withPresentationTime: timestamp(frame)) else {
                        throw writer.error ?? Failure("Failed to encode frame \(frame)")
                    }
                }
                frame += 1
            }
            offset += span(routine, action)
        }
        writer.endSession(atSourceTime: timestamp(frame))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure("Cannot finish recording") }
        return frame
    }

    private static func verify(_ url: URL, count: Int) async throws {
        let asset = AVURLAsset(url: url)
        let video = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        guard video.count == 1, let track = video.first, audio.isEmpty else { throw Failure("Unexpected tracks") }
        let (size, rate) = try await track.load(.naturalSize, .nominalFrameRate)
        let duration = try await asset.load(.duration)
        guard size == bounds.size, abs(rate - Float(fps)) < 0.01,
              abs(duration.seconds - timestamp(count).seconds) < 0.001 else {
            throw Failure("Video dimensions, frame rate or duration mismatch")
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? Failure("Cannot decode recording") }
        var n = 0
        while let sample = output.copyNextSampleBuffer() {
            guard CMSampleBufferGetPresentationTimeStamp(sample) == timestamp(n),
                  CMSampleBufferGetImageBuffer(sample) != nil else { throw Failure("Bad sample at frame \(n)") }
            n += 1
        }
        guard reader.status == .completed, n == count else { throw reader.error ?? Failure("Decoded \(n) of \(count)") }
        print("Verified \(width) × \(height), H.264, \(fps) Hz, no audio. Decoded \(n) consecutive frames in \(duration.seconds) s.")
    }

    static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let count = try await record(url)
        try await verify(url, count: count)
    }
}
