import AppKit
import SwiftUI

struct OrbitSettings: View {
    @ObservedObject var pet: PetControls
    @State private var preview = false

    private var percent: String { "\(Int((pet.orbitScale * 100).rounded()))%" }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:10) {
                Text("右键圆环大小")
                Slider(value:Binding(get:{pet.orbitScale},set:{
                    pet.orbitScale=$0
                    preview=true
                }),in:OrbitMetrics.range,step:0.05)
                    .accessibilityLabel("右键圆环大小").accessibilityValue(percent)
                Text(percent).monospacedDigit().frame(width:44,alignment:.trailing)
                Button(preview ? "收起预览":"预览效果") {preview.toggle()}
                    .controlSize(.small)
                Button {
                    pet.orbitScale=OrbitMetrics.normal
                } label:{
                    Image(systemName:"arrow.counterclockwise")
                }.buttonStyle(.plain)
                 .disabled(abs(pet.orbitScale-OrbitMetrics.normal)<0.0001)
                 .accessibilityLabel("恢复默认圆环大小").help("恢复默认圆环大小（70%）")
            }
            if preview {
                OrbitPreview(scale:pet.orbitScale).frame(maxWidth:.infinity).frame(height:208)
                    .clipShape(RoundedRectangle(cornerRadius:12))
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }.padding(.vertical,2)
    }
}

/// A passive preview. Use the exact desktop badge sizes, independent of the
/// pet's position or window scale, without opening a second menu on screen.
private struct OrbitPreview: NSViewRepresentable {
    let scale:Double
    func makeNSView(context:Context) -> OrbitSample {OrbitSample()}
    func updateNSView(_ view:OrbitSample,context:Context) {view.scale=scale}
}

@MainActor final class OrbitSample: NSView {
    var scale = OrbitMetrics.normal {didSet {if oldValue != scale {needsDisplay=true}}}
    override var isFlipped: Bool {true}
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay=true
    }
    override func draw(_ dirtyRect:NSRect) {
        let dark=effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        let first=dark ? NSColor(red:0.16,green:0.18,blue:0.30,alpha:1) :
            NSColor(red:0.80,green:0.83,blue:0.94,alpha:1)
        let last=dark ? NSColor(red:0.37,green:0.28,blue:0.40,alpha:1) :
            NSColor(red:1,green:0.90,blue:0.85,alpha:1)
        NSGradient(starting:first,ending:last)?.draw(in:bounds,angle:90)
        let m=OrbitMetrics(scale)
        let radius=96*m.scale
        let origin=CGPoint(x:bounds.midX,y:(bounds.height-radius-m.halfPanel+34)/2)
        let arc=OrbitLayout(metrics:m,origin:origin,radius:radius,axis:.pi/2,step:65 * .pi/180)
        OrbitArt.rail(arc,frame:bounds,progress:1,dark:dark)
        for item in OrbitChoice.allCases {
            let p=arc.center(of:item)
            OrbitArt.badge(item,center:CGPoint(x:p.x,y:bounds.height-p.y),
                           metrics:m,dark:dark,progress:1,highlight:0)
        }
        guard let g=NSGraphicsContext.current?.cgContext else {return}
        let y=bounds.height-origin.y
        let portrait=NSBezierPath(ovalIn:CGRect(x:origin.x-26,y:y-26,width:52,height:52))
        NSColor.white.withAlphaComponent(0.78).setFill()
        portrait.fill()
        g.saveGState()
        portrait.addClip()
        Illustration.shared.draw(g,pose:PetPose(breathing:false),
                                 in:CGRect(x:origin.x-45,y:y-43,width:90,height:126))
        g.restoreGState()
        NSColor.white.withAlphaComponent(0.9).setStroke()
        portrait.lineWidth=1.25
        portrait.stroke()
    }
}
