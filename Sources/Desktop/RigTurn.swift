import AppKit

/// A short turn about the base of the skull. The two measured three-quarter
/// views share a set of sockets. The signed distance of each landmark from
/// the centreline and its depth are recovered from the two projections.
/// The arc is only rasterised between the two holds. Hair below the shoulders,
/// the neck, the candy and both arms retain their own joints throughout.
@MainActor enum HeadTurn {
    private typealias UV=SIMD2<Float>
    private typealias Pixel=SIMD4<UInt8>
    private typealias RGBA=SIMD4<Float>
    private static let width=824, height=892, x0=96, y0 = -52
    private static let mirror=Float(Motion.collar.x*2)
    // Horizontal sections follow the headband, brow, lids, cheeks and chin.
    // Correspondences are anatomical, so the two eyes remain separate even
    // as the near and far temples exchange depth.
    private static let rows:[[UV]] = [
        [100,184,304,389,445,520,591,680,740,790,820,865,916].map{UV(Float($0),-48)},
        [UV(100,49),UV(184,49),UV(298,49),UV(405,49),UV(466,53),UV(518,49),UV(593,61),UV(708,91),UV(794,113),UV(805,113),UV(833,116),UV(874,119),UV(916,123)],
        [UV(100,112),UV(193,112),UV(300,112),UV(406,128),UV(446,112),UV(471,101),UV(578,94),UV(732,150),UV(761,157),UV(789,157),UV(821,160),UV(874,154),UV(916,155)],
        [UV(100,180),UV(203,180),UV(303,190),UV(417,161),UV(441,149),UV(472,140),UV(574,136),UV(712,176),UV(744,194),UV(769,203),UV(829,217),UV(873,215),UV(916,215)],
        [UV(100,264),UV(205,264),UV(294,267),UV(352,279),UV(450,273),UV(514,268),UV(579,265),UV(638,286),UV(685,291),UV(749,295),UV(818,294),UV(872,294),UV(916,294)],
        [UV(100,364),UV(201,360),UV(303,357),UV(370,365),UV(445,363),UV(524,389),UV(575,401),UV(623,412),UV(666,398),UV(741,406),UV(818,390),UV(862,395),UV(916,392)],
        [UV(100,420),UV(202,420),UV(302,426),UV(377,409),UV(447,403),UV(508,415),UV(587,439),UV(627,439),UV(660,435),UV(732,440),UV(809,446),UV(869,448),UV(916,448)],
        [UV(100,487),UV(208,481),UV(335,483),UV(386,454),UV(443,444),UV(580,481),UV(595,481),UV(610,481),UV(655,468),UV(720,478),UV(808,491),UV(872,490),UV(916,490)],
        [UV(100,542),UV(205,535),UV(343,516),UV(397,512),UV(450,509),UV(502,506),UV(547,511),UV(591,520),UV(655,513),UV(708,515),UV(804,550),UV(872,545),UV(916,545)],
        [UV(100,600),UV(210,599),UV(358,569),UV(402,536),UV(452,564),UV(511,539),UV(540,552),UV(577,548),UV(647,577),UV(696,546),UV(796,596),UV(872,600),UV(916,600)],
        [UV(100,647),UV(218,653),UV(348,637),UV(409,603),UV(456,599),UV(509,582),UV(561,588),UV(604,585),UV(655,607),UV(667,605),UV(810,651),UV(872,651),UV(916,651)],
        [100,190,297,367,414,462,508,554,602,649,719,826,916].map{UV(Float($0),680)},
        [100,190,297,367,414,462,508,554,602,649,719,826,916].map{UV(Float($0),836)}
    ]
    private struct Vertex {
        let pos:UV, a:UV, b:UV
        let exposure:Float
    }
    private static func surface(_ u:Float,_ scale:Float)->[Vertex] {
        let angle:Float=0.37, yaw=angle*(1-2*u)
        let lateral=cos(yaw)/cos(angle), depth=sin(yaw)/sin(angle)
        let origin=UV(Float(x0),Float(y0))
        var result=[Vertex]()
        for row in rows {
            for j in row.indices {
                let a=row[j], b=row[row.count-1-j]
                let right=UV(mirror-b.x,b.y)
                let side=(a.x-right.x)*0.5
                let z=(a.x+right.x-mirror)*0.5
                // The crown stays round. Cheeks and lids foreshorten more
                // than the silhouette as the nose moves through the front.
                let radius=max(0,1-abs(z)/328)
                let x=mirror*0.5+z*(1+(lateral-1)*radius)+side*depth
                let y=(a.y+right.y)*0.5+(a.y-right.y)*0.5*depth
                // Turn the visible meridian across the surface. Keep the
                // fringe and hairline opaque instead of dissolving between
                // the near and far contours over the whole forehead.
                let sideWeight=min(1,max(-1,z/202)) * min(1,max(0.43,y/210))
                let q=min(1,max(0,0.5+(u-0.5+sideWeight*0.35)/0.15))
                result.append(Vertex(pos:(UV(x,y)-origin)*scale,a:a-origin,b:b-origin,exposure:q*q*(3-2*q)))
            }
        }
        return result
    }
    private static func buffer(_ w:Int,_ h:Int)->CGContext {
        CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                  space:CGColorSpace(name:CGColorSpace.sRGB)!,
                  bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
    }
    @inline(__always) private static func sample(_ map:UnsafePointer<Pixel>,_ uv:UV)->RGBA {
        let x=Int(uv.x),y=Int(uv.y)
        let s=uv.x-Float(x),t=uv.y-Float(y)
        let p=map+y*width+x
        let a=RGBA(p[0]),b=RGBA(p[width])
        return (a+(RGBA(p[1])-a)*s)*(1-t)+(b+(RGBA(p[width+1])-b)*s)*t
    }
    private static func triangle(_ a:Vertex,_ b:Vertex,_ c:Vertex,_ main:UnsafePointer<Pixel>,_ other:UnsafePointer<Pixel>,
                                 _ dst:UnsafeMutablePointer<Pixel>,_ stride:Int,_ lines:Int) {
        let u=b.pos-a.pos,v=c.pos-a.pos
        let det=u.x*v.y-u.y*v.x
        guard abs(det)>0.001 else {return}
        let du=UV(v.y,-u.y)/det, dv=UV(-v.x,u.x)/det
        let x0=max(0,Int(min(a.pos.x,b.pos.x,c.pos.x)))
        let x1=min(stride,Int(max(a.pos.x,b.pos.x,c.pos.x))+1)
        let y0=max(0,Int(min(a.pos.y,b.pos.y,c.pos.y)))
        let y1=min(lines,Int(max(a.pos.y,b.pos.y,c.pos.y))+1)
        guard x0<x1,y0<y1 else {return}
        for y in y0..<y1 {
            let k=dv*(Float(y)+0.5-a.pos.y)
            for x in x0..<x1 {
                let f=k+du*(Float(x)+0.5-a.pos.x)
                if f.x < -0.00001 || f.y < -0.00001 || f.x+f.y>1.00001 {continue}
                let r=1-f.x-f.y
                let mix=a.exposure*r+b.exposure*f.x+c.exposure*f.y
                var value=RGBA.zero
                if mix<1 {value=sample(main,a.a*r+b.a*f.x+c.a*f.y-UV(repeating:0.5))*(1-mix)}
                if mix>0 {value+=sample(other,a.b*r+b.b*f.x+c.b*f.y-UV(repeating:0.5))*mix}
                dst[y*stride+x]=Pixel(value+RGBA(repeating:0.5))
            }
        }
    }
    static func draw(_ g:CGContext,_ motion:Motion,_ paint:(CGContext,Motion)->Void) {
        guard motion.turn>0.0001 else {paint(g,motion);return}
        var reflected=motion
        reflected.look.x = -motion.look.x
        if motion.turn>=0.9999 {
            g.saveGState();g.translateBy(x:Motion.collar.x*2,y:0);g.scaleBy(x:-1,y:1)
            paint(g,reflected)
            g.restoreGState()
            return
        }
        func view(_ m:Motion)->CGContext {
            let ctx=buffer(width,height)
            ctx.translateBy(x:CGFloat(-x0),y:CGFloat(height+y0));ctx.scaleBy(x:1,y:-1)
            ctx.interpolationQuality = .medium
            paint(ctx,m)
            return ctx
        }
        let scale=min(1,max(0.25,ceil(hypot(g.ctm.a,g.ctm.b)*4)/4))
        let s=Int(CGFloat(width)*scale),h=Int(CGFloat(height)*scale)
        let dst=buffer(s,h),left=view(motion),right=view(reflected)
        let vertices=surface(Float(motion.turn),Float(scale))
        let n=rows[0].count
        let p=dst.data!.assumingMemoryBound(to:Pixel.self)
        let l=left.data!.assumingMemoryBound(to:Pixel.self),r=right.data!.assumingMemoryBound(to:Pixel.self)
        withExtendedLifetime((left,right)) {
            for y in 1..<rows.count {
                for x in 1..<n {
                    let i=y*n+x
                    let tl=vertices[i-n-1],tr=vertices[i-n],bl=vertices[i-1],br=vertices[i]
                    triangle(tl,tr,br,l,r,p,s,h)
                    triangle(tl,br,bl,l,r,p,s,h)
                }
            }
        }
        // The outer hair is a rounded shell. Preserve a single ink line at
        // the tangent, where the visible surface switches between temples.
        let t=motion.turn
        let radius=min(1,max(0,(min(t,1-t)-0.10)/0.12))
        let cover=radius*radius*(3-2*radius)*(1-motion.earphones)
        let center=519-22*t
        func dome(_ inset:Double)->CGMutablePath {
            let p=CGMutablePath()
            p.move(to:.init(x:center-309,y:322))
            p.addCurve(to:.init(x:center,y:12+inset),control1:.init(x:center-294,y:141+inset),control2:.init(x:center-195,y:12+inset))
            p.addCurve(to:.init(x:center+309,y:322),control1:.init(x:center+195,y:12+inset),control2:.init(x:center+294,y:141+inset))
            return p
        }
        let projected=dst.makeImage()!
        g.saveGState()
        if cover>0.0001 {
            let p=dome(-2-103*(1-cover))
            p.addLine(to:.init(x:924,y:620));p.addLine(to:.init(x:924,y:850))
            p.addLine(to:.init(x:93,y:850));p.addLine(to:.init(x:93,y:620))
            g.addPath(p);g.clip()
            g.saveGState();g.setAlpha(cover);g.addPath(dome(0))
            g.setFillColor(CGColor(srgbRed:1,green:0.69,blue:0.73,alpha:1));g.fillPath()
            g.restoreGState()
        }
        g.saveGState();g.translateBy(x:CGFloat(x0),y:CGFloat(height+y0));g.scaleBy(x:1,y:-1)
        g.draw(projected,in:CGRect(x:0,y:0,width:width,height:height))
        g.restoreGState()
        if cover>0.0001 {
            g.setAlpha(cover);g.beginTransparencyLayer(auxiliaryInfo:nil)
            // Taper the edge light to nothing at the temples. The two
            // horn tips are in front of this contour even at mid-turn.
            let outer=dome(0)
            outer.addCurve(to:.init(x:center,y:57),control1:.init(x:center+300,y:153),control2:.init(x:center+155,y:57))
            outer.addCurve(to:.init(x:center-309,y:322),control1:.init(x:center-155,y:57),control2:.init(x:center-300,y:153))
            g.addPath(outer);g.setFillColor(CGColor(srgbRed:1,green:0.73,blue:0.76,alpha:1));g.fillPath()
            g.setLineWidth(7);g.setStrokeColor(CGColor(srgbRed:1,green:0.95,blue:0.94,alpha:1))
            g.addPath(dome(6));g.strokePath()
            g.setLineWidth(5);g.setStrokeColor(CGColor(srgbRed:0.28,green:0.09,blue:0.15,alpha:1))
            g.addPath(dome(0));g.strokePath()
            g.endTransparencyLayer()
            // Both horn silhouettes are sampled in their own projected
            // coordinates. Protect them from the crown stroke.
            let pts=vertices.map { v in CGPoint(x:CGFloat(v.pos.x)/scale+CGFloat(x0),y:CGFloat(v.pos.y)/scale+CGFloat(y0)) }
            g.saveGState()
            for col in [4,8] {
                let apex=pts[n+col], base=pts[3*n+col]
                let dx=base.x-apex.x,dy=base.y-apex.y
                let horn=CGMutablePath()
                horn.move(to:.init(x:apex.x-7,y:apex.y-7))
                horn.addLine(to:.init(x:apex.x+7,y:apex.y-7))
                horn.addCurve(to:.init(x:base.x+8,y:base.y+8),
                    control1:.init(x:apex.x+36+dx/3,y:apex.y+dy/3),control2:.init(x:base.x+39,y:base.y-dy/3))
                horn.addLine(to:.init(x:base.x-8,y:base.y+8))
                horn.addCurve(to:.init(x:apex.x-7,y:apex.y-7),
                    control1:.init(x:base.x-39,y:base.y-dy/3),control2:.init(x:apex.x-36+dx/3,y:apex.y+dy/3))
                g.addPath(horn)
            }
            g.clip()
            g.translateBy(x:CGFloat(x0),y:CGFloat(height+y0));g.scaleBy(x:1,y:-1)
            g.draw(projected,in:CGRect(x:0,y:0,width:width,height:height))
            g.restoreGState()
        }
        g.restoreGState()
    }
}
