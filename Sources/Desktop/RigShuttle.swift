import CoreGraphics
import Foundation

/// Layer order for the cockpit. The seated pilot's eyes are at the local
/// origin, +y is down. Both passes take the same hinge and engine samples.
struct ShuttleArt {
    static func back(_ g: CGContext, closure: CGFloat, power: CGFloat, boarding: CGFloat = 1) {
        let art = ShuttleArt(g, closure, power)
        art.prepare()
        defer { g.restoreGState() }
        art.engine(at: .init(x: -748, y: 546), length: 314)
        art.engine(at: .init(x: -474, y: 654), length: 252)
        art.hull()
        art.crest()
        art.seat(min(1,max(0,boarding)))
        art.hood(front: false)
        // The nose is on the far side of the open doorway. Hold it there
        // until both feet have crossed, including a right-to-left approach.
        if closure<0.5 {art.mask()}
    }

    static func front(_ g: CGContext, closure: CGFloat, power: CGFloat, boarding: CGFloat = 1) {
        let art = ShuttleArt(g, closure, power)
        art.prepare()
        defer { g.restoreGState() }
        art.hood(front: true)
        if closure>=0.5 {art.mask()}
        else if closure>0 {
            g.saveGState()
            g.setAlpha(min(1,closure*2))
            g.beginTransparencyLayer(in:CGRect(x:325,y:-865,width:840,height:1230),auxiliaryInfo:nil)
            art.mask()
            g.endTransparencyLayer()
            g.restoreGState()
        }
        art.door(min(1,max(0,boarding)))
    }

    private let g: CGContext
    private let closed, thrust: CGFloat
    private let plum = 0x431932, ruby = 0xf32240, wine = 0xb00839
    private let white = 0xfffdfb, lilac = 0xdcd8ec, coral = 0xff8590
    private init(_ g: CGContext, _ closure: CGFloat, _ power: CGFloat) {
        self.g = g
        closed = min(1,max(0,closure))
        thrust = min(1,max(0,power))
    }
    private func prepare() {
        g.saveGState()
        g.setLineJoin(.round)
        g.setLineCap(.round)
    }
    private func color(_ rgb: Int, _ opacity: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(rgb >> 16)/255, green: CGFloat((rgb >> 8) & 255)/255,
                blue: CGFloat(rgb & 255)/255, alpha: opacity)
    }

    // Each segment is a line, quadratic or cubic, with the endpoint last.
    private func path(_ segments: [[CGFloat]]) {
        for s in segments {
            let to = CGPoint(x:s[s.count-2], y:s[s.count-1])
            switch s.count {
            case 6: g.addCurve(to:to, control1:.init(x:s[0],y:s[1]), control2:.init(x:s[2],y:s[3]))
            case 4: g.addQuadCurve(to:to, control:.init(x:s[0],y:s[1]))
            default:
                if g.isPathEmpty { g.move(to:to) } else { g.addLine(to:to) }
            }
        }
    }
    private func fill(_ rgb: Int, _ segments: [[CGFloat]], _ edge: CGFloat = 0, alpha: CGFloat = 1) {
        path(segments)
        g.closePath()
        g.setFillColor(color(rgb,alpha))
        if edge > 0 {
            g.setLineWidth(edge)
            g.setStrokeColor(color(plum))
            g.drawPath(using:.fillStroke)
        } else { g.fillPath() }
    }
    private func stroke(_ rgb: Int, _ w: CGFloat, _ segments: [[CGFloat]], alpha: CGFloat = 1) {
        path(segments)
        g.setLineWidth(w)
        g.setStrokeColor(color(rgb,alpha))
        g.strokePath()
    }
    private func circle(_ rgb: Int, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        g.setFillColor(color(rgb))
        g.fillEllipse(in:.init(x:x-r,y:y-r,width:2*r,height:2*r))
    }
    private func glow(_ rgb: Int, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ alpha: CGFloat) {
        guard alpha > 0 else { return }
        let colors = [color(rgb,alpha),color(rgb,0)] as CFArray
        let grad = CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB)!, colors:colors, locations:nil)!
        let center=CGPoint(x:x,y:y)
        g.drawRadialGradient(grad, startCenter:center, startRadius:0, endCenter:center, endRadius:r, options:[])
    }

    // Nozzle coordinates stay fixed as the airframe pitches. The trail
    // renderer can use the same centres on both approach and departure.
    private func engine(at center: CGPoint, length: CGFloat) {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x:center.x,y:center.y)
        g.rotate(by:-32 * .pi / 180)
        fill(0x64485f, [[-20,-72],[205,-106],[197,106],[-20,72]],16)
        fill(lilac, [[-20,-72],[153,-100],[124,-53],[-20,-36]])
        fill(plum, [[-20,-72],[-75,-63,-75,63,-20,72],[30,62,30,-62,-20,-72]])
        fill(0x00acb3, [[-23,-57],[-60,-54,-60,54,-23,57],[9,49,9,-49,-23,-57]])
        guard thrust > 0 else { return }
        glow(0x17e7ff,-42,0,124,0.55*thrust)
        let l = 34 + length*thrust
        fill(0x07c8cf, [[-22,-53],[-0.44*l,-78,-l,0],[-0.44*l,78,-22,53],[4,38,4,-38,-22,-53]])
        fill(0x71fbff, [[-18,-45],[-0.44*l,-55,-0.94*l,-4],[-0.59*l,7,-0.36*l,34],[-23,37]])
        fill(0xfcfff8, [[-25,-36],[-0.34*l,-32,-0.77*l,0],[-0.32*l,12,-25,33],[0,16,0,-16,-25,-36]])
    }

    private func hull() {
        // Far-side sweep and the two engine nacelles.
        fill(wine, [[-1024,407],[-763,107,-481,54],[-104,170],[-405,380],[-634,427],[-555,368]],16)
        fill(ruby, [[-988,383],[-729,110,-439,80],[-764,309]])
        fill(white, [[-798,480],[-600,206,-197,117],[-162,444],[-374,500],[-705,637],[-690,501]],16)
        fill(lilac, [[-792,480],[-450,387],[-691,627],[-678,499]])
        fill(ruby, [[-769,458],[-647,290,-457,244],[-499,326],[-414,301],[-530,385]])
        fill(white, [[-525,582],[-269,275],[467,115],[534,290],[390,409],
                     [174,449,24,552],[-412,755],[-410,603]],16)
        fill(lilac, [[-397,736],[-68,486],[297,391],[4,557]])
        fill(ruby, [[-511,579],[-362,428],[-52,456],[-350,514],[-402,586]])
        fill(0x81728e, [[78,476],[313,294],[517,264],[321,405],[254,414],[112,506]])
        fill(white, [[92,468],[330,242],[535,227],[466,321],[393,318],[290,381]],14)
        fill(ruby, [[180,418],[381,245],[431,247],[326,340]])
    }

    private func seat(_ boarding: CGFloat) {
        fill(0x6b596b, [[-522,233],[-453,129],[-343,88],[-282,-188,-234,-216],
                         [-166,-256,125,-253,227,-184],[308,-95],[351,92],[529,130],
                         [427,339],[0,689],[-557,457]],17)
        fill(0x312137, [[-388,244],[-328,-89,-236,-136],[-118,-168,123,-174,242,-92],
                         [375,236],[291,417],[-324,498]],13)
        fill(0x8f8397, [[-260,-154],[-229,-218,121,-266,217,-178],[239,-115],
                         [160,-172,-163,-173,-260,-134]])
        fill(0x45384c, [[-207,-74],[-143,-91,120,-80,185,-58],[242,33],[-249,31]])
        fill(0x504052, [[-295,70],[239,70],[292,289],[-353,314]])
        stroke(0xa399af,10,[[-482,202],[-396,130],[-333,123],[-303,29]])
        stroke(0xf39a73,9,[[-293,-55],[-263,-100],[-216,-119]])
        // The well extends down to the lower limit of the boarding door.
        g.saveGState()
        defer {g.restoreGState()}
        g.translateBy(x:0,y:125)
        g.scaleBy(x:1,y:1-0.6*boarding)
        g.translateBy(x:0,y:-125)
        fill(0x302636,[[-460,193],[-187,465],[191,404],[449,129],[445,422],[276,684],
                       [116,759],[-265,744],[-506,582]],14)
        fill(0x51475b,[[-433,340],[-269,465],[272,453],[397,348],[257,645],
                        [-213,695],[-416,561]])
        stroke(0x8f8197,9,[[-251,657],[-215,615],[217,573],[260,594]])
    }


    private func hood(front: Bool) {
        g.saveGState()
        defer { g.restoreGState() }
        // The hinge at the forward lip is shared by the glass and its gasket.
        g.translateBy(x:495,y:185)
        g.rotate(by:(1-closed)*1.08)
        g.translateBy(x:-495,y:-185)
        let arch: [[CGFloat]] = [[-448,233],[-474,-555,253,-700,478,-80],[524,183]]
        let cap = arch + [[118,367,-448,233]]
        if !front {
            fill(0x174f6d,cap,18,alpha:0.78)
            stroke(plum,40,arch)
            stroke(lilac,24,arch)
            stroke(white,13,arch)
            stroke(0x444156,22,[[-448,233],[118,367,524,183]])
        }
        // The near pane enters the pilot's plane once the glass starts to
        // rotate. Until then all reflections are on the far side of the head.
        let u = min(1,closed/0.48)
        let mix = u*u*(3-2*u)
        let blend = front ? mix : 1-mix
        guard blend>0 else { return }
        fill(0x0ba2b9,cap,alpha:0.18*blend)
        fill(0x8bf4ff,[[-436,223],[-467,-433,126,-685,429,-163],
                       [130,-585,-374,-401,-381,216]],alpha:0.54*blend)
        fill(0xb6fcff,[[43,-397],[230,-389,432,-233,489,167],
                       [438,183],[334,-220,266,-317,43,-397]],alpha:0.60*blend)
        fill(white,[[101,-392],[263,-324,305,-231],[260,-273],[349,-147],
                    [285,-332,101,-392]],alpha:0.95*blend)
        fill(white,[[-354,-131],[-281,-328,-97,-365],[-158,-349],[-137,-375],
                    [-297,-300,-354,-131]],alpha:0.93*blend)
        stroke(0xfcffff,9,[[108,-389],[342,-344,439,-10]],alpha:0.88*blend)
        stroke(0xbffeff,9,[[-448,233],[118,367,524,183]],alpha:0.42*blend)
        if front {
            stroke(plum,40,arch,alpha:blend)
            stroke(lilac,24,arch,alpha:blend)
            stroke(white,13,arch,alpha:blend)
        }
    }

    private func crest() {
        let f = closed
        // Telescoping dorsal feathers ride up the back of the seat.
        g.saveGState()
        g.translateBy(x:0,y:440*(1-f))
        fill(wine,[[-730,-356],[-270,-601,107,-608,452,-297],
                   [509,-157],[87,-330],[-165,-397],[-391,-350]],14)
        fill(ruby,[[-702,-359],[-242,-589,89,-583,408,-324],
                   [48,-410],[-173,-413],[-424,-369]])
        fill(coral,[[-645,-370],[-334,-498,-90,-503],[-373,-472,-645,-370]])
        fill(white,[[-1010,-25],[-591,-418,-177,-404],[-490,-188],[-796,-137]],15)
        fill(lilac,[[-986,-45],[-598,-253,-342,-302],[-505,-192],[-790,-144]])
        fill(ruby,[[-1071,223],[-913,56,-703,-65],[-773,-71],
                   [-431,-372,-196,-441,72,-447],
                   [-314,-388,-412,-149,-438,218],[-719,185]],17)
        fill(wine,[[-1033,208],[-707,-38,-580,-40],[-710,50],[-502,-17],[-443,209],[-700,177]])
        fill(coral,[[-729,-79],[-501,-274,-332,-331],[-537,-225,-649,-104]])
        fill(white,[[-840,34],[-703,-56,-589,-66],[-739,-31]])
        g.restoreGState()
    }

    private func mask() {
        // Fixed nose and angular white face under the forward cant of the visor.
        fill(plum,[[432,118],[473,-154],[770,-51],[771,28],[830,50],[816,84],
                   [830,99],[817,112],[847,207],[677,175],[479,252],[379,207]],16)
        fill(white,[[539,35],[709,46],[743,26],[814,56],[798,83],[813,96],
                    [798,110],[833,190],[728,170],[624,141]])
        fill(lilac,[[539,35],[642,116],[724,129],[679,132],[725,155],
                    [827,190],[678,176],[596,147]])
        fill(plum,[[799,78],[749,90],[812,92],[797,89]])
        fill(wine,[[798,97],[773,97],[797,101]])
        fill(white,[[445,-18],[536,4],[616,133],[548,131],[573,166],
                    [482,126],[374,210]],10)
        fill(lilac,[[454,46],[535,104],[568,114],[542,122],[563,153],[467,129]])
        fill(ruby,[[419,66],[513,83],[588,185],[477,163],[409,130]],11)
        fill(wine,[[439,101],[522,100],[576,173],[469,141]])
        fill(white,[[449,100],[530,146],[586,243],[535,238],[471,208],[382,245]],12)
        fill(lilac,[[490,143],[530,170],[578,233],[511,206]])
        // Brow and lance. A sliding gold spear extends only after the glass
        // clears its guide. A separate flare is driven by engine power.
        fill(ruby,[[373,-302],[523,-286,763,-166,820,-30],
                   [768,2],[638,-74,452,-104]],16)
        fill(wine,[[452,-112],[627,-90,747,-39,811,-30],[769,-6],[636,-77,452,-101]])
        fill(white,[[669,-188],[759,-132,787,-62],[732,-106]])
        fill(coral,[[410,-290],[592,-251,652,-201],[526,-241]])
        let h = min(1,max(0,(closed-0.42)/0.58))
        if h>0 {
            g.saveGState()
            g.translateBy(x:471,y:-212)
            g.scaleBy(x:h,y:h)
            g.translateBy(x:-471,y:212)
            fill(ruby,[[377,-233],[656,-436],[1046,-785],[751,-360],[543,-102]],16)
            fill(white,[[651,-400],[1024,-761],[703,-356],[663,-274],[677,-353]],10)
            fill(0xffbd12,[[288,-239],[425,-273],[852,-611],[509,-115],
                           [411,-110],[444,-162],[490,-209],[396,-165],[426,-206]],13)
            fill(0xffee89,[[411,-123],[579,-282],[818,-578],[510,-133]])
            fill(white,[[554,-359],[780,-542],[653,-417]])
            fill(0xf25227,[[425,-275],[509,-336],[491,-300]])
            glow(0xffde6d,1042,-783,56,thrust)
            fill(0xffea7a,[[1044,-831],[1050,-791],[1089,-782],[1050,-776],[1042,-735],
                           [1035,-777],[997,-783],[1036,-790]],alpha:thrust)
            g.restoreGState()
        }
        fill(0xc0572c,[[541,-61],[668,-52,747,-2],[755,37],[683,11,619,12]])
        fill(0xffbd14,[[545,-58],[654,-49,732,-6],[748,27],[689,0,623,6]],alpha:0.46+0.54*closed)
        fill(0xfffaad,[[627,-36],[705,-17],[732,17],[671,-5]],alpha:closed)
        glow(0xffbc05,691,-11,101,0.68*thrust)
        stroke(0xfffee3,12,[[618,-42],[693,-16],[722,6]],alpha:thrust)
    }


    // The near guard slides into the ventral skirt. Its top edge is the
    // handhold and the occlusion boundary for boots during the step over.
    private func door(_ boarding: CGFloat) {
        let drop = 462*(1-boarding)
        let lock = 34*closed
        g.saveGState()
        defer {g.restoreGState()}
        let base = 795 - 350*boarding
        fill(0x352234,[[-510,197+drop-lock],[-327,234+drop-lock,-123,291+drop-lock,62,283+drop-lock],
                       [265,261+drop-lock,400,170+drop-lock,484,148+drop-lock],
                       [419,base-23],[390,base],[-390,base],[-496,base-49]],14)
        // A raised collar surrounds the pocket where the three near-side
        // armour vanes retract. The skirt is behind the vanes in flight.
        fill(white,[[-492,base-51],[-114,base-4],[234,base-21],[397,base-69],
                    [445,base-58],[391,base],[17,base+21],[-180,base+29],[-450,base]],16)
        fill(lilac,[[-278,base],[-150,base+21],[211,base-7]])
        fill(ruby,[[394,base-29],[386,base-6],[255,base]])
        // Fan the lower clipping curve outward as the covers telescope.
        let lip: [[CGFloat]] = [[567,704-304*boarding], [390,base],[210,base+10],
                                [-101,811],[-472,790],[-680,731]]
        path([[-720,30], [570,30]] + lip)
        g.closePath();g.clip()
        if boarding<1 {
            g.beginTransparencyLayer(in: .init(x:-680,y:60,width:1250,height:770), auxiliaryInfo:nil)
        }
        g.translateBy(x:0,y:drop-lock)
        fill(plum,[[-548,192],[-338,222,-120,302,62,285],[262,262,400,176,491,143],
                   [488,305],[227,505],[-109,600],[-407,574],[-525,463]],16)
        fill(0x817285,[[-540,201],[-325,228,-116,312,59,295],
                       [251,275,400,184,483,157],[457,219],[42,371],[-455,319]])
        fill(white,[[-535,218],[-305,253,-124,334,62,310],[203,293,336,239,435,191],
                    [398,247],[43,388],[-448,343]])
        fill(ruby,[[-599,234],[-480,218],[-251,308],[-159,331],[-27,340],[101,488],
                   [-107,547],[-412,577],[-509,502]],15)
        fill(coral,[[-559,246],[-472,233],[-290,299],[-422,272]])
        fill(wine,[[-506,489],[-165,353],[-21,355],[84,478],[-298,535]])
        fill(white,[[-620,467],[-477,327,-274,308,-129,338],
                    [-47,405],[-269,452],[-358,477],[-570,524],[-528,469]],15)
        fill(lilac,[[-598,462],[-276,383,-134,352],[-50,406],[-204,481],[-554,511],[-498,455]])
        fill(white,[[-421,603],[-213,497,-182,400,-78,334],[62,338],[47,442],[-125,608],
                    [-383,722],[-309,601]],16)
        fill(ruby,[[-350,558],[-109,338],[-13,337],[-73,398],[-150,429],[-251,523]])
        fill(lilac,[[-365,704],[-226,576,-165,481],[-129,553],[15,425],[-123,597]])
        fill(white,[[-99,724],[49,466],[7,481],[-99,338],[130,292,277,243,426,181],
                    [499,198],[530,282],[426,340],[369,340],[339,405],[193,519]],18)
        fill(lilac,[[-62,682],[115,443],[57,472],[249,319],[447,211],[365,349],
                    [331,399],[192,506]])
        fill(white,[[231,370],[311,322],[249,442],[137,530]])
        fill(ruby,[[-61,341],[171,307,400,193],[453,204],[172,350],[46,440]])
        fill(coral,[[103,328],[329,237],[223,301]])
        fill(ruby,[[-69,691],[95,444],[200,365],[121,469]])
        fill(wine,[[383,319],[479,254],[511,273],[429,326]])
        if boarding<1 {
            // Cut the reveal line to the vanes, keeping the air gaps clear.
            g.translateBy(x:0,y:lock-drop)
            g.setBlendMode(.sourceAtop)
            stroke(plum,25,lip,alpha:min(1,(1-boarding)*8))
            g.setBlendMode(.normal)
            g.endTransparencyLayer()
        }
    }
}
