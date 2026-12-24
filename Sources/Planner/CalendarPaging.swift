import AppKit
import SwiftUI

/// The sign is the displacement of the content, in view coordinates.
/// A touch gesture owns its axis until release, even when dragged backwards.
struct CalendarPan {
    let vertical: Bool
    let distance: CGFloat
    var released = false
    var cancelled = false
    var discrete = false
    var direction: Int { distance < 0 ? 1 : -1 }
    var commits: Bool { released && !cancelled && (discrete || abs(distance) >= 42) }

    static func page(_ count: Int, vertical: Bool = false) -> Self {
        .init(vertical: vertical, distance: -CGFloat(count), released: true, discrete: true)
    }
}

struct CalendarPaging {
    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var last: TimeInterval = -.infinity
    private var axis: Bool?
    private var ignored = false
    var tracking: Bool { axis != nil && !ignored }

    mutating func step(x dx: CGFloat, y dy: CGFloat, time: TimeInterval, precise: Bool,
                       phase: NSEvent.Phase = [], momentum: NSEvent.Phase = [],
                       allowVertical: Bool = true) -> CalendarPan? {
        guard momentum.isEmpty else { return nil }
        let discrete = phase.isEmpty
        if phase.contains(.began) || phase.contains(.mayBegin) ||
            (discrete && time - last > (precise ? 0.24 : 0.14)) {
            self = CalendarPaging()
        }
        last = time
        let end = phase.contains(.cancelled) || phase.contains(.ended)
        defer { if end { self = CalendarPaging() } }
        guard !ignored else { return nil }
        x += dx
        y += dy
        if axis == nil {
            let major = max(abs(x), abs(y))
            guard major >= (discrete ? (precise ? 42 : 0.5) : 5),
                  major > min(abs(x), abs(y)) * 1.15 else { return nil }
            let vertical = abs(y) > abs(x)
            if vertical && !allowVertical { ignored = true; return nil }
            axis = vertical
        }
        guard let vertical = axis else { return nil }
        if discrete { ignored = true }
        return CalendarPan(vertical: vertical, distance: vertical ? y : x, released: discrete || end,
                           cancelled: phase.contains(.cancelled), discrete: discrete)
    }
}

/// Observe only the active window. Keep date buttons, drop destinations and
/// the vertical agenda scroller available when no page gesture owns the input.
struct CalendarPagingArea: NSViewRepresentable {
    let vertical: Bool
    let mode: Int
    let page: (CalendarPan) -> Void

    func makeNSView(context: Context) -> CalendarPagingView { CalendarPagingView() }
    func updateNSView(_ view: CalendarPagingView, context: Context) {
        if view.mode != mode { view.paging = CalendarPaging() }
        view.mode = mode
        view.vertical = vertical
        view.page = page
    }
    static func dismantleNSView(_ view: CalendarPagingView, coordinator: ()) { view.stop() }
}

@MainActor final class CalendarPagingView: NSView {
    var vertical = true
    var mode = 0
    var page: ((CalendarPan) -> Void)?
    var paging = CalendarPaging()
    private var monitor: Any?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .swipe]) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.route(event) == true }
            return consumed ? nil : event
        }
    }
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        paging = CalendarPaging()
    }
    func route(_ event: NSEvent) -> Bool {
        guard let window, window === event.window, window.attachedSheet == nil,
              !isHiddenOrHasHiddenAncestor else { return false }
        let wheel = event.type == .scrollWheel
        let continuing = wheel && paging.tracking && !event.phase.contains(.began) && !event.phase.contains(.mayBegin)
        guard continuing || (bounds.intersection(visibleRect).contains(convert(event.locationInWindow, from: nil))
              && event.modifierFlags.intersection([.command, .control, .option]).isEmpty) else { return false }
        if !wheel {
            let dx = event.deltaX, dy = event.deltaY
            guard vertical || abs(dx) > abs(dy),
                  max(abs(dx), abs(dy)) > min(abs(dx), abs(dy)) * 1.15 else { return false }
            let upDown = abs(dy) > abs(dx)
            page?(.page((upDown ? dy : dx) < 0 ? 1 : -1, vertical: upDown))
            return true
        }
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        if let pan = paging.step(x: dx, y: dy, time: event.timestamp, precise: event.hasPreciseScrollingDeltas,
                                 phase: event.phase, momentum: event.momentumPhase, allowVertical: vertical) {
            page?(pan)
            return true
        }
        return vertical || abs(dx) > abs(dy)
    }
}
