import AppKit

/// Bed, pillow and room stay in world coordinates. Only the sleeper turns.
/// Hit testing uses the same transform as the animated head.
@MainActor enum BedScene {
    private static func breath(_ time:Double)->Double {0.5-0.5*cos(time*(2 * .pi/4.5))}
    static func head(_ m:Motion,_ time:Double)->CGAffineTransform {
        let u=m.bed
        let origin=CGPoint(x:510,y:320).applying(m.skull)
        let air=breath(time)
        let x=origin.x+(213-origin.x)*u+21*sin(.pi*u)
        let y=origin.y+(1007-4*air-origin.y)*u-78*sin(.pi*u)+115*pow(sin(.pi*u),2)*u
        let a=atan2(m.skull.b,m.skull.a)*(1-u)-(1.20+0.006*air)*u
        let scale=1-0.385*u-0.041*sin(.pi*u)
        return CGAffineTransform(translationX:x,y:y).rotated(by:a)
            .scaledBy(x:scale,y:scale).translatedBy(x:-510,y:-320)
    }

    private static func layer(_ g:CGContext,_ amount:Double,_ draw:()->Void) {
        guard amount>0 else {return}
        g.saveGState()
        if amount<1 {g.setAlpha(amount);g.beginTransparencyLayer(auxiliaryInfo:nil)}
        draw()
        if amount<1 {g.endTransparencyLayer()}
        g.restoreGState()
    }

    static func draw(_ g:CGContext,_ m:Motion,_ p:PetPose,figure:()->Void) {
        let u=m.bed
        var carry=p.carry
        carry.angle *= 1-p.smooth(u/0.36)
        let skull=head(m,p.time).concatenating(carry.transform),air=breath(p.time)
        let bed=p.smooth(u/0.40),room=p.smooth((u-0.06)/0.62)
        layer(g,room) {
            g.translateBy(x:0,y:48*(1-room))
            window(g,p.time)
        }
        layer(g,bed) {
            g.translateBy(x:502,y:1435)
            g.scaleBy(x:0.87+0.13*bed,y:0.72+0.28*bed)
            g.translateBy(x:-502,y:-1435)
            BedArt.behind(g)
        }
        let fold=p.smooth((u-0.29)/0.40)
        // A single transform moves the complete rig from the floor to the
        // pillow. The jaw and the uniform keep their original shared socket.
        g.saveGState()
        let hem=p.smooth((u-0.43)/0.19)
        g.clip(to:CGRect(x:-108,y:-225,width:1220,height:1710-249*hem))
        g.concatenate(m.skull.inverted().concatenating(skull))
        figure()
        g.restoreGState()
        layer(g,p.smooth(fold/0.50)) {
            g.translateBy(x:991,y:1370)
            g.scaleBy(x:0.66+0.34*fold,y:0.20+0.80*fold)
            g.translateBy(x:-991,y:-1370)
            BedArt.quilt(g,breath:air)
        }
    }

    private static func color(_ hex:Int,_ a:CGFloat=1)->CGColor {
        CGColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:a)
    }
    private static func path(_ pts:[[CGFloat]])->CGMutablePath {
        let p=CGMutablePath()
        for a in pts {
            let q=CGPoint(x:a[a.count-2],y:a.last!)
            if a.count==6 {p.addCurve(to:q,control1:.init(x:a[0],y:a[1]),control2:.init(x:a[2],y:a[3]))}
            else if a.count==4 {p.addQuadCurve(to:q,control:.init(x:a[0],y:a[1]))}
            else if p.isEmpty {p.move(to:q)} else {p.addLine(to:q)}
        }
        return p
    }
    private static func fill(_ g:CGContext,_ shape:CGPath,_ value:Int,_ alpha:Double=1) {
        g.addPath(shape);g.setFillColor(color(value,alpha));g.fillPath()
    }
    private static func line(_ g:CGContext,_ shape:CGPath,_ value:Int,_ width:CGFloat) {
        g.addPath(shape);g.setStrokeColor(color(value));g.setLineWidth(width);g.strokePath()
    }
    private static func wash(_ g:CGContext,_ colors:[Int],_ a:CGPoint,_ b:CGPoint) {
        let grad=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB)!,
                            colors:colors.map{color($0)} as CFArray,locations:nil)!
        g.drawLinearGradient(grad,start:a,end:b,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    }
    // The far lock folds behind the shoulder as the sleeper rolls onto
    // the pillow. Keep its root under the temple and its tips under the quilt.
    static func pillowHair(_ g:CGContext,_ amount:Double) {
        g.saveGState(); defer {g.restoreGState()}
        if amount<0.22 {
            let t=amount/0.22
            g.setAlpha(t*t*(3-2*t))
            g.beginTransparencyLayer(auxiliaryInfo:nil)
        }
        g.translateBy(x:803,y:349)
        g.rotate(by:(1-amount) * 0.40)
        g.translateBy(x:-803,y:-349)
        let shape=path([[510,366],[733,294],[808,345],
                        [840,503,745,713,562,824],[611,758,624,722,641,663],
                        [570,791,456,803,368,896],[391,842,406,829],
                        [355,872,323,921,282,957],[352,790,354,523,510,366]])
        g.saveGState();g.addPath(shape);g.clip()
        wash(g,[0xf999a8,0xc54b68,0x93263e,0xa73756,0xf8869d,0xffc3cd],.init(x:248,y:497),.init(x:827,y:490))
        fill(g,path([[742,344],[819,552,616,662,494,759],[675,706,856,581,803,344]]),0xffa7b1)
        fill(g,path([[789,462],[766,557,737,586,706,626],[800,550,794,501,789,462]]),0xffe0db)
        g.restoreGState();line(g,shape,0x4c1c31,6)
        line(g,path([[799,369],[874,513,675,730,626,736]]),0xa74662,3)
        if amount<0.22 {g.endTransparencyLayer()}
    }

    // A small arched window. Outside this outline the desktop stays clear.
    private static func window(_ g:CGContext,_ time:Double) {
        let arch=path([[297,1087],[297,766],[297,553,443,401,646,401],
                       [849,401,995,553,995,766],[995,1087],[297,1087]])
        g.setLineJoin(.round)
        line(g,arch,0x50345c,36)
        line(g,arch,0xffe0c0,24)
        line(g,arch,0xfff2de,10)
        g.saveGState();g.addPath(arch);g.clip()
        wash(g,[0x252552,0x4a4c93,0x9187ca,0xffbdbe],.init(x:610,y:409),.init(x:626,y:1087))
        let m=CGPoint(x:772,y:601)
        let halo=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB)!,
                            colors:[color(0xffdfb0,0.29),color(0xffd5ab,0)] as CFArray,locations:nil)!
        g.drawRadialGradient(halo,startCenter:m,startRadius:10,endCenter:m,endRadius:177,options:[])
        let crescent=path([[792,520],[709,492,649,580,696,649],
                           [739,710,837,699,860,618],[777,658,730,552,792,520]])
        fill(g,crescent,0xffe198)
        fill(g,path([[789,519],[725,504,656,583,708,647],[741,683,810,689,850,628],[774,651,727,554,789,519]]),0xfff3c6)
        let stars:[(CGFloat,CGFloat,CGFloat)]=[(372,716,7),(427,596,16),(527,690,9),(569,490,9),
                     (490,779,14),(700,466,7),(829,758,16),(924,652,9),(874,549,5),(713,790,6)]
        for (i,(x,y,r)) in stars.enumerated() {
            g.saveGState();g.translateBy(x:x,y:y)
            let pulse=0.83+0.17*sin(1.51*time+Double(i)*2)
            g.scaleBy(x:r*pulse,y:r*pulse)
            fill(g,path([[0,-1.4],[0,0,1,0],[0,0,0,1.4],[0,0,-1,0],[0,0,0,-1.4]]),0xfff6cf)
            g.restoreGState()
        }
        fill(g,path([[289,952],[367,857,410,884,469,917],[554,799,680,929,698,953],
                     [735,907,779,927,791,952],[875,840,953,844,1016,880],[1011,1118],[270,1126]]),0xfedceb,0.54)
        fill(g,path([[297,959],[483,847,632,963,712,1023],[789,949,874,981,892,996],
                     [929,926,984,930,1006,954],[1006,1114],[272,1114]]),0xfbe5fa,0.70)
        line(g,path([[602,403],[602,1095]]),0x4c395d,26)
        line(g,path([[602,403],[602,1095]]),0xffe3c9,14)
        g.restoreGState()
    }
}
