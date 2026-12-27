import AppKit

/// The coordinates below are landmarks on the approved, unmodified 1064 × 1478 B source.
@MainActor final class Illustration {
    static let shared = Illustration()
    static let width = 1064.0, height = 1478.0
    private lazy var rig=Rig(art)
    let art:CGImage
    private let alpha:NSBitmapImageRep
    init() {
        let url=Bundle.main.url(forResource:"B-anime",withExtension:"png") ?? URL(fileURLWithPath:FileManager.default.currentDirectoryPath+"/Art/Style-Study-01/B-anime.png")
        guard let src=CGImageSourceCreateWithURL(url as CFURL,nil), let im=CGImageSourceCreateImageAtIndex(src,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary),im.width==1064,im.height==1478 else { fatalError("Missing approved B artwork") }
        art=im; alpha=NSBitmapImageRep(cgImage:im)
    }
    func contains(_ p:CGPoint)->Bool {
        guard (0..<1064).contains(p.x),(0..<1478).contains(p.y) else {return false}
        return (alpha.colorAt(x:Int(p.x),y:Int(p.y))?.alphaComponent ?? 0) > 0.13
    }
    // The composited desktop buffer is top-down BGRA. A moving boot or
    // lollipop can be well outside the original silhouette.
    static func hit(_ frame:CGImage,at p:CGPoint,in bounds:CGRect) -> Bool {
        guard bounds.contains(p), bounds.width>0,bounds.height>0 else {return false}
        let x=min(frame.width-1,Int((p.x-bounds.minX)*CGFloat(frame.width)/bounds.width))
        let y=min(frame.height-1,Int((p.y-bounds.minY)*CGFloat(frame.height)/bounds.height))
        let i=y*frame.bytesPerRow+x*4+3
        guard frame.bitsPerPixel==32, let data=frame.dataProvider?.data,
              i>=0,i<CFDataGetLength(data),let bytes=CFDataGetBytePtr(data) else {return false}
        return bytes[i] > 33
    }
    // Pre-filter only the sizes actually needed. Rotating an already filtered
    // texture avoids repeating expensive downsampling for every layer and tick.
    private var levels: [Int:CGImage] = [:]
    private func texture(_ pixels:Double) -> CGImage {
        guard let height=[384,576,820,1152].first(where: { Double($0) >= pixels * 1.05 }) else { return art }
        if let value=levels[height] {return value}
        let width=Int((Double(height)*1064/1478).rounded())
        guard let scratch=Self.buffer(width,height) else {return art}
        scratch.interpolationQuality = .high
        scratch.draw(art,in:CGRect(x:0,y:0,width:width,height:height))
        guard let result=scratch.makeImage() else {return art}
        levels[height]=result
        return result
    }
    private static func buffer(_ width:Int,_ height:Int) -> CGContext? {
        let flags=CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                         space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:flags)
    }
    func frame(pose:PetPose,size:CGSize,scale:CGFloat,exitingEdge:PeekEdge?=nil,reveal:CGFloat=1) -> CGImage? {
        let width=Int((size.width*scale).rounded()), height=Int((size.height*scale).rounded())
        guard width>0,height>0,let g=Self.buffer(width,height) else {return nil}
        g.translateBy(x:0,y:CGFloat(height));g.scaleBy(x:scale,y:-scale)
        NSGraphicsContext.saveGraphicsState()
        defer {NSGraphicsContext.restoreGraphicsState()}
        NSGraphicsContext.current=NSGraphicsContext(cgContext:g,flipped:true)
        if let edge=exitingEdge {
            let s=min(size.width/1220,size.height/1710)
            g.translateBy(x:size.width/2-502*s,y:size.height/2-630*s)
            g.scaleBy(x:s,y:s)
            let image=texture(scale*s*1478)
            g.interpolationQuality = .medium
            // Use the same registered body throughout the exit and landing.
            // EdgePlacement already owns the rotation of the grabbed face.
            var m=Motion(pose)
            m.headTilt=0;m.hair=0
            rig.draw(g,pose:pose,motion:m) { _,_ in }
            if reveal < 1 {
                g.saveGState()
                let u=min(1,max(0,reveal))
                g.setAlpha(1-u*u*(3-2*u))
                g.beginTransparencyLayer(auxiliaryInfo:nil)
                if edge.side {sideHair(g)} else {hairBehindCandy(g,image)}
                g.endTransparencyLayer()
                g.restoreGState()
            }
            face(g,pose)
        } else {draw(g,pose:pose,in:CGRect(origin:.zero,size:size))}
        return g.makeImage()
    }
    private func paint(_ g:CGContext,_ texture:CGImage) {
        g.saveGState();g.translateBy(x:0,y:1478);g.scaleBy(x:1,y:-1)
        g.draw(texture,in:CGRect(x:0,y:0,width:1064,height:1478))
        g.restoreGState()
    }
    private func rotate(_ g:CGContext,_ x:CGFloat,_ y:CGFloat,_ angle:CGFloat) {
        g.translateBy(x:x,y:y);g.rotate(by:angle);g.translateBy(x:-x,y:-y)
    }
    func draw(_ g:CGContext, pose p:PetPose, in bounds:CGRect, joints:Motion?=nil) {
        let s=min(bounds.width/1220,bounds.height/1710)
        g.saveGState()
        defer { g.restoreGState() }
        if let edge=p.edge {
            g.clip(to:bounds)
            g.saveGState()
            g.concatenate(edge.transform(bounds,pose:p))
            let image=texture(hypot(g.ctm.a,g.ctm.b)*1478)
            g.interpolationQuality = .medium
            paint(g,image)
            if edge.side {sideHair(g)} else {hairBehindCandy(g,image)}
            face(g,p)
            if p.routine == .pat {hearts(g,p)}
            g.restoreGState()
            return
        }
        g.translateBy(x:bounds.midX-502*s,y:bounds.midY-630*s)
        g.scaleBy(x:s,y:s)
        let m=joints ?? Motion(p)
        if m.bed==0 {g.concatenate(p.carry.transform)}
        g.interpolationQuality = .medium
        rig.draw(g,pose:p,motion:m) { self.face($0,p,motion:$1) }
        for effect in p.fadingEffects {
            var old=p
            old.routine=effect.routine
            old.phase=effect.phase
            old.time=effect.time
            old.patSide=effect.side
            var effectPose=m
            effectPose.bed=effect.bed
            g.saveGState()
            g.setAlpha(effect.opacity)
            g.beginTransparencyLayer(auxiliaryInfo:nil)
            ornament(g,old,effectPose)
            g.endTransparencyLayer()
            g.restoreGState()
        }
        ornament(g,p,m)
    }
    // The long locks cover the candy while peeking. Fade that same foreground
    // mask as the pilot clears the edge, keeping the underlying rig intact.
    func departingLock(_ g: CGContext, edge: PeekEdge, amount: Double) {
        guard amount>0 else {return}
        g.saveGState()
        g.setAlpha(amount)
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        if edge.side { sideHair(g) } else { hairBehindCandy(g,texture(hypot(g.ctm.a,g.ctm.b)*1478)) }
        g.endTransparencyLayer()
        g.restoreGState()
    }
    // Tilting further exposes the candy hand and shoulder in the base pose.
    // Complete the locks below the jaw for a face-only silhouette.
    private func sideHair(_ g:CGContext) {
        g.saveGState();defer{g.restoreGState()}
        g.move(to:.init(x:465,y:574))
        g.addCurve(to:.init(x:703,y:535),control1:.init(x:550,y:606),control2:.init(x:672,y:579))
        g.addCurve(to:.init(x:757,y:465),control1:.init(x:729,y:473),control2:.init(x:753,y:553))
        g.addCurve(to:.init(x:830,y:714),control1:.init(x:772,y:592),control2:.init(x:810,y:624))
        g.addQuadCurve(to:.init(x:860,y:944),control:.init(x:865,y:861))
        g.addLine(to:.init(x:555,y:948));g.closePath()
        g.clip()
        let colors=[ink(0x87223a),ink(0xc34c67),ink(0x9e364f),ink(0xe8788b)] as CFArray
        let grad=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors,locations:[0,0.47,0.76,1])!
        g.drawLinearGradient(grad,start:CGPoint(x:560,y:610),end:CGPoint(x:769,y:581),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        g.setFillColor(ink(0x792339,0.48))
        g.move(to:.init(x:632,y:547));g.addQuadCurve(to:.init(x:716,y:786),control:.init(x:647,y:649))
        g.addQuadCurve(to:.init(x:605,y:525),control:.init(x:622,y:687));g.fillPath()
        g.setStrokeColor(ink(0x43202e));g.setLineWidth(7)
        g.move(to:.init(x:465,y:574))
        g.addCurve(to:.init(x:703,y:535),control1:.init(x:550,y:606),control2:.init(x:672,y:579))
        g.strokePath()
        g.setFillColor(ink(0xf795a5))
        g.move(to:.init(x:718,y:465))
        g.addCurve(to:.init(x:790,y:887),control1:.init(x:690,y:561),control2:.init(x:718,y:739))
        g.addLine(to:.init(x:876,y:837));g.addLine(to:.init(x:766,y:444));g.closePath()
        g.setStrokeColor(ink(0x652139));g.setLineWidth(4);g.drawPath(using:.fillStroke)
        g.setFillColor(ink(0xffc0c6));g.move(to:.init(x:735,y:451))
        g.addQuadCurve(to:.init(x:806,y:852),control:.init(x:750,y:692))
        g.addLine(to:.init(x:889,y:914));g.addLine(to:.init(x:764,y:440));g.fillPath()
        g.setStrokeColor(ink(0x943648));g.setLineWidth(3)
        g.move(to:.init(x:758,y:465));g.addCurve(to:.init(x:830,y:714),control1:.init(x:772,y:592),control2:.init(x:810,y:624))
        g.addQuadCurve(to:.init(x:860,y:944),control:.init(x:865,y:861));g.strokePath()
        g.setFillColor(ink(0xffebea))
        g.move(to:.init(x:747,y:516));g.addQuadCurve(to:.init(x:788,y:744),control:.init(x:763,y:646))
        g.addQuadCurve(to:.init(x:747,y:516),control:.init(x:776,y:615));g.fillPath()
    }
    private func hairBehindCandy(_ g:CGContext,_ image:CGImage) {
        // Reconstruct the small occluded
        // hair area with the neighbouring lock and leave the hand untouched.
        g.saveGState()
        g.move(to: CGPoint(x:715,y:549))
        g.addLine(to:CGPoint(x:781,y:543))
        g.addLine(to:CGPoint(x:783,y:630))
        g.addLine(to:CGPoint(x:769,y:650))
        g.addLine(to:CGPoint(x:752,y:631))
        g.addLine(to:CGPoint(x:700,y:607))
        g.addLine(to:CGPoint(x:705,y:563))
        g.closePath();g.clip()
        g.translateBy(x:-2,y:88);paint(g,image)
        g.restoreGState()
    }
    // The far cheek meets the outer jaw. The near cheek sits behind the
    // foreground lock, so its outline must stop before the hair.
    private func cheeks(_ g:CGContext,_ m:Motion) {
        let puff=m.puff
        if puff>0 {
            g.saveGState()
            g.setAlpha(min(1,puff*10))
            g.beginTransparencyLayer(auxiliaryInfo:nil)
            let jaw=CGMutablePath()
            // Keep the original blush strokes. Only replace the narrow
            // strip of skin at the outside of the jaw where it rounds out.
            jaw.move(to:CGPoint(x:727,y:470))
            jaw.addCurve(to:CGPoint(x:695+15*puff,y:549+4*puff),
                         control1:CGPoint(x:711+3*puff,y:506),control2:CGPoint(x:715+24*puff,y:529))
            jaw.addCurve(to:CGPoint(x:612,y:582),
                         control1:CGPoint(x:673+7*puff,y:566+6*puff),control2:CGPoint(x:644,y:576))
            g.addPath(jaw)
            g.addCurve(to:CGPoint(x:696,y:520),control1:CGPoint(x:639,y:561),control2:CGPoint(x:672,y:552))
            g.addQuadCurve(to:CGPoint(x:727,y:470),control:CGPoint(x:708,y:493))
            g.setFillColor(ink(0xfce1d3));g.fillPath()
            g.setLineWidth(5.1);g.setLineCap(.round)
            g.setStrokeColor(ink(0x21141a));g.addPath(jaw);g.strokePath()
            g.endTransparencyLayer()
            g.restoreGState()
        }
        for (x,y) in [(438.0,480.0),(670.0,498.0)] {
            g.saveGState()
            g.translateBy(x:x+(x<500 ? -5:10)*puff,y:y+10*puff)
            g.rotate(by:x<500 ? 0.20:-0.09)
            g.scaleBy(x:1+0.13*puff,y:0.60+0.15*puff)
            let colors=[ink(0xff6976,0.42*m.cheeks),ink(0xff8b90,0.21*m.cheeks),ink(0xff8687,0)] as CFArray
            let ramp=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors,locations:[0,0.53,1])!
            g.drawRadialGradient(ramp,startCenter:.zero,startRadius:0,endCenter:.zero,endRadius:50,options:[])
            if m.fond>0 {
                g.setStrokeColor(ink(0xe65265,0.62*m.fond))
                g.setLineWidth(2.7);g.setLineCap(.round)
                for d in [-12.0,0.0,12.0] {
                    g.move(to:.init(x:d-4,y:-11));g.addLine(to:.init(x:d+2,y:4))
                }
                g.strokePath()
                g.setFillColor(ink(0xfffcf6,0.82*m.fond))
                g.fillEllipse(in:.init(x:-23,y:6,width:12,height:7))
            }
            if puff>0 {
                g.setFillColor(ink(0xffffff,0.9*puff))
                g.fillEllipse(in:.init(x:-12,y:-15,width:12,height:6))
                g.setStrokeColor(ink(0xe49188,0.85*puff));g.setLineWidth(3.4)
                g.setLineCap(.round)
                let side:CGFloat=x<500 ? -1:1
                g.move(to:.init(x:side*40,y:6))
                g.addQuadCurve(to:.init(x:side*19,y:43),control:.init(x:side*40,y:30))
                g.strokePath()
            }
            g.restoreGState()
        }
    }
    // Match the sRGB skin value in the drawing, with a soft perimeter. The
    // opaque ellipse covers the source smile, including its antialiased edge.
    private lazy var lipSkin = CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB)!,
        colors:[ink(0xfce4d6),ink(0xfce4d6,0)] as CFArray,locations:[0,1])!

    /// Coordinates are measured relative to the two smile corners on the B
    /// drawing. Follow the same four arcs from the open smile to a single line.
    /// The lower lip comes up first. The corners relax a little more slowly.
    private func mouth(_ g:CGContext,_ m:Motion) {
        let u=min(1,max(0,m.lip))
        guard u>0 else { return }
        let yawn=min(u,max(0,m.yawn))
        let smile=1-u
        let close=yawn<1 ? (u-yawn)/(1-yawn):0
        let width=smile*(1+0.45*close)
        let gap=smile*(1-close)*(1+0.55*close)
        let bend=3.5+11*m.fond-10*m.frown-2.25*m.sleepy-2.0*m.grumpy
        let radius=21+10*m.fond-3*m.frown-3*m.sleepy+2*m.puff+3*m.grumpy
        let origin=CGPoint(x:546+2*m.puff+3*m.grumpy,y:514.5+11*u-4*m.fond-2*m.puff+2*yawn)
        g.saveGState()
        defer {g.restoreGState()}
        // Match the skin and the original tongue as the first line moves.
        // In particular the first nonzero lip sample must not flash dark red.
        let entering=u<0.046
        if entering {
            let a=u/0.046
            g.setAlpha(a*a*(3-2*a))
            g.beginTransparencyLayer(auxiliaryInfo:nil)
        }
        g.saveGState()
        g.translateBy(x:545,y:528)
        g.rotate(by:0.165)
        g.scaleBy(x:1,y:0.625)
        g.drawRadialGradient(lipSkin,startCenter:.zero,startRadius:60,endCenter:.zero,endRadius:73,options:.drawsBeforeStartLocation)
        g.restoreGState()
        g.translateBy(x:origin.x,y:origin.y)
        g.rotate(by:0.165-0.19*m.grumpy)
        // Each control point has three poses, the smile, the sealed lip and
        // the round yawn. At rest both contours share the same control points.
        func pt(_ sx:Double,_ sy:Double,_ x:Double,_ y:Double,_ yx:Double,_ yy:Double)->CGPoint {
            CGPoint(x:sx*width+radius*x*(1-width-yawn)+yx*yawn,
                    y:sy*gap+bend*y*(1-gap-yawn)+yy*yawn)
        }
        let l=pt(-45.5,0,-1,0,-22,0), r=pt(45.5,0,1,0,22,0)
        let press=m.grumpy*(1-yawn)+0.42*m.fond
        let outline=CGMutablePath()
        outline.move(to:l)
        outline.addCurve(to:pt(0,-3.9,0,1-0.33*press,0,-19),control1:pt(-34,-2.8,-0.67,0.7,-22,-15),control2:pt(-13,-3.9,-0.35,1+0.2*press,-14,-19))
        outline.addCurve(to:r,control1:pt(14,-3.9,0.35,1+0.15*press,14,-19),control2:pt(36,-1.4,0.67,0.7,22,-15))
        outline.addCurve(to:pt(0,39,0,1-0.33*press,0,29),control1:pt(37,27,0.67,0.7,22,18),control2:pt(24,39,0.35,1+0.15*press,14,29))
        outline.addCurve(to:l,control1:pt(-26,39,-0.35,1+0.2*press,-14,29),control2:pt(-49,24,-0.67,0.7,-22,18))
        outline.closeSubpath()
        if gap+yawn>0 {
            g.saveGState()
            g.addPath(outline);g.clip()
            g.setFillColor(ink(0xb3534f))
            g.fill(CGRect(x:-50,y:-24,width:100,height:68))
            g.setFillColor(ink(0x5d1c22))
            g.move(to:pt(18,-12,0,1,-31,-22))
            g.addCurve(to:pt(31,36,1,0,31,-22),control1:pt(29,0,0.45,1,-25,10),control2:pt(38,12,1,0,30,6))
            g.addLine(to:.init(x:54,y:36));g.addLine(to:.init(x:54,y:-30))
            g.addLine(to:.init(x:-32,y:-30));g.closePath();g.fillPath()
            g.setFillColor(ink(0xf2a08f))
            g.move(to:pt(-49,17,-1,0,-28,20))
            g.addCurve(to:pt(32,29,1,0,28,23),control1:pt(-43,0,-0.6,1,-19,5),control2:pt(22,-1,0.6,1,12,1))
            g.addLine(to:.init(x:38,y:42));g.addLine(to:.init(x:-49,y:42))
            g.closePath();g.fillPath()
            g.restoreGState()
        }
        g.setLineJoin(.round);g.setLineCap(.round)
        g.setStrokeColor(ink(0x25131b))
        g.setLineWidth(2.45+2.05*u-1.1*yawn)
        g.addPath(outline);g.strokePath()
        if entering {g.endTransparencyLayer()}
    }

    private func face(_ g:CGContext,_ p:PetPose,motion sample:Motion?=nil) {
        let m=sample ?? Motion(p)
        g.saveGState()
        paintEye(g,left:true,m:m)
        paintEye(g,left:false,m:m)
        if max(m.lids,m.otherLid,m.frown,abs(m.look.x)+abs(m.look.y))>0 {
            // Put the foreground tips of the bangs back over the eyelids.
            g.saveGState()
            func strand(_ points:[CGPoint]) {
                g.addLines(between:points)
                g.closePath()
            }
            strand([.init(x:362,y:292),.init(x:432,y:292),.init(x:414,y:314),
                    .init(x:375,y:364),.init(x:367,y:364),.init(x:367,y:394),.init(x:362,y:394)])
            strand([.init(x:472,y:291),.init(x:520,y:291),.init(x:512,y:309),
                    .init(x:502,y:340),.init(x:485,y:377),.init(x:469,y:373),.init(x:474.8,y:323)])
            strand([.init(x:493,y:365),.init(x:503,y:331),.init(x:515,y:331),.init(x:511,y:378)])
            strand([.init(x:509,y:380),.init(x:513,y:310),.init(x:585,y:309),.init(x:552,y:406),
                    .init(x:533,y:406),.init(x:536,y:378),.init(x:528,y:394)])
            strand([.init(x:609,y:388),.init(x:626,y:342),.init(x:716,y:317),.init(x:707,y:343),
                    .init(x:690,y:386),.init(x:680,y:397),.init(x:670,y:400),
                    .init(x:674,y:394),.init(x:659,y:395),.init(x:652,y:398),.init(x:627,y:405)])
            g.clip()
            paint(g,texture(hypot(g.ctm.a,g.ctm.b)*1478))
            g.restoreGState()
        }
        if m.cheeks>0 {cheeks(g,m)}
        mouth(g,m)
        if m.grumpy>0 {temper(g,m.grumpy)}
        HeadsetArt.draw(g,amount:m.earphones)
        g.restoreGState()
    }
    private func hearts(_ g:CGContext,_ p:PetPose) {
        for n in 0...2 {
            let u=(p.phase-0.125-Double(n)*0.105)/0.655
            guard u>0 && u<1 else {continue}
            let offset=p.edge == nil ? [-392.0,413.0,-312.0]:[-353.0,349.0,-264.0]
            let x=512+p.patSide*(offset[n]+sin(u*5)*19)
            let y=[310.0,338.0,180.0][n]-u*182
            let r=[39.0,32.0,23.0][n]*min(1,u*5)
            g.saveGState()
            g.translateBy(x:x,y:y);g.rotate(by:n==1 ? 0.18:-0.17)
            g.setAlpha(min(1,(1-u)*4)*p.intensity)
            g.move(to:CGPoint(x:0,y:r))
            for sign in [-1.0,1.0] {
                g.addCurve(to:CGPoint(x:0,y:sign<0 ? -r*0.46:r),
                    control1:CGPoint(x:sign*(sign<0 ? 1.66:0.53)*r,y:sign<0 ? -r*0.1:-r*1.50),
                    control2:CGPoint(x:sign*(sign<0 ? 0.53:1.66)*r,y:sign<0 ? -r*1.50:-r*0.1))
            }
            g.setFillColor(ink(n==1 ? 0xff8a9f:0xe54b6c))
            g.setStrokeColor(ink(0xfffaf6));g.setLineWidth(5);g.drawPath(using:.fillStroke)
            g.restoreGState()
        }
    }
    func ink(_ hex:Int,_ alpha:Double=1) -> CGColor {
        CGColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:alpha)
    }
    // Four brush shapes with finer ends than the junctions.
    private func temper(_ g:CGContext,_ strength:Double) {
        g.saveGState()
        defer {g.restoreGState()}
        g.translateBy(x:354,y:263)
        g.rotate(by:-0.21-0.16*strength)
        g.scaleBy(x:strength,y:strength)
        g.setLineJoin(.round)
        g.setLineWidth(4)
        g.setStrokeColor(ink(0xfff4de))
        g.setFillColor(ink(0xcd3043))
        for _ in 0..<4 {
            g.move(to:.init(x:11,y:-39))
            g.addQuadCurve(to:.init(x:37,y:-10),control:.init(x:15,y:-13))
            g.addQuadCurve(to:.init(x:11,y:-39),control:.init(x:-4,y:3))
            g.drawPath(using:.fillStroke)
            g.rotate(by:0.5 * .pi)
        }
    }

    private lazy var lidColor=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB)!,
        colors:[ink(0xfce4d6),ink(0xfbe2d4)] as CFArray,locations:[0,1])!

    private lazy var irisColor=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB)!,
        colors:[ink(0x061423),ink(0x07515c),ink(0x0c969a),ink(0x87efcb)] as CFArray,
        locations:[0,0.4,0.71,1])!

    private func iris(_ g:CGContext,left:Bool,look:CGPoint,scowl:Double) {
        g.saveGState()
        defer {g.restoreGState()}
        let sign=left ? 1.0 : -1.0
        g.translateBy(x:(left ? 78:104)+sign*18*look.x,y:(left ? 36:34)+10*look.y)
        g.rotate(by:left ? 0.18:-0.13)
        g.scaleBy(x:sign*(left ? 0.98:1.03),y:left ? 1:1.12)
        func oval(_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ color:Int,_ alpha:Double=1) {
            g.setFillColor(ink(color,alpha))
            g.fillEllipse(in:CGRect(x:x-w/2,y:y-h/2,width:w,height:h))
        }
        oval(0,-9,84,111,0x131423)
        g.addEllipse(in:CGRect(x:-36,y:-58,width:72,height:100));g.clip()
        g.drawLinearGradient(irisColor,start:.init(x:0,y:-39),end:.init(x:0,y:42),options:.drawsBeforeStartLocation)
        oval(0,-10,47,77,0x071620)
        oval(0,-6,41,62,0x308984)
        oval(0,35,53,34,0x76e9c6,0.84)
        oval(0,37,34,29,0xc2f7d6,0.66)
        oval(0,-1,14,24,0x080d17)
        oval(-29,0,29,13,0xf9fdfe,0.96-0.45*scowl)
        oval(17,11,9,9,0xfcfdff)
        oval(12,7,4,4,0xfcfdff)
    }

    // Both eyes use the same outer-to-inner coordinate system. The distant
    // eye is smaller and foreshortened by the turn of the face in the B art.
    private func paintEye(_ g:CGContext,left:Bool,m:Motion) {
        let raw=left ? m.lids:m.otherLid
        let b=min(1,raw/0.96)
        let scowl=m.grumpy
        let worry=max(0,m.frown-0.92*scowl)
        let happy=max(m.cheeks*(1-m.frown),abs(5*(m.lids-m.otherLid)))
        let tight=min(1,max(happy,m.yawn))
        let energy=max(b,m.frown,abs(m.look.x)+abs(m.look.y))
        guard energy>0 else {return}
        g.saveGState()
        let blend=min(1,energy/0.095)
        if blend<1 {g.setAlpha(blend*blend*(3-2*blend));g.beginTransparencyLayer(auxiliaryInfo:nil)}
        defer {if blend<1 {g.endTransparencyLayer()};g.restoreGState()}
        if left {g.translateBy(x:370,y:368)}
        else {g.concatenate(CGAffineTransform(a:-0.78,b:-0.12,c:0,d:0.94,tx:742,ty:408))}
        func p(_ x:Double,_ y:Double)->CGPoint {CGPoint(x:x,y:y)}
        func offset(_ point:CGPoint,_ x:Double,_ y:Double)->CGPoint {p(point.x+x,point.y+y)}
        func mix(_ a:CGPoint,_ z:CGPoint)->CGPoint {p(a.x+(z.x-a.x)*b,a.y+(z.y-a.y)*b)}
        // A closed contour, not a constant-width stroke. The second arc is
        // the return of the brush, with pressure easing toward either end.
        func brush(_ a:CGPoint,_ c:CGPoint,_ z:CGPoint,_ weight:Double,_ color:Int,_ alpha:Double) {
            g.move(to:a)
            g.addQuadCurve(to:z,control:offset(c,0,-weight))
            g.addQuadCurve(to:a,control:offset(c,0,weight))
            g.setFillColor(ink(color,alpha));g.fillPath()
        }

        // Follow the exact boundary of the original eye, clear the old lashes
        // and preserve the hairline and the blush under the lower lashes.
        g.move(to:p(-1,-5))
        g.addCurve(to:p(166,34),control1:p(45,-18),control2:p(131,-25))
        g.addLine(to:p(166,left ? 61:77))
        g.addCurve(to:p(43,89),control1:p(146,left ? 93:98),control2:p(98,91))
        g.addQuadCurve(to:p(0,-5),control:p(-3,55))
        g.saveGState()
        g.clip()
        g.drawLinearGradient(lidColor,start:p(90,54),end:p(90,95),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        g.restoreGState()

        // The visible ends of the painted brows follow the lids. Mask only
        // the exposed strips of skin, keeping the fringe intact above them.
        let pressure=min(1,scowl+min(1,worry*1.5)+m.yawn+0.41*m.fond)
        if pressure>0 {
            g.setFillColor(ink(0xfce4d6,min(1,pressure*8)))
            if left {
                g.move(to:p(42,-64));g.addLine(to:p(109,-64))
                g.addLine(to:p(109,-43));g.addLine(to:p(42,-47))
            } else {
                g.move(to:p(6,-73));g.addLine(to:p(54,-73))
                g.addLine(to:p(58,-51));g.addLine(to:p(6,-51))
            }
            g.fillPath()
        }
        let pinch=left ? scowl:0.88*scowl
        let loose=m.restingLids*(1-tight)*(1-scowl)
        // The inner canthus stays at the nose side of the open eye.
        // Build the smile from the lower lid, so its arc stays inside the
        // original socket instead of moving the whole eye up into the bangs.
        let outer=mix(p(1,-5*pinch+17*worry),p(19,32+7*loose+24*tight-12*pinch))
        let inner=mix(p(158,43+22*pinch-3*worry),p(145+13*tight,54+18*tight+8*pinch))
        let closed1=p(42+14*tight,54+13*loose-23*tight-12*pinch)
        let closed2=p(105,67+14*loose-29*tight-6*pinch)
        let u1=mix(p(50,(left ? -5:-15)+20*worry+3*pinch),closed1)
        let u2=mix(p(124,(left ? -1:-11)+30*pinch+3*worry),closed2)
        let l1=mix(p(18,86+6*worry),closed1)
        let l2=mix(p(121,94+7*pinch),closed2)
        let openness=1-b
        let lash=0x26131d
        if openness>0 {
            g.saveGState()
            g.move(to:outer)
            g.addCurve(to:inner,control1:u1,control2:u2)
            g.addCurve(to:outer,control1:l2,control2:l1)
            g.clip()
            g.setFillColor(ink(0xfffbf8));g.fill(CGRect(x:0,y:-12,width:165,height:112))
            iris(g,left:left,look:m.look,scowl:scowl)
            g.setStrokeColor(ink(0x381831,0.21))
            g.setLineWidth(35*openness)
            g.move(to:outer);g.addCurve(to:inner,control1:u1,control2:u2);g.strokePath()
            g.move(to:outer)
            g.addCurve(to:inner,control1:l1,control2:l2)
            g.addCurve(to:outer,control1:offset(l2,-4,7*openness),control2:offset(l1,23,-5*openness))
            g.setFillColor(ink(0xc2343e));g.fillPath()
            g.restoreGState()
            g.move(to:outer);g.addCurve(to:inner,control1:l1,control2:l2)
            g.addCurve(to:outer,control1:offset(l2,0,6*openness),control2:offset(l1,0,2*openness))
            g.setFillColor(ink(lash,openness));g.fillPath()
            for t in [0.42,0.56,0.70] {
                let s=1-t
                let x=s*s*s*outer.x+3*s*s*t*l1.x+3*s*t*t*l2.x+t*t*t*inner.x
                let y=s*s*s*outer.y+3*s*s*t*l1.y+3*s*t*t*l2.y+t*t*t*inner.y
                g.move(to:p(x-8,y-1));g.addLine(to:p(x,y+9*openness))
                g.addLine(to:p(x+8,y+1));g.closePath()
                g.setFillColor(ink(lash,openness));g.fillPath()
            }
        }
        // A sleepy lid rests on the lower rim. A smile / yawn pushes the
        // cheek upward. Both margins meet exactly in a blink.
        g.setFillColor(ink(lash))
        g.move(to:offset(outer,-3,0))
        g.addCurve(to:offset(inner,3,1),control1:offset(u1,0,-10),control2:offset(u2,0,-10))
        g.addCurve(to:offset(outer,-3,0),control1:offset(u2,-4,2),control2:offset(u1,0,11))
        g.fillPath()
        let wing=b*(1-tight)*(1-0.32*loose)
        let lift=8*wing-9*tight
        g.move(to:offset(outer,-8,-5+16*wing))
        g.addQuadCurve(to:offset(outer,29,lift),control:offset(outer,6,8+lift))
        g.addQuadCurve(to:offset(outer,-8,-5+16*wing),control:offset(outer,8,-2+lift))
        g.fillPath()
        g.move(to:offset(outer,4,-10+28*wing))
        g.addQuadCurve(to:offset(outer,31,lift),control:offset(outer,15,5+lift))
        g.addQuadCurve(to:offset(outer,4,-10+28*wing),control:offset(outer,15,-5+lift))
        g.fillPath()

        // Follow the lash with a shorter, finer fold that never cuts through
        // it, even when the cheeks lift during a yawn.
        let a=offset(outer,19,-14-7*tight+7*wing)
        let z=offset(inner,-16,-17-5*tight+5*wing)
        g.move(to:a)
        g.addCurve(to:z,control1:offset(u1,10,-13),control2:offset(u2,-9,-19))
        g.addCurve(to:a,control1:offset(u2,-9,-15),control2:offset(u1,10,-9))
        g.setFillColor(ink(0xb6615b,0.65));g.fillPath()
        if pressure>0 {
            let y=27*scowl-22*worry-8*m.yawn
            let rise=left ? -56.0 : -63.0
            let start=p(left ? 43:12,rise+(left ? 14:21)*pressure+21*worry)
            let mid=p(left ? 91:51,rise-4+12*pressure+15*worry)
            let end=p(128,rise+13+31*pressure+y)
            brush(start,mid,end,4.5+2.5*pressure,0x642431,min(1,pressure*8))
        }
    }
    private func ornament(_ g:CGContext,_ p:PetPose,_ m:Motion) {
        guard let a=p.routine else{return}
        if a == .sneeze {
            sneezeBreath(g,p.phase)
            return
        }
        if a == .butterfly {
            Butterfly.draw(g,phase:p.phase,candy:m.candyCenter,opacity:1)
            return
        }
        g.saveGState();defer{g.restoreGState()}
        g.setAlpha(p.intensity)
        let t=p.phase
        if a == .pat {hearts(g,p)}
        if a == .stars {meteors(g,p)}
        if a == .cheer || a == .shy {
            for n in 0..<(a == .shy ? 4:11) {
                let u=(t*1.7+Double(n)*0.38).truncatingRemainder(dividingBy:1)
                let x=Double(n%2==0 ? 64:953)+sin(Double(n)*5+u*6)*64
                let y=Double((n*223)%985)+((a == .stars ? u:1-u)*255)-100
                g.saveGState();g.translateBy(x:x,y:y);g.rotate(by:u*1.2)
                g.setFillColor(ink(n%3==0 ? 0xf16779:n%3==1 ? 0xf6bc50:0x83ddca))
                let r=Double(22+n%4*5)*sin(u * .pi)
                for k in 0...8 {
                    let angle=Double(k)*Double.pi/4,rad=k%2==0 ? r:r*0.34
                    let q=CGPoint(x:cos(angle)*rad,y:sin(angle)*rad)
                    if k==0 {g.move(to:q)} else {g.addLine(to:q)}
                };g.fillPath();g.restoreGState()
            }
        }
        if a == .sleepy || a.isWake {
            let rest=m.sleepy * (a == .sleepy ? p.smooth((t*Nap.duration-2.15)/0.46):1)
            for n in 0...1 {
                let cycle=(p.time-0.94*Double(n))/4.5
                let u=(cycle-floor(cycle))*4.5/2.05
                guard u>0 && u<1 && rest>0 else {continue}
                g.setAlpha(sin(.pi*u)*rest*0.90)
                let attr:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:53+u*25,weight:.semibold),.foregroundColor:NSColor(calibratedRed:0.45,green:0.26,blue:0.46,alpha:1),.strokeColor:NSColor.white,.strokeWidth:-6]
                ("z" as NSString).draw(at:.init(x:910+u*82-761*m.bed,y:348-u*246+349*m.bed),withAttributes:attr)
            }
        }
        let glyph:[Routine:String]=[.music:"♫"]
        if let s=glyph[a] {
            let attr:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:99,weight:.black),.foregroundColor:NSColor(calibratedRed:0.8,green:0.18,blue:0.31,alpha:1),.strokeColor:NSColor.white,.strokeWidth:-4]
            (s as NSString).draw(at:CGPoint(x:855,y:123+sin(t*17)*27),withAttributes:attr)
        }
    }

    // Two short, tapered exhalation strokes. They follow the impulse, then
    // disperse independently of the hand rather than sticking to the face.
    private func sneezeBreath(_ g: CGContext, _ phase: Double) {
        for i in 0..<2 {
            let t=(phase-0.445-0.036*Double(i))/0.19
            guard t>0 && t<1 else { continue }
            g.saveGState()
            let r=1-pow(1-t,2.4)
            g.translateBy(x:434-303*r,y:559+165*r+Double(i)*41)
            g.rotate(by:i == 0 ? -0.45:-0.77)
            g.scaleBy(x:(i == 0 ? 0.84:0.53)*sin(.pi*t),y:0.81*sin(.pi*t))
            g.setAlpha(min(1,4*t,3.2*(1-t)))
            g.setFillColor(ink(0xfffcf4))
            g.setStrokeColor(ink(0xdb6a78))
            g.setLineWidth(4)
            g.setLineJoin(.round)
            g.move(to:CGPoint(x:88,y:1))
            g.addCurve(to:CGPoint(x:-71,y:-17),control1:CGPoint(x:58,y:7),control2:CGPoint(x:-33,y:-5))
            g.addCurve(to:CGPoint(x:-63,y:12),control1:CGPoint(x:-97,y:-22),control2:CGPoint(x:-103,y:14))
            g.addQuadCurve(to:CGPoint(x:88,y:1),control:CGPoint(x:5,y:19))
            g.drawPath(using:.fillStroke)
            g.restoreGState()
        }
    }
}
