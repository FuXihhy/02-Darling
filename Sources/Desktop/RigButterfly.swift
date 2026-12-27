import CoreGraphics
import Foundation

/// A miniature swallowtail. The body follows the same path as the gaze target.
/// The final approach and departure share the candy's velocity at contact.
enum Butterfly {
    private static func ease(_ x: Double) -> Double {
        let u = min(1, max(0, x))
        return u * u * (3 - 2 * u)
    }

    static func position(phase t: Double, candy: CGPoint) -> CGPoint {
        let perch = CGPoint(x: candy.x, y: candy.y - 65)
        if (0.48...0.66).contains(t) { return perch }
        // Tangents are in drawing units per unit of phase.
        typealias Key = (t: Double, x: Double, y: Double, dx: Double, dy: Double)
        let keys: [Key] = t < 0.48 ? [
            (0, 22, 358, 680, -2460),
            (0.10, 146, 61, 2110, -1890),
            (0.20, 464, -93, 3890, -190),
            (0.27, 745, -35, 3480, 1340),
            (0.34, 929, 138, 1440, 2550),
            (0.40, 958, 291, -890, 2290),
            (0.48, perch.x, perch.y, 0, 0)
        ] : [
            (0.66, perch.x, perch.y, 0, 0),
            (0.72, 930, 235, 980, -3420),
            (0.79, 900, 28, -2290, -2190),
            (0.86, 640, -90, -4390, -550),
            (0.93, 318, -69, -4010, 1470),
            (1, 90, 83, -2300, 2130)
        ]
        let j = keys.firstIndex { $0.t >= t } ?? keys.count - 1
        let a = keys[max(0,j-1)], b = keys[j]
        let dt = b.t - a.t
        guard dt > 0 else { return CGPoint(x: a.x, y: a.y) }
        let u = min(1,(t - a.t) / dt)
        func point(_ p: Double, _ q: Double, _ v: Double, _ w: Double) -> Double {
            p + (q - p) * ease(u) + dt * u * (1 - u) * (v * (1 - u) - w * u)
        }
        let flying = 1 - ease((t-0.40)/0.08) * ease((0.72-t)/0.06)
        return CGPoint(x: point(a.x,b.x,a.dx,b.dx),
                       y: point(a.y,b.y,a.dy,b.dy) + flying * 9 * sin(t * 52))
    }

    static func draw(_ g: CGContext, phase t: Double, candy: CGPoint, opacity: Double) {
        let fade = opacity * ease(t/0.075) * ease((0.97-t)/0.097)
        guard fade > 0 else { return }
        let p = position(phase:t, candy:candy)
        let rest = ease((t-0.445)/0.050) * ease((0.673-t)/0.050)
        let flying = 1 - rest
        // Bank into the bends, level over the perch, then turn back left.
        let steering = t < 0.55 ? 0.45 - 0.88 * ease((t-0.31)/0.125)
                                : 0.40 - 0.94 * ease((t-0.691)/0.117)
        let bank = flying * (steering + 0.072 * sin(33*t))
        let stroke = 2 * Double.pi * (17.4*t + 0.13*sin(19*t))
        let fold = flying * (0.63 + 0.59 * cos(stroke)) + rest * (0.55 + 0.26 * cos(31*t))
        let tilt = sin(fold) * (0.19 * bank + 0.04)
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x:p.x, y:p.y)
        // Light feet unfold on approach. Keep their tips on the sugar's arc
        // while the wings slow down and lift again.
        let feet = ease((t-0.439)/0.041) * ease((0.701-t)/0.041)
        if fade < 1 {
            g.setAlpha(fade)
            g.beginTransparencyLayer(in: CGRect(x:-125,y:-125,width:250,height:250), auxiliaryInfo:nil)
        }
        g.setLineCap(.round)
        g.setLineJoin(.round)
        let ink = color(0x392036)
        if feet > 0 {
            for side in [-1.0,1.0] {
                g.move(to:.init(x:2*side,y:9))
                g.addLine(to:.init(x:13*side,y:16+6*feet))
                g.addLine(to:.init(x:9*side,y:19+15*feet))
            }
            g.setLineWidth(3);g.setStrokeColor(ink);g.strokePath()
        }
        g.rotate(by:bank)
        for side in [-1.0,1.0] {
            g.saveGState()
            g.concatenate(CGAffineTransform(a:side*cos(fold)+tilt, b:-0.38*sin(fold),
                                            c:0,d:1,tx:0,ty:0))
            wing(g)
            g.restoreGState()
        }
        for side in [-1.0,1.0] {
            g.move(to:.init(x:side*2,y:-13))
            g.addQuadCurve(to:.init(x:side*15,y:-37),control:.init(x:side*4,y:-31))
            g.setLineWidth(3);g.setStrokeColor(ink);g.strokePath()
            g.setFillColor(ink);g.fillEllipse(in:.init(x:side*15-3,y:-40,width:6,height:6))
        }
        g.setFillColor(ink)
        g.fillEllipse(in:CGRect(x:-5.5,y:-12,width:11,height:41))
        g.fillEllipse(in:CGRect(x:-8,y:-20,width:16,height:17))
        g.setFillColor(color(0xffd891))
        g.fillEllipse(in:CGRect(x:-2,y:-5,width:4,height:15))
        g.fillEllipse(in:CGRect(x:-4,y:-17,width:5,height:5))
        if fade < 1 { g.endTransparencyLayer() }
    }

    private static func color(_ rgb: Int) -> CGColor {
        CGColor(srgbRed:CGFloat(rgb >> 16)/255,green:CGFloat((rgb >> 8) & 255)/255,
                blue:CGFloat(rgb & 255)/255,alpha:1)
    }

    // Shape both pairs around one hinge. A dark leading edge keeps the light
    // veins legible on a pale desktop and a gold rim lifts them off dark ones.
    private static func wing(_ g: CGContext) {
        func shape(_ vertices:[[CGFloat]],_ fill:Int,_ outline:Int? = nil,_ width:Double = 3.5) {
            for v in vertices {
                let end=CGPoint(x:v[v.count-2],y:v.last!)
                if v.count==6 {g.addCurve(to:end,control1:.init(x:v[0],y:v[1]),control2:.init(x:v[2],y:v[3]))}
                else if v.count==4 {g.addQuadCurve(to:end,control:.init(x:v[0],y:v[1]))}
                else if g.isPathEmpty {g.move(to:end)} else {g.addLine(to:end)}
            }
            g.closePath()
            g.setFillColor(color(fill))
            if let outline {
                g.setStrokeColor(color(outline));g.setLineWidth(width);g.drawPath(using:.fillStroke)
            } else {g.fillPath()}
        }
        let border = 0x3d2138, gold = 0xffce79
        shape([[2,1],[34,-9,70,-3,57,27],[54,36,43,38],[38,42,50,59],
               [34,52,30,44],[11,51,4,29,2,1]],0x314366,border)
        shape([[4,7],[37,3,55,4,49,21],[46,29,41,30],[35,37,31,35],
               [21,44,11,31,4,7]],0x52d6d7)
        shape([[7,6],[31,17,35,24],[19,20,12,17]],0xfff3c6)
        shape([[7,0],[11,-28,56,-54,76,-57],[93,-59,80,-26,76,-19],
               [78,-7,65,-2],[57,18,24,22,7,12]],0x283754,border,4)
        shape([[8,2],[32,-32,61,-40,73,-43],[67,-28,55,-18,39,-12],
               [56,-15,65,-12],[52,9,28,14,9,8]],0x11b7c7)
        shape([[10,0],[24,-23,51,-37,64,-38],[43,-21,34,-17,10,0]],0xb0fff0)
        shape([[7,5],[29,-8,51,-8],[37,-1,28,5,7,5]],0xfff5c6)
        shape([[16,-19],[37,-42,67,-54,79,-53],[56,-48,32,-32,16,-19]],gold)
        g.setFillColor(color(gold))
        for (x,y,r) in [(75.0,-33.0,3.0),(68.0,-21.0,3.7),(60.0,-6.0,3.1),(36.0,42.0,2.7)] {
            g.fillEllipse(in:CGRect(x:x-r,y:y-r,width:r*2,height:r*2))
        }
        g.fillEllipse(in:CGRect(x:22,y:19,width:17,height:17))
        g.setFillColor(color(0xe84b5e));g.fillEllipse(in:CGRect(x:25,y:22,width:11,height:11))
    }
}
