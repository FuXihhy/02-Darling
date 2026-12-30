import AppKit

/// A non-interactive, short-lived canvas. No second pet, screen capture,
/// desktop-sized bitmap cache or input grab is needed for a flight.
@MainActor private final class ShuttleCanvas: NSView {
    let scene:FlightScene
    let crop:CGRect
    var progress:Double=0 { didSet {needsDisplay=true} }
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {false}

    init(_ shot:FlightScene) {
        scene=shot
        var r=shot.home
        for i in 0...48 {
            let frame=shot.frame(shot.duration*Double(i)/48)
            if frame.opacity>0 {
                r=r.union(CGRect(x:-1220,y:-1040,width:2440,height:2170).applying(frame.hull))
            }
            if frame.t<1.3 {
                r=r.union(CGRect(x:-155,y:-225,width:1390,height:1770).applying(frame.pilot))
            }
        }
        crop=r.insetBy(dx:-18,dy:-18).integral.intersection(shot.area)
        super.init(frame:CGRect(origin:.zero,size:crop.size))
        wantsLayer=true
    }
    required init?(coder:NSCoder){nil}
    override func draw(_ dirtyRect:NSRect) {
        guard let g=NSGraphicsContext.current?.cgContext else {return}
        g.clear(dirtyRect)
        g.saveGState()
        g.translateBy(x:-crop.minX,y:-crop.minY)
        scene.draw(g,at:progress)
        g.restoreGState()
    }
}

@MainActor final class ShuttleTrip {
    private var timer:Timer?
    private var window:NSPanel?
    private var canvas:ShuttleCanvas?
    private weak var petPanel:PetPanel?
    private var originalAlpha:CGFloat=1
    private var then:TimeInterval=0
    private var target=false
    private var previousHeight=0.0
    var active:Bool {canvas != nil}
    var onWelcome:(()->Void)?

    func request(_ visible:Bool, panel:PetPanel, isolated:Bool) {
        let pet=panel.pet
        guard pet.visible != visible else {return}
        if active {
            // Reverse from the exact previous sample. The old completion
            // cannot race a second press of the menu-bar command.
            target=visible
            pet.visible=visible
            freeze()
            return
        }
        panel.prepareFlight()
        let allow = !pet.presenting && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion &&
            !(pet.hideFullScreen && NSApp.currentSystemPresentationOptions.contains(.fullScreen))
        guard allow, visible || panel.isVisible else {pet.visible=visible;return}
        originalAlpha=panel.alphaValue
        target=visible
        if visible {
            // Resolve saved edge, size and current screen before take-off.
            panel.alphaValue=0
            pet.play(nil)
            pet.visible=true
        }
        guard panel.isVisible, let area=panel.screen?.visibleFrame,area.intersects(panel.frame) else {
            panel.alphaValue=originalAlpha;pet.visible=visible;return
        }
        let pose=visible ? PetPose(routine:nil,breathing:false,headset:pet.audio,edge:pet.edge) : panel.surface.currentPose()
        let local=CGRect(x:panel.frame.minX-area.minX,y:area.maxY-panel.frame.maxY,width:panel.frame.width,height:panel.frame.height)
        let scene=FlightScene(area:CGRect(origin:.zero,size:area.size),home:local,pose:pose,inbound:visible)
        let view=ShuttleCanvas(scene)
        view.progress=visible ? scene.duration:0
        let frame=CGRect(x:area.minX+view.crop.minX,y:area.maxY-view.crop.maxY,width:view.crop.width,height:view.crop.height)
        let w=NSPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        w.isOpaque=false;w.backgroundColor = .clear;w.hasShadow=false
        w.hidesOnDeactivate=false;w.canHide=false;w.isReleasedWhenClosed=false;w.animationBehavior = .none
        w.ignoresMouseEvents=true;w.level=panel.level
        w.collectionBehavior=panel.collectionBehavior
        w.contentView=view
        if isolated {w.alphaValue=0}
        petPanel=panel;canvas=view;window=w
        previousHeight=pet.height
        w.orderFrontRegardless();view.display()
        if !visible {pet.visible=false;pet.play(nil)}
        freeze()
        then=ProcessInfo.processInfo.systemUptime
        let clock=Timer(timeInterval:1.0/60,repeats:true) { [weak self] clock in
            MainActor.assumeIsolated {
                guard let self else {clock.invalidate();return}
                self.advance(at:ProcessInfo.processInfo.systemUptime)
            }
        }
        timer=clock;RunLoop.main.add(clock,forMode:.common)
    }

    private func freeze() {
        petPanel?.alphaValue=0
        petPanel?.ignoresMouseEvents=true
        petPanel?.surface.pause(true)
    }

    func advance(at time:TimeInterval) {
        guard let view=canvas,let panel=petPanel else {finish();return}
        let pet=panel.pet
        guard !pet.presenting,pet.height==previousHeight,pet.visible==target,
              pet.edge==view.scene.resting.edge,!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              !(pet.hideFullScreen && NSApp.currentSystemPresentationOptions.contains(.fullScreen)) else {
            finish();return
        }
        let dt=max(0,time-then)
        then=time
        // Modest slow-down for the return to give the boots time to land.
        let value=view.progress+(target ? -dt*0.94:dt)
        view.progress=min(view.scene.duration,max(0,value))
        if value<=0 && target || value>=view.scene.duration && !target {
            finish(greet:target)
        }
    }

    func finish(greet:Bool=false) {
        guard let rest=canvas?.scene.resting else {return}
        timer?.invalidate();timer=nil
        let panel=petPanel
        petPanel=nil;canvas=nil
        if let panel {
            if panel.pet.visible && panel.isVisible {
                panel.surface.resumeFromFlight(rest)
                panel.ignoresMouseEvents=panel.pet.pass
            }
            panel.alphaValue=originalAlpha
            panel.onMove?()
        }
        window?.orderOut(nil);window=nil
        if greet, panel?.isVisible==true {onWelcome?()}
    }

    #if QA
    var position:Double? {canvas?.progress}
    var clickThrough:Bool {window?.ignoresMouseEvents==true && window?.alphaValue==0}
    #endif
}
