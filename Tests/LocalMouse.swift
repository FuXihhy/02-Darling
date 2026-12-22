import AppKit

// Test-only events inside the current process. AppKit can change the transform
// between a synthetic event's initializer and locationInWindow on scaled screens.
// Check that the delivered point is the requested one, even on a hidden window.
@MainActor
func localClickEvent(_ type: NSEvent.EventType, in window: NSWindow, at point: CGPoint,
                     time: TimeInterval, count: Int = 1, queued: Bool = true) -> NSEvent {
    precondition(window.alphaValue == 0 && window.ignoresMouseEvents)
    func event(_ origin: CGPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: origin, modifierFlags: [],
            timestamp: time + (type == .leftMouseUp ? 0.03 : 0),
            windowNumber: window.windowNumber, context: nil, eventNumber: 102,
            clickCount: count, pressure: 1)!
    }
    if !queued { return event(point) }
    // Probe only our invisible test window. The queue can reproject synthetic
    // events if the screen scale or the window frame changes mid-measurement.
    // Wait for two consistent measurements. Never retry a view action.
    func roundTrip(_ origin: CGPoint) -> CGPoint? {
        NSApp.postEvent(event(origin), atStart: true)
        let mask: NSEvent.EventTypeMask = type == .leftMouseDown ? .leftMouseDown : .leftMouseUp
        guard let result = NSApp.nextEvent(matching: mask, until: Date(timeIntervalSinceNow:0.05),
                                           inMode: .default, dequeue: true) else { return nil }
        precondition(result.windowNumber == window.windowNumber)
        return result.locationInWindow
    }
    func matches(_ value:CGPoint?) -> Bool {
        guard let value else {return false}
        return hypot(value.x-point.x,value.y-point.y)<0.25
    }
    for attempt in 0..<5 {
        if attempt>0 {RunLoop.main.run(until:Date(timeIntervalSinceNow:0.025))}
        guard let observed=roundTrip(point) else {continue}
        if matches(observed),matches(roundTrip(point)) {return event(point)}
        guard let sample=roundTrip(CGPoint(x:point.x+100,y:point.y+100)) else {continue}
        let sx=(sample.x-observed.x)/100, sy=(sample.y-observed.y)/100
        guard sx>0,sy>0 else {continue}
        let corrected=CGPoint(x:point.x+(point.x-observed.x)/sx,y:point.y+(point.y-observed.y)/sy)
        if matches(roundTrip(corrected)),matches(roundTrip(corrected)) {return event(corrected)}
    }
    preconditionFailure("Could not stabilize the queued test point within 0.25 pt")
}
