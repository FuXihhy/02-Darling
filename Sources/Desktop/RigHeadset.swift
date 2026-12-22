import AppKit

/// Fitted to the crown, ear canal and hairline on the B drawing. The entire
/// accessory is inked once at source resolution. Fade that ink as a unit so
/// shadows, piping and highlights never become separate translucent rings.
@MainActor enum HeadsetArt {
    static func draw(_ g:CGContext, amount:Double) {
        guard amount>0 else {return}
        g.saveGState()
        g.setAlpha(amount)
        g.translateBy(x:120,y:572);g.scaleBy(x:1,y:-1)
        g.draw(inked,in:CGRect(x:0,y:0,width:780,height:612))
        g.restoreGState()
    }
    private static let inked:CGImage = {
        let g=CGContext(data:nil,width:780,height:612,bitsPerComponent:8,bytesPerRow:0,
                        space:CGColorSpace(name:CGColorSpace.sRGB)!,
                        bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x:-120,y:572);g.scaleBy(x:1,y:-1)
        g.setLineCap(.round);g.setLineJoin(.round)
        func color(_ c:Int,_ a:CGFloat=1)->CGColor {
            CGColor(srgbRed:CGFloat(c>>16)/255,green:CGFloat((c>>8)&255)/255,blue:CGFloat(c&255)/255,alpha:a)
        }
        func shape(_ points:[[CGFloat]])->CGPath {
            let path=CGMutablePath()
            for v in points {
                let end=CGPoint(x:v[v.count-2],y:v.last!)
                if v.count==6 {path.addCurve(to:end,control1:.init(x:v[0],y:v[1]),control2:.init(x:v[2],y:v[3]))}
                else if v.count==4 {path.addQuadCurve(to:end,control:.init(x:v[0],y:v[1]))}
                else if path.isEmpty {path.move(to:end)} else {path.addLine(to:end)}
            }
            return path
        }
        func stroke(_ p:CGPath,_ c:Int,_ w:CGFloat,_ a:CGFloat=1) {
            g.addPath(p);g.setStrokeColor(color(c,a));g.setLineWidth(w);g.strokePath()
        }
        func paint(_ p:CGPath,_ colors:[Int],_ w:CGFloat=4,_ outline:Int=0x331524) {
            let r=p.boundingBoxOfPath
            g.saveGState();g.addPath(p);g.clip()
            let ramp=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB)!,
                                colors:colors.map{color($0)} as CFArray,locations:nil)!
            g.drawLinearGradient(ramp,start:.init(x:r.minX,y:r.minY),end:.init(x:r.midX,y:r.maxY),options:[.drawsAfterEndLocation])
            g.restoreGState()
            if w>0 {stroke(p,outline,w)}
        }
        // Keep the far horn, the entire tiara and the hair in front of the
        // ears intact. The two yokes have different foreshortening.
        g.addPath(shape([[128,-38],[898,-38],[898,570],[801,570],
                         [783,494,811,411,806,332],[802,253,790,219,776,174],
                         [806,145,802,104,792,109],[760,132],[743,146],
                         [700,121],[612,85],[490,88],[467,46],[421,108],[302,266],
                         [311,370,321,471,367,570],[128,570]]))
        g.clip()
        let arc=shape([[248,382],[220,163,354,10,516,10],[687,10,812,146,818,378]])
        g.saveGState();g.translateBy(x:6,y:13);stroke(arc,0x752237,43,0.30);g.restoreGState()
        stroke(arc,0x2d1424,42);stroke(arc,0x4f3544,34)
        let crown=shape([[244,351],[223,151,355,4,516,4],[686,4,810,153,818,362]])
        stroke(crown,0x2c1524,27);stroke(crown,0x9e253c,20)
        stroke(shape([[240,309],[245,139,368,1,512,1],[640,1,748,86,794,234]]),0xe35562,10)
        stroke(shape([[277,176],[318,85,394,20,488,6]]),0xffdcd7,5)
        stroke(shape([[564,7],[624,12,684,59]]),0xff9e9b,4)
        func oval(_ x:CGFloat,_ y:CGFloat,_ rx:CGFloat,_ ry:CGFloat)->CGPath {
            CGPath(ellipseIn:.init(x:x-rx,y:y-ry,width:2*rx,height:2*ry),transform:nil)
        }
        func cup(_ x:CGFloat,_ y:CGFloat,_ angle:CGFloat,_ width:CGFloat,_ height:CGFloat) {
            g.saveGState();defer{g.restoreGState()}
            g.translateBy(x:x,y:y);g.rotate(by:angle);g.scaleBy(x:width,y:height)
            paint(shape([[-35,-60],[-35,-118],[-29,-131],[5,-131],[9,-62]]),
                  [0xfff5e6,0xb48987,0x693343])
            stroke(shape([[-23,-123],[-23,-96]]),0xfff3d9,5)
            stroke(shape([[-34,-108],[6,-108]]),0x491a2b,4)
            // Soft ear pad, bevel, enamel and a small brass flight insignia.
            paint(oval(17,3,66,87),[0x93515a,0x482130,0x291527,0x1a1120])
            stroke(shape([[35,-75],[84,-48,76,27]]),0xb87570,4,0.60)
            paint(oval(-2,0,64,82),[0xfff8ee,0xf7d9cb,0xa77b80,0xffcbaa])
            paint(oval(-11,-1,55,72),[0xff8996,0xe43b4d,0xb01d37,0x641932],3)
            stroke(shape([[-59,-11],[-56,-48,-30,-68,-7,-66]]),0xfff2e6,5)
            stroke(shape([[-24,-63],[-15,-66,1,-66]]),0xffffff,3)
            paint(oval(-9,1,39,53),[0x88253d,0x56162d,0xab243d],3,0xffd59b)
            paint(shape([[-38,-14],[-17,-6],[-9,-24],[-2,-6],[21,-14],[8,5],[-10,25],[-25,6]]),
                  [0xfff9ef,0xffdda3,0xf09765],2,0x721c36)
            stroke(shape([[-17,1],[-10,9],[-2,1]]),0xac3042,4)
            stroke(shape([[-34,58],[-8,76,19,53]]),0xff8590,3,0.78)
        }
        cup(815,439,0.045,-0.68,0.91)
        cup(264,433,-0.105,1,1)
        return g.makeImage()!
    }()
}
