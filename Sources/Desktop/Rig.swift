import AppKit

// Registration points are measured on Art/Style-Study-01/B-anime.png, y down.
// A joint carries everything distal to it. In particular, the hand and stick
// have a shared transform. Only the surface of the candy can rotate independently.
extension Motion {
    private func around(_ x:CGFloat,_ y:CGFloat,_ angle:CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX:x,y:y).rotated(by:angle).translatedBy(x:-x,y:-y)
    }
    // One socket measured at the underside of the jaw. Skull and collar
    // share this point in all poses. Neither has an independent scale.
    static let collar=CGPoint(x:508,y:578)
    var trunk:CGAffineTransform {
        around(540,991,roll).concatenating(.init(translationX:hipsX,y:hipsY+ribOffset))
    }
    var skull:CGAffineTransform {
        around(Self.collar.x,Self.collar.y,headTilt).concatenating(trunk)
    }
    var shoulderR:CGAffineTransform {
        around(604,657,rightArm).concatenating(.init(translationX:18*min(0,heading)+26*max(0,heading),y:0))
    }
    var shoulderL:CGAffineTransform {
        around(401,655,leftArm).concatenating(.init(translationX:18*max(0,heading),y:0))
    }
    // Between the two side views the forearm points toward the camera.
    // Project its length along the bone only. The wrist follows the end of
    // the projected cuff without flattening the hand or the round candy.
    private var reachLoss:CGFloat {
        guard heading<0 && heading > -1 else {return 0}
        let q=sin(.pi*heading)
        return 0.41*q*q
    }
    var cuffProjection:CGAffineTransform {
        let turn=around(675,766,rightElbow)
        guard reachLoss>0 else {return turn}
        let angle=atan2(-54.0 as CGFloat,86.0)
        return turn.translatedBy(x:675,y:766).rotated(by:angle).scaledBy(x:1-reachLoss,y:1)
                   .rotated(by:-angle).translatedBy(x:-675,y:-766)
    }
    var elbowR:CGAffineTransform {
        around(675,766,rightElbow).translatedBy(x:-86*reachLoss,y:54*reachLoss)
    }
    var gripInset:CGFloat {
        let side=min(1,abs(heading+0.34)/0.32)
        return 22.5*(1-side*side*(3-2*side))
    }
    var palmR:CGAffineTransform {
        var turn=around(761,712,wrist)
        if heading < -0.34 {
            // Turn to the other surface of the gripping hand about the
            // wrist–candy axis. Both ends of the stick stay registered.
            turn=turn.translatedBy(x:761,y:712).rotated(by:-2*atan2(20.0 as CGFloat,131.0))
                     .scaledBy(x:-1,y:1).translatedBy(x:-761,y:-712)
        }
        return turn
    }
    var candyCenter:CGPoint {
        CGPoint(x:741,y:581).applying(palmR).applying(elbowR).applying(shoulderR).applying(trunk)
    }
}

// Project a two-link leg in the plane of travel. The hip lane narrows
// when she turns and the knee always bends towards the leading shoe.
struct StrideLeg {
    static let segment=204.0
    let hip,knee,ankle:CGPoint
    init(side:Double,foot f:Footfall,m:Motion) {
        let left=side<0, t=f.forward, d=f.bearing
        hip=CGPoint(x:542+side*(76-39*t)+m.hipsX,y:977+m.hipsY)
        ankle=CGPoint(x:(left ? 378:635)*(1-t)+(542+side*39)*t+f.travel,
                          y:1320-f.lift)
        let dx=ankle.x-hip.x,dy=ankle.y-hip.y
        let length=hypot(dx,dy)
        let bend=sqrt(max(0,Self.segment*Self.segment-length*length/4))/max(1,length)
        knee=CGPoint(x:(left ? 445:619)*(1-t)+(hip.x+dx/2)*t+d*dy*bend,
                         y:(hip.y+dy*0.42)*(1-t)+(hip.y+dy/2)*t-d*dx*bend)
    }
}

@MainActor final class Rig {
    private struct Layer {
        let image: CGImage
        let rect: CGRect
        func draw(_ g:CGContext) {
            g.saveGState()
            g.translateBy(x:rect.minX,y:rect.maxY)
            g.scaleBy(x:1,y:-1)
            g.draw(image,in:CGRect(origin:.zero,size:rect.size))
            g.restoreGState()
        }
    }
    private let hair, head, coat, sleeveL, cuffL, fist, sleeveR, cuffR, hand, bootL, bootR:Layer
    nonisolated private static func ink(_ rgb:Int, _ alpha:Double=1)->CGColor {
        CGColor(srgbRed:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:alpha)
    }
    nonisolated private static func path(_ lines:[[CGFloat]])->CGPath {
        let p=CGMutablePath()
        for v in lines {
            let end=CGPoint(x:v[v.count-2],y:v.last!)
            switch v.count {
            case 6:p.addCurve(to:end,control1:.init(x:v[0],y:v[1]),control2:.init(x:v[2],y:v[3]))
            case 4:p.addQuadCurve(to:end,control:.init(x:v[0],y:v[1]))
            default:if p.isEmpty {p.move(to:end)} else {p.addLine(to:end)}
            }
        }
        p.closeSubpath()
        return p
    }
    init(_ image:CGImage) {
        // Pre-cut once at source resolution, including overlap behind pivots.
        // Cropping the atlases here avoids resampling a full portrait per joint.
        func cut(_ outline:[[CGFloat]], finish:((CGContext)->Void)?=nil)->Layer {
            let path=Self.path(outline)
            let box=path.boundingBoxOfPath.insetBy(dx:-2,dy:-2).integral
            let g=CGContext(data:nil,width:Int(box.width),height:Int(box.height),bitsPerComponent:8,bytesPerRow:0,
                 space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
            g.translateBy(x:-box.minX,y:box.maxY); g.scaleBy(x:1,y:-1)
            g.addPath(path);g.clip()
            g.saveGState()
            g.translateBy(x:0,y:1478);g.scaleBy(x:1,y:-1)
            g.draw(image,in:CGRect(x:0,y:0,width:1064,height:1478))
            g.restoreGState()
            finish?(g)
            return Layer(image:g.makeImage()!,rect:box)
        }
        hair=cut([[188,447],[257,347,324,310,461,317],[712,270,779,296,818,359],[847,436,862,506,864,523],
                  [908,708],[897,1084],[772,1084],[736,1027,758,1010,749,971],
                  [743,1020,741,1032,715,1036],[722,1002,688,950,652,917],
                  [416,915],[363,962,371,1003,347,1028],[351,1002,344,992,321,960],
                  [320,1013,305,1030,287,1043],[260,1086],[91,1086],[93,699]]) { g in
            // The same plate stays behind the moving arms, jaw and collar.
            // Preserve the outer strands and continue the inner shadow to the hem.
            let mask=Self.path([[272,354],[529,261],[764,351],[814,424,775,488,818,653],[840,807,807,834,790,923],[781,842,776,814,766,802],[749,926,774,1021,742,1032],[298,1057],
                               [329,981,268,898,281,775],[285,701,329,657,316,515],
                               [276,483,259,446,272,354]])
            g.saveGState()
            g.addPath(mask);g.clip()
            let colors=[0xfa97a3,0xc25068,0x91324b,0xb5475c,0x973851,0xe7788d,0xffabb3].map{Self.ink($0)} as CFArray
            let grad=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors,locations:[0,0.17,0.36,0.59,0.81,0.92,1])!
            g.drawLinearGradient(grad,start:.init(x:269,y:700),end:.init(x:822,y:670),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
            for line in [
                [[282,468],[304,652,271,848,336,1005],[308,869,355,573,370,425]],
                [[350,481],[411,653,356,959,346,1001],[424,910,452,544,401,492]],
                [[663,441],[712,642,671,884,730,1005],[704,884,775,628,704,390]],
                [[724,471],[755,611,805,782,774,901],[829,787,775,581,756,461]]
            ] as [[[CGFloat]]] {
                g.setFillColor(Self.ink(0x6f1735,0.32));g.addPath(Self.path(line));g.fillPath()
            }
            g.setFillColor(Self.ink(0xffb9be,0.71))
            g.addPath(Self.path([[760,384],[760,639,856,800,788,952],[885,780,805,657,782,400]]));g.fillPath()
            g.restoreGState()
            // Trace the two inside ends of the locks against transparency.
            g.setStrokeColor(Self.ink(0x541e36));g.setLineWidth(6)
            g.move(to:.init(x:759,y:1037))
            g.addCurve(to:.init(x:749,y:971),control1:.init(x:745,y:1019),control2:.init(x:751,y:991))
            g.addCurve(to:.init(x:715,y:1036),control1:.init(x:743,y:1020),control2:.init(x:741,y:1032))
            g.move(to:.init(x:347,y:1028))
            g.addCurve(to:.init(x:321,y:960),control1:.init(x:351,y:1002),control2:.init(x:344,y:992))
            g.addCurve(to:.init(x:287,y:1043),control1:.init(x:320,y:1013),control2:.init(x:305,y:1030))
            g.strokePath()
        }
        // The leading lock overlaps the epaulet and moves with the head.
        head=cut([[134,0],[885,0],[855,380],[833,469,829,492,808,513],[806,481,792,411,789,356],[778,465,760,502,734,522],[748,448],[721,489,716,532,692,551],
                  [637,599,510,609,402,538],
                  [400,585,413,617,432,649],[451,696,482,785,454,822],
                  [460,777,430,722,420,690],[426,758,414,778,390,777],[431,756,417,675,383,612],
                  [370,586,346,546,336,508],[296,499,275,475,272,439],
                  [253,468,229,523,201,568],[219,481,219,426,214,396],[191,449]]) { g in
            g.setLineWidth(8);g.setStrokeColor(Self.ink(0x23131d))
            g.move(to:.init(x:695,y:549))
            g.addCurve(to:.init(x:402,y:537),control1:.init(x:637,y:599),control2:.init(x:510,y:609))
            g.strokePath()
        }
        coat=cut([[376,633],[423,605],[458,595],[468,519],[543,519],[552,599],[606,618],[626,686],[655,792],[675,843],
                  [715,917,733,965,746,1016],[692,1037,604,1057,496,1055],[415,1051,339,1021],[370,941,406,884],[428,847],
                  [432,796],[395,724],[389,680]]) { g in
            func fill(_ points:[[CGFloat]],_ rgb:Int) {g.setFillColor(Self.ink(rgb));g.addPath(Self.path(points));g.fillPath()}
            func line(_ points:[[CGFloat]],_ color:Int, _ width:Double) {
                g.setStrokeColor(Self.ink(color));g.setLineWidth(width)
                g.move(to:CGPoint(x:points[0][0],y:points[0][1]))
                for v in points.dropFirst() {g.addLine(to:.init(x:v[0],y:v[1]))};g.strokePath()
            }
            fill([[455,577],[461,502],[552,509],[550,595],[529,612],[516,599]],0xefaf93)
            line([[465,535],[462,586],[516,599],[529,612],[546,592],[540,536]],0x30121c,5)
            fill([[379,634],[415,607],[446,682],[467,733,474,774,470,808],[411,823],[385,741]],0xab2d39)
            line([[368,656],[410,612],[426,611]],0x291220,6)
            fill([[403,614],[428,630,411,637,450,665],[445,690],[422,711]],0xc94b52)
            fill([[417,631],[443,693],[459,753],[443,740]],0x781a2a)
            fill([[411,843],[453,846],[470,859],[452,897],[406,900]],0xb42d37)
            fill([[418,866],[473,848],[464,893],[443,901],[396,895]],0xa22433)
            fill([[450,857],[479,854],[466,895],[460,897]],0xaf2734)
            fill([[413,870],[435,898,466,906,518,931],[492,926,436,908,406,889]],0x811929)
            fill([[415,814],[481,814],[474,858],[419,858]],0x392832)
            line([[416,857],[493,857]],0x26131c,5)
            line([[431,813],[505,811]],0x251824,5)
            line([[385,676],[398,699],[436,790],[428,810],[433,814],[425,848],[387,914]],0x1f1016,6)
            line([[621,675],[640,712],[644,759],[662,794],[657,805],[675,844]],0x2e1018,5)
        }
        sleeveL=cut([[283,755],[301,732,323,703,341,685],[339,679,339,668,343,664],
                      [355,661],[370,631,384,615,402,614],[425,675],[365,757],
                      [334,795,277,778,283,755]]) { g in
            g.setStrokeColor(Self.ink(0x230f19));g.setLineWidth(6)
            // Complete the shoulder under the lock of hair. The source
            // includes a sliver of pink there which otherwise lifts with it.
            g.setFillColor(Self.ink(0xad2f3b))
            g.addPath(Self.path([[389,605],[430,629],[425,684],[400,696],[385,671],[388,641]]));g.fillPath()
            g.move(to:.init(x:419,y:673))
            g.addQuadCurve(to:.init(x:356,y:762),control:.init(x:392,y:713));g.strokePath()
            g.move(to:.init(x:285,y:750));g.addQuadCurve(to:.init(x:340,y:686),control:.init(x:315,y:710))
            g.move(to:.init(x:352,y:668));g.addQuadCurve(to:.init(x:407,y:611),control:.init(x:384,y:613))
            g.strokePath()
        }
        cuffL=cut([[285,750],[300,735,322,738,349,749],[367,761,374,773,375,785],[388,804],
                   [393,803],[410,831],[393,837,382,856,365,868],[345,883,340,887,335,879],[302,811],
                   [294,782,277,767,285,750]]) { g in
            g.setLineWidth(5);g.setStrokeColor(Self.ink(0x311421))
            g.move(to:.init(x:366,y:868))
            g.addQuadCurve(to:.init(x:409,y:831),control:.init(x:389,y:840))
            g.strokePath()
        }
        fist=cut([[365,866],[386,844,402,832,410,831],[434,826,447,815,465,839],
                  [472,849,466,854,461,852],[468,862,460,873,455,871],
                  [456,880,450,883,445,883],[444,895,435,897,423,886],
                  [409,881,382,900,365,874]])
        sleeveR=cut([[594,620],[614,620,628,665,645,678],[667,714],[677,723],
                     [699,748,710,764,691,784],[661,791],[644,757],[617,683]]) { g in
            g.setStrokeColor(Self.ink(0x2b101a));g.setLineWidth(5)
            g.move(to:.init(x:597,y:626));g.addQuadCurve(to:.init(x:671,y:722),control:.init(x:615,y:635));g.strokePath()
            g.setFillColor(Self.ink(0xb6303f))
            g.addPath(Self.path([[592,652],[617,662],[642,701],[672,750],[657,764]]));g.fillPath()
            g.move(to:.init(x:614,y:678));g.addLine(to:.init(x:657,y:779));g.strokePath()
        }
        cuffR=cut([[645,762],[658,748,671,732,685,726],[714,707],[713,702],[741,684],
                   [775,712,792,747,785,764],[746,788],[741,785],[688,815,679,826,659,801],
                   [647,790,644,774,645,762]])
        // Contour follows the tangent of the stick and the outside knuckles.
        hand=cut([[741,548],[759,548,774,563,774,581],[774,593,767,603,757,610],
                  [769,638],[779,628,790,627,796,646],[804,645,810,654,808,664],
                  [814,668,812,678,814,685],[819,693,815,702,806,706],
                  [793,720,785,720,777,723],[765,734],[748,725,743,700,742,681],
                  [740,665,750,659,752,650],[750,638,752,631,757,636],[746,614],
                  [726,617,708,602,708,581],[708,563,723,548,741,548]])
        bootL=cut([[317,1212],[360,1211],[365,1223,412,1237,444,1236],[460,1242],[445,1288],
                   [416,1328],[459,1402],[460,1455],[317,1455]])
        bootR=cut([[546,1221],[588,1219],[593,1248,669,1239,681,1217],[699,1215],[697,1455],[540,1455]])
    }

    private func pivot(_ g:CGContext,_ x:CGFloat,_ y:CGFloat,_ a:CGFloat) {
        g.translateBy(x:x,y:y);g.rotate(by:a);g.translateBy(x:-x,y:-y)
    }
    // When the short sleeve crosses the chest its hidden shoulder cap
    // becomes visible. Continue the fabric around the joint under the hair.
    private func foldedSleeve(_ g: CGContext, _ m: Motion) {
        g.saveGState()
        defer { g.restoreGState() }
        g.concatenate(m.shoulderL)
        g.translateBy(x:401,y:655)
        g.rotate(by:atan2(102.0 as CGFloat,-76))
        g.setAlpha(m.cover)
        g.beginTransparencyLayer(auxiliaryInfo:nil)
        g.setLineJoin(.round)
        func patch(_ points:[[CGFloat]], _ fill:Int, border: Double = 0) {
            g.addPath(Self.path(points))
            g.setFillColor(Self.ink(fill));g.setStrokeColor(Self.ink(0x33141f))
            g.setLineWidth(border)
            g.drawPath(using:border>0 ? .fillStroke:.fill)
        }
        patch([[-31,-1],[-29,-33,0,-41,31,-36],[99,-33],[129,-32,154,-25,156,-2],
               [156,26,139,39,110,37],[50,37],[21,42,-34,37,-31,-1]],0xad2c38,border:5)
        patch([[-25,12],[6,26,46,24,72,20],[92,14],[79,24,98,26,131,21],
               [150,10],[144,31,128,35,110,34],[44,35],[0,36,-19,29,-25,12]],0x7e192a)
        patch([[6,-32],[38,-36,85,-27,110,-29],[68,-21],[55,-22,31,-19,26,-16]],0xcc464e)
        patch([[6,-28],[15,-33],[17,30],[6,33]],0x701c29)
        patch([[-2,-20],[8,-26],[18,-8],[15,14],[6,22],[1,8]],0xe79a31,border:3)
        patch([[0,-18],[7,-21],[11,-9],[6,10]],0xffdf86)
        g.endTransparencyLayer()
    }
    func draw(_ g:CGContext,pose p:PetPose, motion m:Motion, face:@escaping (CGContext,Motion)->Void) {
        func portrait() {
            HeadTurn.draw(g,m) { ctx, local in
                head.draw(ctx)
                face(ctx,local)
            }
        }
        if m.bed>0 {
            BedScene.draw(g,m,p) { figure(g,m,portrait:portrait) }
        } else {figure(g,m,portrait:portrait)}
    }
    private func figure(_ g:CGContext,_ m:Motion,portrait:()->Void) {
        g.saveGState()
        g.concatenate(m.skull)
        // Each long lock pivots at its own temple. Rotating both around the
        // centre of the skull tore the fine outer strands when she dozed.
        // The two passes overlap behind the torso, below the rigid head.
        let fall=m.hair*0.54-m.headTilt*0.48
        let fold=max(0,min(1,(m.bed-0.36)/0.62))
        let tuck=fold*fold*(3-2*fold)
        // Each tip pivots in towards the mattress. The far temple keeps
        // a curved lock over the pillow as the long strand tucks behind it.
        if tuck>0 {BedScene.pillowHair(g,tuck)}
        g.saveGState()
        g.clip(to:CGRect(x:-80,y:170,width:620,height:1020))
        pivot(g,188,447,fall-0.37*tuck)
        hair.draw(g)
        g.restoreGState()
        g.saveGState()
        g.clip(to:CGRect(x:531,y:170,width:620,height:1020))
        pivot(g,818,359,fall+0.47*tuck)
        hair.draw(g)
        g.restoreGState()
        g.restoreGState()
        for side in m.heading>0 ? [1.0,-1.0]:[-1.0,1.0] {drawLeg(g,side:side,foot:side<0 ? m.left:m.right,m:m)}
        g.saveGState()
        g.concatenate(m.trunk)
        // The near upper arm swings across the coat, while the far
        // elbow passes behind the waist. Keep the grip and stick visible.
        func freeArm() {
            g.saveGState()
            g.concatenate(m.shoulderL)
            g.setFillColor(Self.ink(0x95212c))
            if abs(m.heading)<0.2 {g.fillEllipse(in:.init(x:293,y:730,width:63,height:61))}
            pivot(g,325,757,m.leftElbow)
            // Keep the free hand in line with the forearm at full stretch.
            // The sleeve still occludes the wrist as it rotates underneath.
            g.saveGState()
            pivot(g,389,851,m.freeWrist)
            if m.palm > 0 {
                self.boardingHand(g, open:m.palm)
            } else if abs(m.heading)>0.25 {
                g.translateBy(x:389,y:851)
                if m.heading<0 {g.scaleBy(x:1,y:-1)}
                // The thumb folds over the fingers. A single closed contour
                // keeps the knuckles legible at the default desktop size.
                g.setLineJoin(.round);g.setLineCap(.round)
                g.setLineWidth(4);g.setStrokeColor(Self.ink(0x34141d))
                g.setFillColor(Self.ink(0xffecdf))
                g.addPath(Self.path([[-22,-23],[7,-21],[23,-24,25,-34,44,-30],
                        [60,-28,68,-18,66,-7],[71,2,69,10,63,14],
                        [61,22,56,26,50,26],[45,33,33,35,23,30],[5,23],[-22,22]]))
                g.drawPath(using:.fillStroke)
                g.setFillColor(Self.ink(0xf5bda8))
                g.addPath(Self.path([[-19,-19],[13,-20],[1,-7,2,8,12,21],
                        [36,31,39,28,47,26],[42,33,31,32,23,28],[4,21],[-20,20]]));g.fillPath()
                g.setLineWidth(2.7);g.setStrokeColor(Self.ink(0x70332f))
                g.move(to:.init(x:66,y:-7));g.addQuadCurve(to:.init(x:46,y:-16),control:.init(x:61,y:-15))
                g.move(to:.init(x:63,y:14));g.addQuadCurve(to:.init(x:46,y:3),control:.init(x:57,y:6))
                g.move(to:.init(x:50,y:26));g.addQuadCurve(to:.init(x:39,y:17),control:.init(x:47,y:21))
                g.strokePath()
            } else {
                g.setFillColor(Self.ink(0xf8cdb5))
                g.fillEllipse(in:.init(x:368,y:830,width:44,height:44))
                fist.draw(g)
            }
            g.restoreGState()
            cuffL.draw(g)
            g.restoreGState()
        }
        func candySleeve() {
            g.saveGState()
            g.concatenate(m.shoulderR)
            g.setFillColor(Self.ink(0xa12631))
            if abs(m.heading)<0.2 {g.fillEllipse(in:.init(x:645,y:735,width:61,height:60))}
            g.concatenate(m.cuffProjection)
            cuffR.draw(g)
            g.restoreGState()
        }
        if m.cover < 1 {
            g.saveGState();g.concatenate(m.shoulderL)
            g.setAlpha(1-m.cover);sleeveL.draw(g);g.restoreGState()
        }
        g.saveGState();g.concatenate(m.shoulderR)
        if m.heading>0 {
            g.setAlpha(min(1,m.heading*4))
            g.setLineCap(.round)
            for (color,width) in [(0x30131e,65.0),(0x9d2535,57.0)] {
                g.setStrokeColor(Self.ink(color));g.setLineWidth(width)
                g.move(to:CGPoint(x:604,y:657));g.addLine(to:CGPoint(x:673,y:764));g.strokePath()
            }
            g.setAlpha(1)
        }
        if m.bed>0 {
            // The rotated far sleeve disappears under the epaulet.
            g.clip(to:CGRect(x:535,y:610+32*min(1,m.bed*1.6),width:225,height:244))
        }
        if m.heading<0.25 {sleeveR.draw(g)}
        g.restoreGState()
        let leftNear=min(1,2*max(0,m.heading))
        let rightNear=min(1,2*max(0,-m.heading))
        if rightNear>0 {freeArm()}
        if leftNear>0 {candySleeve()}
        coat.draw(g)
        if leftNear>0 {
            g.saveGState();g.concatenate(m.shoulderL)
            g.setAlpha(leftNear);sleeveL.draw(g);g.restoreGState()
        }
        if m.cover>0 {foldedSleeve(g,m)}
        if rightNear>0 {
            g.saveGState();g.concatenate(m.shoulderR)
            g.setAlpha(rightNear)
            g.setLineCap(.round)
            for (ink,width) in [(0x30131e,73.0),(0xa12532,65.0),(0xc93846,41.0)] {
                g.setStrokeColor(Self.ink(ink));g.setLineWidth(width)
                g.move(to:CGPoint(x:604,y:657));g.addLine(to:CGPoint(x:675,y:766));g.strokePath()
            }
            g.setFillColor(Self.ink(0xefaf48));g.setStrokeColor(Self.ink(0x371229))
            g.setLineWidth(3)
            g.addPath(Self.path([[578,662],[609,635],[614,644],[582,670]]))
            g.drawPath(using:.fillStroke)
            g.restoreGState()
        }
        g.restoreGState()
        g.saveGState()
        g.concatenate(m.skull)
        portrait()
        g.restoreGState()
        g.saveGState()
        g.concatenate(m.trunk)
        if rightNear<1 {
            g.saveGState();g.setAlpha(1-rightNear);freeArm();g.restoreGState()
        }
        if leftNear<1 {
            g.saveGState();g.setAlpha(1-leftNear);candySleeve();g.restoreGState()
        }
        g.saveGState()
        g.concatenate(m.shoulderR)
        g.concatenate(m.elbowR)
        g.concatenate(m.palmR)
        g.saveGState()
        if m.gripInset>0 {
            // The knuckles pass in front of the stick as the palm turns.
            // Keep the sugar registered while the grip crosses the shaft.
            let dx=m.gripInset,dy=dx*20/131
            g.setLineCap(.round)
            for (color,width) in [(0x321823,13.0),(0xffefe3,7.0)] {
                g.setLineWidth(width);g.setStrokeColor(Self.ink(color))
                g.move(to:.init(x:741,y:581));g.addLine(to:.init(x:768-dx,y:654+dy));g.strokePath()
            }
            g.saveGState()
            g.addEllipse(in:CGRect(x:709,y:549,width:64,height:64));g.clip()
            hand.draw(g)
            g.restoreGState()
            g.translateBy(x:-dx,y:dy)
            g.clip(to:CGRect(x:726,y:632,width:112,height:112))
        }
        hand.draw(g)
        g.setLineWidth(3);g.setStrokeColor(Self.ink(0x31121e))
        g.move(to:.init(x:763,y:733));g.addQuadCurve(to:.init(x:744,y:667),control:.init(x:733,y:698));g.strokePath()
        g.move(to:.init(x:768,y:638))
        g.addCurve(to:.init(x:795,y:646),control1:.init(x:782,y:625),control2:.init(x:791,y:629))
        g.strokePath()
        g.restoreGState()
        g.setLineWidth(3.7);g.setStrokeColor(Self.ink(0x2f141f))
        g.strokeEllipse(in:.init(x:709.5,y:549.5,width:63,height:63))
        if abs(sin(m.spin/2))>0.0005 {
            g.saveGState()
            // Rotate the coloured glass about the shaft, not a flat disc
            // about the screen normal. The reflection stays on the lit side.
            g.translateBy(x:741,y:581)
            g.rotate(by:-0.394)
            g.addEllipse(in:CGRect(x:-30,y:-30,width:60,height:60));g.clip()
            let wave=sin(m.spin), fade=min(1,abs(sin(m.spin/2))*2)
            g.setLineCap(.round)
            g.setStrokeColor(Self.ink(0xc4fff3,0.54*fade))
            g.setLineWidth(4)
            g.move(to:CGPoint(x:-30,y:9*wave))
            g.addCurve(to:CGPoint(x:30,y:-14*wave),
                       control1:CGPoint(x:-8+wave*9,y:31*wave),control2:CGPoint(x:14,y:-20*wave))
            g.strokePath()
            g.setFillColor(Self.ink(0xffffff,0.91*fade))
            g.fillEllipse(in:CGRect(x:-5+wave*19,y:-18+wave*4,width:6,height:5))
            g.restoreGState()
        }
        g.restoreGState()
        if m.heading<0 {
            // The wrist slides inside the open cuff. Repaint its near lip
            // over the knuckles without covering the stick or far rim.
            g.saveGState()
            g.concatenate(m.shoulderR)
            g.concatenate(m.cuffProjection)
            g.addPath(Self.path([[741,684],[745,720,769,757,785,763],[748,789],[710,704]]))
            g.clip()
            cuffR.draw(g)
            g.restoreGState()
        }
        g.restoreGState()
    }

    private func drawLeg(_ g:CGContext,side:Double,foot f:Footfall,m:Motion) {
        let left=side<0
        if f.forward>0 {drawStride(g,side:side,foot:f,m:m);return}
        let hip=CGPoint(x:(left ? 474:626)+m.hipsX,y:980+m.hipsY)
        let top=CGPoint(x:left ? 402:635,y:left ? 1232:1236)
        let ankle=CGPoint(x:top.x+f.travel, y:top.y-f.lift)
        // Rotate around the boot opening while preserving the footprint.
        let axis=CGAffineTransform(translationX:ankle.x,y:ankle.y)
            .rotated(by:f.toe).translatedBy(x:-top.x,y:-top.y)
        let outer=CGPoint(x:left ? 360:680,y:left ? 1229:1236).applying(axis)
        let inner=CGPoint(x:left ? 442:590,y:left ? 1248:1247).applying(axis)
        let rest=(left ? 445:619)+f.travel*0.42+m.hipsX*0.45
        let knee=CGPoint(x:rest+side*0.13*max(0,m.hipsY),y:hip.y+(ankle.y-hip.y)*0.56)
        let k=46.0
        let outerHip=CGPoint(x:hip.x+side*75,y:hip.y)
        let innerHip=CGPoint(x:hip.x-side*69,y:hip.y)
        let spine=CGMutablePath()
        spine.move(to:outerHip)
        spine.addCurve(to:outer,control1:CGPoint(x:knee.x+k*side,y:knee.y+32),
                       control2:CGPoint(x:knee.x+k*side,y:knee.y-26))
        spine.addLine(to:inner)
        spine.addCurve(to:innerHip,control1:CGPoint(x:knee.x-k*side,y:knee.y-11),
                       control2:CGPoint(x:knee.x-k*side,y:knee.y+19))
        spine.closeSubpath()
        g.saveGState()
        g.addPath(spine)
        g.setFillColor(Self.ink(0x4e4248));g.setStrokeColor(Self.ink(0x1c131b))
        g.setLineWidth(6);g.drawPath(using:.fillStroke)
        g.addPath(spine);g.clip()
        let tone=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[Self.ink(0x231920),Self.ink(0x584b50),Self.ink(0x41353d)] as CFArray,locations:[0,0.54,1])!
        g.drawLinearGradient(tone,start:hip,end:ankle,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        g.setFillColor(Self.ink(0x130e1b,0.31))
        g.addPath(Self.path([[hip.x-side*54,hip.y],[knee.x-side*37,knee.y],[inner.x+side*13,inner.y],[inner.x,inner.y],[innerHip.x-side*25,hip.y]]));g.fillPath()
        g.restoreGState()
        g.saveGState();g.concatenate(axis)
        let boot=left ? bootL:bootR
        boot.draw(g)
        g.restoreGState()
    }

    private func drawStride(_ g:CGContext,side:Double,foot f:Footfall,m:Motion) {
        let left=side<0, d=f.bearing
        let leg=StrideLeg(side:side,foot:f,m:m)
        let hip=leg.hip,knee=leg.knee,ankle=leg.ankle
        let shin=atan2(knee.x-ankle.x,ankle.y-knee.y)
        let shaft=shin-(left ? 0.266:0)
        let hinge=CGPoint(x:left ? 378:635,y:1320)
        let boot=left ? bootL:bootR
        g.saveGState()
        g.setLineCap(.round)
        g.setLineJoin(.round)
        let path=CGMutablePath()
        path.move(to:hip);path.addLine(to:knee);path.addLine(to:ankle)
        g.addPath(path);g.setStrokeColor(Self.ink(0x1c131b));g.setLineWidth(95);g.strokePath()
        g.addPath(path);g.setLineWidth(84);g.replacePathWithStrokedPath();g.clip()
        let far=side*d>0
        let tones=far ? [0x211921,0x41353d,0x30232e] : [0x251924,0x5d5056,0x41353d]
        let tone=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:tones.map{Self.ink($0)} as CFArray,locations:[0,0.53,1])!
        g.drawLinearGradient(tone,start:hip,end:ankle,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        g.translateBy(x:-17*d,y:6)
        g.addPath(path);g.setLineWidth(83);g.setStrokeColor(Self.ink(0x211521,0.3));g.strokePath()
        g.restoreGState()
        g.saveGState()
        g.translateBy(x:ankle.x,y:ankle.y)
        g.saveGState()
        g.rotate(by:shaft)
        g.translateBy(x:-hinge.x,y:-hinge.y)
        g.clip(to:CGRect(x:300,y:1200,width:420,height:121))
        boot.draw(g)
        g.restoreGState()
        g.rotate(by:f.toe)
        g.setFillColor(Self.ink(0xede5e7));g.setStrokeColor(Self.ink(0x20141b))
        g.setLineWidth(4)
        g.addEllipse(in:.init(x:-40,y:-33,width:80,height:74));g.drawPath(using:.fillStroke)
        drawToe(g,foot:f,side:side)
        g.restoreGState()
    }

    // Ankle-local coordinates. The vamp turns into profile on takeoff.
    private func drawToe(_ g:CGContext,foot:Footfall,side:Double) {
        let toe = -side*30*(1-foot.forward)+53*foot.bearing
        let direction=toe<0 ? -1.0:1.0
        g.scaleBy(x:direction,y:1)
        let x=abs(toe)
        let front=44+x
        func paint(_ points:[[CGFloat]],_ rgb:Int,_ width:Double=0) {
            g.addPath(Self.path(points));g.setFillColor(Self.ink(rgb))
            if width>0 {
                g.setStrokeColor(Self.ink(0x20141b));g.setLineWidth(width)
                g.drawPath(using:.fillStroke)
            } else {g.fillPath()}
        }
        g.setLineJoin(.round)
        paint([[-48,52],[-49,84],[-46,94,-29,96,-21,89],
               [x-28,116],[x-11,126,front-10,127,front,107],
               [front+3,100,front+1,83,front-3,76]],0x493d47,5)
        paint([[-40,14],[-49,31,-49,51,-47,64],
               [-23,67,x-34,101,x-5,103],[x+9,106,front-1,100,front,88],
               [front-1,75,front-4,73,front-13,64],[37,17]],0xf18913,4)
        paint([[x+8,98],[x+14,92,x+28,89,x+29,91],[x+28,94,x+16,98,x+8,98]],0xfff9e9)
        paint([[-39,-3],[-40,6,-46,28,-44,45],
               [-43,55,x-39,85,x-11,88],[x+15,93,front,80,front-9,70],
               [front-15,57,43,36,39,-3]],0xede5e7,3.5)
        g.setFillColor(Self.ink(0xede5e7));g.fill(.init(x:-37,y:-7,width:74,height:9))
        paint([[-41,15],[-32,41,x-27,70,x-9,83],[-28,57,-44,53,-41,15]],0xd6c8cd)
        paint([[-27,11],[-9,2,23,6,32,15],[18,12,-7,9,-20,15]],0xbeadb4)
        paint([[-16,-13],[12,-10],[-5,0],[-23,2]],0xfdfbfb)
        paint([[-9,18],[14,17],[7,26],[-4,24]],0xffffff)
        paint([[0,27],[9,25],[x+15,58],[x-8,59]],0xffffff)
        paint([[x-12,64],[x-8,58,x+13,57,x+22,70],[x+4,78]],0xffffff)
    }
}

extension Rig {
    /// The thumb stays on the inboard side as the other fingers unroll.
    /// The base of the palm extends inside the sleeve at every angle.
    private func boardingHand(_ g:CGContext, open:Double) {
        if open < 1 {
            g.saveGState();g.setAlpha(1-open);fist.draw(g);g.restoreGState()
        }
        g.saveGState()
        g.translateBy(x:389,y:851)
        g.scaleBy(x:0.60+0.40*open,y:0.87+0.13*open)
        g.setAlpha(open)
        g.beginTransparencyLayer(auxiliaryInfo:nil)
        g.setLineJoin(.round);g.setLineCap(.round)
        g.setStrokeColor(Self.ink(0x431e2e))
        g.setFillColor(Self.ink(0xffead9))
        g.setLineWidth(4.3)
        g.addPath(Self.path([[-15,-20],[0,-19],[11,-24,17,-28,27,-28],[51,-46],
             [62,-54,72,-40,63,-33],[48,-20],[77,-26],[90,-29,95,-12,82,-9],
             [54,-3],[85,0],[98,2,96,19,83,18],[52,14],[72,22],
             [84,28,76,42,65,37],[37,28],[43,44],[46,59,30,62,26,51],
             [14,35],[3,29,-1,21,-9,21],[-18,22]]))
        g.drawPath(using:.fillStroke)
        g.setFillColor(Self.ink(0xf7bcb2))
        g.addPath(Self.path([[-7,8],[11,26,14,17,27,25],[37,47],[38,55,30,55,28,49],
             [16,34],[6,30,-1,19,-12,19]]))
        g.fillPath()
        g.setStrokeColor(Self.ink(0xae554e))
        g.setLineWidth(2.6)
        g.move(to:CGPoint(x:35,y:27))
        g.addQuadCurve(to:CGPoint(x:17,y:13),control:CGPoint(x:33,y:15))
        g.strokePath()
        g.endTransparencyLayer()
        g.restoreGState()
    }
}
