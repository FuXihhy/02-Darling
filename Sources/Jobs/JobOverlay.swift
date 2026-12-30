import AppKit
import SwiftUI

/// Only the bubble and the actual cards receive clicks. The brief in-flight
/// surface is a scaled copy of the card view with mouse input disabled.
@MainActor
private final class WorkPanel: NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}

    init(size: CGSize) {
        super.init(contentRect:CGRect(origin:.zero,size:size),
                   styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        title="02の仕事"
        backgroundColor = .clear
        level = .floating
        isOpaque=false
        hasShadow=false
        hidesOnDeactivate=false
        isReleasedWhenClosed=false
        animationBehavior = .none
        collectionBehavior=[.canJoinAllSpaces,.ignoresCycle]
        #if QA
        alphaValue=0
        ignoresMouseEvents=true
        #endif
    }
}

/// Motion is parameterized in both directions so a second tap reverses the
/// same path. Keep the stack's aspect ratio from the first frame to the last.
struct JobFold {
    let frame:CGRect
    let opacity:CGFloat

    init(cards:CGRect,bubble:CGRect,progress:CGFloat) {
        let t=min(1,max(0,progress))
        let u=t*t*(3-2*t)
        let arc=sin(.pi*u)
        let initial=min(bubble.width*0.68/cards.width,bubble.height*0.54/cards.height)
        let scale=initial+(1-initial)*u
        let w=cards.width*scale,h=cards.height*scale
        let x=bubble.midX+(cards.midX-bubble.midX)*u
        let y=bubble.midY+(cards.midY-bubble.midY)*u+arc*10
        frame=CGRect(x:x-w/2,y:y-h/2,width:w,height:h)
        let alpha=min(1,u/0.60)
        opacity=alpha*alpha*(3-2*alpha)
    }
}

@MainActor
final class JobOverlay {
    private(set) var panel:NSPanel?
    private(set) var bubble:NSPanel?
    private(set) var flight:NSPanel?
    private var arrow:JobBubblePlacement.Tail?
    private var timer:Timer?
    private var progress:CGFloat=1
    private var last:TimeInterval=0
    private var folded=false
    private var customPosition=false
    private var lastSize:CGSize?
    #if QA
    var reduceMotion:Bool?
    var testProgress:CGFloat {progress}
    #endif
    private var animate:Bool {
        #if QA
        if let reduceMotion {return !reduceMotion}
        #endif
        return !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func beginDrag() {customPosition=true}
    func reposition() {customPosition=false}

    func removeThought(collapsed:Bool) {
        cancelFlight()
        if collapsed {panel?.orderOut(nil)}
        bubble?.orderOut(nil)
        bubble?.contentView=nil
        arrow=nil
    }

    func dismiss() {removeThought(collapsed:true)}

    func tearDown() {
        dismiss()
        panel?.contentView=nil
        panel=nil
        bubble=nil
        arrow=nil
        lastSize=nil
        customPosition=false
    }

    private func cards(for store:JobStore) -> NSPanel {
        if let panel {return panel}
        let win=WorkPanel(size:CGSize(width:JobStore.floatingWidth,height:54))
        let host=NSHostingView(rootView:DarlingJobFloat(store:store))
        host.sizingOptions = [.intrinsicContentSize]
        win.contentView=host
        panel=win
        return win
    }

    private func thought(for store:JobStore, placement:JobBubblePlacement) -> NSPanel {
        let win=bubble ?? WorkPanel(size:JobBubblePlacement.size)
        if arrow != placement.tail {
            let host=NSHostingView(rootView:WorkBubble(store:store,tail:placement.tail))
            host.sizingOptions=[]
            win.contentView=host
            arrow=placement.tail
        }
        win.canHide=false
        if let behavior=store.petBehavior?(),win.collectionBehavior != behavior {
            win.collectionBehavior=behavior
        }
        let level: NSWindow.Level = store.petLevel?() ?? .floating
        if win.level != level {win.level=level}
        if win.frame != placement.frame {win.setFrame(placement.frame,display:true)}
        bubble=win
        return win
    }

    func layout(_ store:JobStore,requestAnimation:Bool,remeasure:Bool) {
        let anchor=store.petFrame?()
        folded=store.collapsed
        if anchor == nil {
            removeThought(collapsed:folded)
            if folded {return}
        }
        let screen=anchor.flatMap { pet in
            NSScreen.screens.first { $0.frame.contains(CGPoint(x:pet.midX,y:pet.midY)) }
                ?? NSScreen.screens.first { $0.frame.intersects(pet) }
        } ?? NSScreen.main
        guard let visible=(customPosition ? panel?.screen?.visibleFrame:nil) ?? screen?.visibleFrame else {return}
        let limit=min(4,max(1,Int((visible.height-52)/112)))
        let limitChanged=store.setCardLimit(limit)
        let win=cards(for:store)
        if let host=win.contentView, remeasure || lastSize==nil || limitChanged {
            host.layoutSubtreeIfNeeded()
            lastSize=CGSize(width:JobStore.floatingWidth,height:max(54,ceil(host.fittingSize.height)))
        }
        guard let size=lastSize else {return}
        let frame=JobStore.floatingFrame(size:size,in:visible,anchor:anchor,dragged:customPosition ? win.frame:nil)
        if win.frame != frame {win.setFrame(frame,display:true)}
        guard let anchor else {settle();return}
        let position=JobBubblePlacement(pet:anchor,panel:win.frame,workArea:screen?.visibleFrame ?? visible)
        let dot=thought(for:store,placement:position)
        let wasVisible=win.isVisible || dot.isVisible
        if !dot.isVisible {dot.orderFrontRegardless()}
        if flight != nil && animate {return}
        if requestAnimation,wasVisible,win.isVisible==folded,animate,
           beginFlight(cards:win,bubble:dot) {return}
        settle()
    }

    private func beginFlight(cards:NSPanel,bubble:NSPanel) -> Bool {
        guard let view=cards.contentView else {return false}
        view.layoutSubtreeIfNeeded()
        let bounds=view.bounds
        guard !bounds.isEmpty,let rep=view.bitmapImageRepForCachingDisplay(in:bounds) else {return false}
        view.cacheDisplay(in:bounds,to:rep)
        let image=NSImage(size:bounds.size)
        image.addRepresentation(rep)
        let preview=WorkPanel(size:bounds.size)
        preview.ignoresMouseEvents=true
        preview.collectionBehavior.insert(.transient)
        let picture=NSImageView()
        picture.imageScaling = .scaleAxesIndependently
        picture.image=image
        preview.contentView=picture
        flight=preview
        progress=folded ? 1:0
        last=ProcessInfo.processInfo.systemUptime
        renderFlight()
        preview.orderFrontRegardless()
        cards.orderOut(nil)
        let ticker=Timer(timeInterval:1.0/60,repeats:true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {timer.invalidate();return}
                self.step()
            }
        }
        timer=ticker
        RunLoop.main.add(ticker,forMode:.common)
        return true
    }

    private func step() {
        let now=ProcessInfo.processInfo.systemUptime
        progress=min(1,max(0,progress+(now-last)/(folded ? -0.265:0.305)))
        last=now
        if !animate || (folded ? progress<=0:progress>=1) {settle()}
        else {renderFlight()}
    }

    private func renderFlight() {
        guard let panel,let bubble,let flight else {return}
        let sample=JobFold(cards:panel.frame,bubble:bubble.frame,progress:progress)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flight.contentView?.alphaValue=sample.opacity
        flight.setFrame(sample.frame,display:true)
        CATransaction.commit()
    }

    private func cancelFlight() {
        timer?.invalidate()
        timer=nil
        flight?.orderOut(nil)
        flight?.contentView=nil
        flight=nil
    }

    private func settle() {
        progress=folded ? 0:1
        if folded {panel?.orderOut(nil)}
        else if panel?.isVisible != true {panel?.orderFrontRegardless()}
        cancelFlight()
    }
}
