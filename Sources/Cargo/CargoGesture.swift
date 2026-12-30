import AppKit

/// AppKit can send native magnification, pairs of indirect touches, or both.
/// Track their boundaries independently. Never depend on a final lift arriving.
struct CargoGesture {
    enum Result {case none, open, close, resize}
    private(set) var total: CGFloat = 0
    private var nativeClaimed = false
    private var resize: Bool?
    private var lastNative = -Double.infinity
    private var lastTouch = -Double.infinity
    private var contacts: (span: CGFloat, center: CGPoint)?
    private var identities = Set<AnyHashable>()
    private var claimedPair = false
    private var pairRejected = false
    private var lastAction: (value:Result, raw:Bool, at:TimeInterval)?
    private static let gap = 0.45

    func pairState(_ points:[CGPoint])->String {
        if pairRejected {return "rejected"}
        if claimedPair {return "claimed"}
        guard let initial=contacts,points.count==2 else {return "waiting"}
        let a=points[0],b=points[1]
        let delta=hypot(a.x-b.x,a.y-b.y)-initial.span
        let travel=hypot((a.x+b.x)/2-initial.center.x,(a.y+b.y)/2-initial.center.y)
        return String(format:"delta=%.1f threshold=%.1f drift=%.1f",delta,max(7,initial.span*0.08),travel)
    }

    private mutating func releasePair() {
        contacts=nil;identities.removeAll();claimedPair=false;pairRejected=false
    }

    private mutating func claim(_ action:Result, raw:Bool, at time:TimeInterval)->Result {
        if contacts != nil {claimedPair=true}
        if resize != nil {nativeClaimed=true}
        // A native packet can trail the last contact, or vice versa. Match
        // only echoes from the other channel, never a quick opposite gesture.
        if let previous=lastAction, previous.raw != raw, previous.value == action,
           (0...0.12).contains(time-previous.at) {
            lastAction=nil
            return .none
        }
        lastAction=(action,raw,time)
        return action
    }

    mutating func update(_ increment: CGFloat, phase: NSEvent.Phase, preferCargo: Bool, option: Bool,
                         at time: TimeInterval = ProcessInfo.processInfo.systemUptime,
                         intent:Result? = nil) -> Result {
        if time < lastTouch || time-lastTouch > Self.gap {releasePair()}
        if phase.contains(.began) || resize == nil || time-lastNative > Self.gap || time < lastNative {
            total = 0
            nativeClaimed=false
            resize = !preferCargo || option
        }
        lastNative=time
        defer {
            if phase.contains(.ended) || phase.contains(.cancelled) {resize=nil}
        }
        guard !phase.contains(.cancelled), increment.isFinite else {return .none}
        if resize == true {return .resize}
        guard !nativeClaimed else {return .none}
        total += increment
        // Small movement in the wrong direction must not consume the pinch.
        if intent == .close {total=min(0,total)}
        if intent == .open {total=max(0,total)}
        guard abs(total)>=0.08 else {return .none}
        return claim(total>0 ? .open:.close,raw:false,at:time)
    }

    /// Include stationary thumbs and use the last frame before lift. A pair
    /// replacing an old contact in the same event is not a three-finger swipe.
    @MainActor mutating func packet(_ event:NSEvent, in view:NSView? = nil, enabled:Bool,
                                    intent:Result?, trace:PinchTrace?, source:String) -> Result? {
        let samples=event.touches(matching:view == nil ? .any:.touching,in:view).filter{$0.type == .indirect}
        let ended=samples.filter{$0.phase.contains(.ended)}.count
        let cancelled=samples.contains{$0.phase.contains(.cancelled)}
        let began=samples.contains{$0.phase.contains(.began)}
        trace?.stream("packet."+source,
            "contacts=\(samples.count) resting=\(samples.filter{$0.isResting}.count) began=\(began) ended=\(ended) cancelled=\(cancelled) enabled=\(enabled)",
            force:began || ended>0 || cancelled)
        if samples.isEmpty && view == nil {return nil} // allow responder fallback
        guard enabled,!cancelled,samples.count>=2 else {
            releasePair()
            return Result.none
        }
        let active=samples.count-ended
        let pair=active==2 && began ? samples.filter{!$0.phase.contains(.ended)}:samples
        let ids=Set(pair.compactMap{$0.identity as? AnyHashable})
        let now=event.timestamp
        if began && pair.count==2 || !ids.isSubset(of:identities) || now<lastTouch || now-lastTouch>Self.gap {
            releasePair()
            trace?.stream("pair."+source,"new began=\(began) gap=\(now-lastTouch>Self.gap)")
        }
        identities=ids;lastTouch=now
        let points=pair.map{CGPoint(x:$0.normalizedPosition.x*$0.deviceSize.width,
                                    y:$0.normalizedPosition.y*$0.deviceSize.height)}
        let action=touching(points,enabled:true,at:now,intent:intent)
        trace?.stream("touch."+source,"count=\(points.count) enabled=true pair=\(pairState(points)) result=\(action)",
                      force:action != .none || began || ended>0)
        if active<2 {releasePair()}
        return action
    }

    mutating func touching(_ points:[CGPoint],enabled:Bool,at time:TimeInterval,
                           intent:Result? = nil) -> Result {
        if time<lastTouch || time-lastTouch>Self.gap {releasePair()}
        lastTouch=time
        guard points.count>=2 else {releasePair();return .none}
        guard enabled,points.count==2 else {pairRejected=true;contacts=nil;return .none}
        guard !pairRejected,!claimedPair else {return .none}
        let a=points[0],b=points[1]
        let span=hypot(a.x-b.x,a.y-b.y)
        let center=CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2)
        guard span.isFinite,span>0 else {return .none}
        guard let initial=contacts else {
            contacts=(span,center)
            return .none
        }
        let change=span-initial.span
        let travel=hypot(center.x-initial.center.x,center.y-initial.center.y)
        if travel>10 && travel>abs(change)*1.2 {
            pairRejected=true
            return .none
        }
        guard abs(change)>=max(7,initial.span*0.08),travel<=abs(change)*0.8+1 else {return .none}
        let action:Result=change>0 ? .open:.close
        if let intent,action != intent {
            contacts=(span,center)
            return .none
        }
        return claim(action,raw:true,at:time)
    }
}

/// A nonactivating pet can be under the pointer while another app is key.
/// Observe magnification and trackpad gesture packets only while 02 is hovered.
/// A covered pet, a transparent corner or an unrelated window must not react.
@MainActor final class PetPinchWatch {
    private var local: Any?
    private var outside: Any?
    private var watching = false
    var status:String {watching ? "local=\(local != nil) external=\(outside != nil)":"off"}
    func hover(_ view: PetSurface, enabled: Bool) {
        guard enabled != watching else {return}
        stop()
        guard enabled else {return}
        watching = true
        local = NSEvent.addLocalMonitorForEvents(matching: [.magnify,.gesture]) { [weak view] event in
            view?.cargo?.trace.eventReceived(event,source:"watchLocal")
            guard let view else {return event}
            // Some magnify events target our panel but never reach sendEvent.
            // Take those here exactly once. Generic events still reach AppKit.
            if event.window === view.window && event.type == .gesture {return event}
            guard view.receiveForwardedPinch(event) else {return event}
            return nil
        }
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.magnify,.gesture]) { [weak view] event in
            view?.cargo?.trace.eventReceived(event,source:"watchExternal")
            _ = view?.receiveForwardedPinch(event)
        }
    }
    func stop() {
        if let local {NSEvent.removeMonitor(local)}
        if let outside {NSEvent.removeMonitor(outside)}
        local = nil
        outside = nil
        watching = false
    }
}

/// These layers are part of the existing hit-tested pet, never another desktop window.
@MainActor final class CargoTarget {
    private let badge=CALayer()
    private let ring=CAShapeLayer()
    private var count = -1
    var hovering=false
    var visible:Bool {badge.superlayer != nil}
    func contains(_ point:CGPoint)->Bool {visible && badge.frame.contains(point)}
    func reset() {hovering=false;ring.removeFromSuperlayer();badge.removeFromSuperlayer()}

    func refresh(in view:NSView, items:Int, show:Bool) {
        guard let host=view.layer, !view.bounds.isEmpty else {return}
        let bounds=view.bounds
        if hovering {
            if ring.superlayer==nil {
                ring.fillColor=NSColor.systemPink.withAlphaComponent(0.07).cgColor
                ring.strokeColor=NSColor(calibratedRed:0.83,green:0.24,blue:0.32,alpha:0.96).cgColor
                ring.lineWidth=2;ring.lineDashPattern=[5,4];ring.zPosition=11
                ring.path=CGPath(roundedRect:bounds.insetBy(dx:3,dy:3),cornerWidth:18,cornerHeight:18,transform:nil)
                host.addSublayer(ring)
            }
        } else {ring.removeFromSuperlayer()}
        guard show && (items>0 || hovering) else {badge.removeFromSuperlayer();return}
        let value=hovering ? -2:items
        if value != count {
            count=value
            let label=hovering ? "＋" : (items>99 ? "99+":String(items))
            let size=NSSize(width:44,height:23)
            let drawing=NSImage(size:size,flipped:false) { rect in
                let color=NSColor(calibratedRed:0.76,green:0.19,blue:0.27,alpha:1)
                let capsule=NSBezierPath(roundedRect:rect.insetBy(dx:1,dy:1),xRadius:11,yRadius:11)
                NSColor(calibratedRed:1,green:0.977,blue:0.964,alpha:1).setFill();capsule.fill()
                color.withAlphaComponent(0.75).setStroke();capsule.stroke()
                NSImage(systemSymbolName:"shippingbox.fill",accessibilityDescription:nil)?
                    .withSymbolConfiguration(.init(paletteColors:[color]))?
                    .draw(in:NSRect(x:6,y:5,width:13,height:13))
                let attr:[NSAttributedString.Key:Any]=[.font:NSFont.monospacedDigitSystemFont(ofSize:10,weight:.semibold),.foregroundColor:color]
                let width=(label as NSString).size(withAttributes:attr).width
                (label as NSString).draw(at:NSPoint(x:29-width/2,y:5.5),withAttributes:attr)
                return true
            }
            badge.contentsScale=view.window?.backingScaleFactor ?? 2
            badge.contents=drawing.layerContents(forContentsScale:badge.contentsScale)
            badge.zPosition=12
        }
        CATransaction.begin();CATransaction.setDisableActions(true)
        badge.frame=CGRect(x:bounds.midX-22,y:bounds.maxY-24,width:44,height:23)
        if !visible {host.addSublayer(badge)}
        CATransaction.commit()
    }
}
