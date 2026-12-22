import AppKit

extension Illustration {
    /// Two passes, matching the right-to-left and return gaze keys in Motion.
    /// The tail and cooling particles use prior positions along the same arc.
    func meteors(_ g:CGContext,_ p:PetPose) {
        g.saveGState()
        defer {g.restoreGState()}
        g.setLineJoin(.round)
        let t=p.phase
        func flash(_ c:CGPoint,_ r:Double,_ angle:Double,_ colour:Int,_ alpha:Double) {
            guard r>0.8 && alpha>0 else {return}
            g.saveGState()
            g.translateBy(x:c.x,y:c.y)
            g.rotate(by:angle)
            g.scaleBy(x:0.82*r,y:r)
            g.setAlpha(alpha)
            g.move(to:.init(x:0,y:-1))
            for pt in [CGPoint(x:1,y:0),CGPoint(x:0,y:1),CGPoint(x:-1,y:0),CGPoint(x:0,y:-1)] {
                g.addQuadCurve(to:pt,control:.zero)
            }
            g.closePath()
            g.setLineWidth(0.13)
            g.setStrokeColor(ink(colour))
            g.setFillColor(ink(0xfffee8))
            g.drawPath(using:.fillStroke)
            g.restoreGState()
        }
        for rightward in [false,true] {
            let start=rightward ? 0.582:0.087
            let span=rightward ? 0.319:0.455
            let u=(t-start)/span
            guard u>0 && u<1.28 else {continue}
            let sign=rightward ? 1.0:-1.0
            let hot=rightward ? 0xffac34:0x52dbe3
            let cool=rightward ? 0xf05183:0x5562dd
            let curve=rightward ? 246.0:210.0
            func distance(_ f:Double)->Double {0.24*f+0.76*p.smooth(f)}
            func point(_ s:Double)->CGPoint {
                .init(x:502+sign*(s-0.5)*958,y:-136+49*s+curve*s*s*s)
            }
            let s=distance(min(u,1))
            let head=point(s)
            let fade=p.smooth(u/0.10)*p.smooth((1-u)/0.17)
            let flicker=0.5+0.5*sin(31*u)
            if fade>0 {
                let tail=distance(max(0,u-0.33)), reach=s-tail
                // Cubic tangents in the parameter s give an exact sub-arc.
                // Ribbons peel away from the hot core at slightly different rates.
                func ribbon(_ offset:Double,_ halfWidth:Double,_ colour:Int,_ alpha:Double) {
                    let end=point(tail), dx=sign*958*reach/3
                    let a=CGPoint(x:end.x+dx,y:end.y+(49+3*curve*tail*tail)*reach/3)
                    let b=CGPoint(x:head.x-dx,y:head.y-(49+3*curve*s*s)*reach/3)
                    let lift=offset*min(1,reach*4)
                    let width=halfWidth*(0.95+0.12*flicker)*min(1,reach*11)
                    g.move(to:CGPoint(x:end.x,y:end.y+lift))
                    for edge in [-1.0,1.0] {
                        let q=CGPoint(x:a.x,y:a.y+0.93*lift+edge*width*0.2)
                        let r=CGPoint(x:b.x,y:b.y+0.36*lift+edge*width)
                        if edge<0 {g.addCurve(to:head,control1:q,control2:r)}
                        else {g.addCurve(to:CGPoint(x:end.x,y:end.y+lift),control1:r,control2:q)}
                    }
                    g.setAlpha(fade*alpha)
                    g.setFillColor(ink(colour))
                    g.fillPath()
                }
                ribbon(-5,67,cool,0.13)
                ribbon(-8,39,cool,0.38)
                ribbon(-29,9,cool,0.79)
                ribbon(16,9,hot,0.90)
                ribbon(0,24,hot,1)
                ribbon(1,11,0xfffef5,1)
                let colors=[ink(0xffffef),ink(hot,0.64),ink(cool,0.16),ink(cool,0)] as CFArray
                let glow=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB)!,colors:colors,
                                    locations:[0,0.31,0.68,1])!
                g.setAlpha(fade)
                g.drawRadialGradient(glow,startCenter:head,startRadius:0,endCenter:head,
                                     endRadius:62+10*flicker,options:[])
                flash(head,34+11*flicker,0.52-sign*u*1.38,hot,fade)
                g.setFillColor(ink(0xfffffd))
                g.fillEllipse(in:CGRect(x:head.x-10,y:head.y-10,width:20,height:20))
            }
            // Drifting sparks have fixed birth places, so they persist briefly
            // after the core dims and are independent of frame rate.
            for i in 1...30 {
                let born=Double(i)*0.032
                let age=(u-born)/0.32
                guard age>0 && age<1 else {continue}
                let a=Double(i)*2.4+(rightward ? 1.25:0), pulse=sin(age * .pi)
                let origin=point(distance(born))
                let c=CGPoint(x:origin.x+age*(sign*39+cos(a)*30),
                              y:origin.y+sin(a)*(26+42*age)+32*age*age)
                if i%3==1 {
                    flash(c,(10+7*abs(sin(a)))*pulse,0.65*age+cos(a),cool,pulse)
                } else {
                    let size=(4+3*abs(cos(a)))*pulse
                    g.setAlpha(pulse)
                    g.setFillColor(ink(i%2==1 ? cool:hot))
                    g.fillEllipse(in:CGRect(x:c.x-size,y:c.y-size,width:2*size,height:2*size))
                }
            }
        }
    }
}
