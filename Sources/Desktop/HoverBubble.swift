import AppKit

/// Coordinates are in the containing screen's visible frame (y up).
struct HoverPlacement {
    enum Side { case above, below, left, right }
    let frame: CGRect
    let side: Side
    let tail: CGFloat

    init(pet: CGRect, edge: PeekEdge?, size: CGSize, area: CGRect, avoiding: [CGRect]) {
        let head = edge == nil
            ? CGRect(x: pet.minX + pet.width * 0.16, y: pet.maxY - pet.height * 0.455,
                     width: pet.width * 0.68, height: pet.height * 0.33)
            : pet.insetBy(dx: 2, dy: 2)
        let order: [Side]
        switch edge {
        case .left: order = [.right, .above, .below, .left]
        case .right: order = [.left, .above, .below, .right]
        case .top: order = [.below, .right, .left, .above]
        default: order = [.above, .left, .right, .below]
        }
        var best: (CGRect, Side, CGFloat)?
        let blockers = avoiding + [head]
        for (rank, side) in order.enumerated() {
            let vertical = side == .above || side == .below
            let centered = vertical ? head.midX - size.width/2 : head.midY - size.height/2
            var starts = [centered]
            for block in avoiding {
                starts += vertical ? [block.minX-size.width, block.maxX] : [block.minY-size.height, block.maxY]
            }
            for start in starts {
                let x = vertical ? start : side == .left ? head.minX-size.width : head.maxX
                let y = !vertical ? start : side == .above ? head.maxY :
                    (edge == nil ? pet.minY : head.minY) - size.height
                let r = CGRect(x: max(area.minX, min(x.rounded(), area.maxX-size.width)),
                               y: max(area.minY, min(y.rounded(), area.maxY-size.height)),
                               width: size.width, height: size.height)
                // Don't let clamping put the tail on the wrong side of the face.
                let gap: CGFloat
                switch side {
                case .above: gap = r.minY - head.maxY
                case .below: gap = (edge == nil ? pet.minY : head.minY) - r.maxY
                case .left: gap = head.minX - r.maxX
                case .right: gap = r.minX - head.maxX
                }
                let overlap = blockers.reduce(CGFloat(0)) { total, block in
                    let cut = r.insetBy(dx: 1, dy: 1).intersection(block)
                    return total + (cut.isNull ? 0 : cut.width * cut.height)
                }
                let offset = vertical ? abs(r.midX-head.midX) : abs(r.midY-head.midY)
                let score = overlap*100 + max(0, -gap-1)*20 + offset + CGFloat(rank)*26
                if score < (best?.2 ?? .infinity) { best = (r, side, score) }
            }
        }
        let picked = best!
        frame = picked.0
        side = picked.1
        if side == .above || side == .below {
            tail = min(size.width-32, max(32, head.midX-frame.minX))
        } else {
            tail = min(size.height-30, max(30, frame.maxY-head.midY))
        }
    }
}

@MainActor final class HoverBubble: NSView {
    let line: HoverLine
    private let font = NSFont.systemFont(ofSize: 13.5, weight: .medium)
    private let detailFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    var side = HoverPlacement.Side.above
    var tail: CGFloat = 0
    override var isFlipped: Bool { true }

    init(_ line: HoverLine) {
        self.line = line
        let title = (line.text as NSString).size(withAttributes: [.font: font]).width
        let detail = ((line.detail ?? "") as NSString).size(withAttributes: [.font: detailFont]).width
        let width = min(276, ceil(max(title, detail)) + 69)
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: line.detail == nil ? 60 : 78))
    }
    required init?(coder: NSCoder) { nil }

    private func outline() -> NSBezierPath {
        let rect = bounds.insetBy(dx: 9, dy: 9)
        let x = rect.minX, y = rect.minY, w = rect.width, h = rect.height
        let r: CGFloat = side == .left || side == .right ? 13 : 15
        let p = NSBezierPath()
        p.move(to: CGPoint(x: x+r, y: y))
        // Traverse clockwise. Each tail uses the same curves in its edge's local axes.
        func notch(_ whereSide: HoverPlacement.Side, _ origin: CGPoint, _ tangent: CGPoint, _ distance: CGFloat) {
            guard whereSide == side else { return }
            func point(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
                CGPoint(x: origin.x + (distance+u)*tangent.x + v*tangent.y,
                        y: origin.y + (distance+u)*tangent.y - v*tangent.x)
            }
            p.line(to: point(-7, 0))
            p.curve(to: point(1, 7), controlPoint1: point(-4, 0), controlPoint2: point(-2, 6))
            p.curve(to: point(7, 0), controlPoint1: point(4, 8), controlPoint2: point(3, 0))
        }
        func corner(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) {
            p.appendArc(from: CGPoint(x: a, y: b), to: CGPoint(x: c, y: d), radius: r)
        }
        notch(.below, .init(x: 0, y: y), .init(x: 1, y: 0), tail)
        corner(x+w, y, x+w, y+h)
        notch(.left, .init(x: x+w, y: 0), .init(x: 0, y: 1), tail)
        corner(x+w, y+h, x, y+h)
        notch(.above, .init(x: bounds.width, y: y+h), .init(x: -1, y: 0), bounds.width-tail)
        corner(x, y+h, x, y)
        notch(.right, .init(x: x, y: bounds.height), .init(x: 0, y: -1), bounds.height-tail)
        corner(x, y, x+w, y)
        p.close()
        return p
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        func color(_ light: Int, _ deep: Int) -> NSColor {
            let n = dark ? deep : light
            return NSColor(srgbRed: CGFloat(n >> 16)/255, green: CGFloat((n >> 8) & 255)/255,
                           blue: CGFloat(n & 255)/255, alpha: 1)
        }
        let shape = outline()
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 5
        shadow.shadowOffset = CGSize(width: 0, height: -1.5)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
        shadow.set()
        color(0xfff8f4, 0x372a31).setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: color(0xfff3ef, 0x362630), ending: color(0xfffefb, 0x4b3740))?.draw(in: shape, angle: -90)
        color(0xf1b6b4, 0x965562).setStroke()
        shape.lineWidth = 1
        shape.stroke()
        let center = CGPoint(x: 31, y: bounds.midY)
        let accent = color(0xc93751, 0xff9dab)
        accent.withAlphaComponent(0.11).setFill()
        NSBezierPath(ovalIn: CGRect(x: center.x-12.5, y: center.y-12.5, width: 25, height: 25)).fill()
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            .applying(.init(paletteColors: [accent]))
        if let icon = NSImage(systemSymbolName: line.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) {
            icon.draw(in: CGRect(x: center.x-icon.size.width/2, y: center.y-icon.size.height/2,
                                 width: icon.size.width, height: icon.size.height))
        }
        func label(_ text: String, _ y: CGFloat, _ type: NSFont, _ ink: NSColor) {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            let box = CGRect(x: 50, y: y-10, width: bounds.width-65, height: 21)
            (text as NSString).draw(in: box, withAttributes: [
                .foregroundColor: ink, .font: type, .paragraphStyle: style
            ])
        }
        let ink = color(0x4b2831, 0xfff5f1)
        if let detail = line.detail {
            label(line.text, center.y-9, font, accent)
            label(detail, center.y+10, detailFont, ink)
        } else {
            label(line.text, center.y, font, ink)
        }
    }
}

@MainActor private final class SpeechPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    private var fade: Timer?

    // Nonactivating windows may not receive implicit animator updates. Only
    // keep a timer alive during a transition, including a reversed fade-in.
    func present(_ show: Bool, animated: Bool) {
        fade?.invalidate()
        fade = nil
        let from = alphaValue
        let to: CGFloat = show ? 1 : 0
        guard animated, from != to else {
            alphaValue = to
            if !show { orderOut(nil) }
            return
        }
        let start = ProcessInfo.processInfo.systemUptime
        let duration = show ? 0.17 : 0.13
        let timer = Timer(timeInterval: 1.0/60, repeats: true) { [self] timer in
            MainActor.assumeIsolated {
                let t = min(1, (ProcessInfo.processInfo.systemUptime-start)/duration)
                alphaValue = from + (to-from)*t*t*(3-2*t)
                if t >= 1 {
                    timer.invalidate()
                    fade = nil
                    if !show { orderOut(nil) }
                }
            }
        }
        fade = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}

@MainActor final class HoverSpeaker {
    private var active: SpeechPanel?
    var window: NSPanel? { active }
    private var conversation = HoverConversation()

    func respond(_ change: HeadHover.Change, to panel: PetPanel, planner: PlannerStore, jobs: JobStore) {
        switch change {
        case .none: return
        case .dismiss, .fade:
            active?.present(false, animated: change == .fade && panel.surface.isIdle)
            active = nil
        case .show:
            guard window == nil, let screen = panel.screen, panel.isVisible,
                  planner.reminder?.isVisible != true else { return }
            let pet = panel.pet
            let line = conversation.next(at: Date(), entries: planner.entries, schedule: pet.hoverSchedule,
                                         edge: pet.edge, music: pet.audio || pet.now == .music, focusing: pet.focus)
            let view = HoverBubble(line)
            let pins = planner.panels.values.filter { $0.isVisible }.map { $0.frame }
            let position = HoverPlacement(pet: panel.frame, edge: pet.edge, size: view.bounds.size,
                                          area: screen.visibleFrame, avoiding: jobs.overlayFrames + pins)
            view.side = position.side
            view.tail = position.tail
            let bubble = SpeechPanel(contentRect: position.frame, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
            bubble.contentView = view
            bubble.isOpaque = false
            bubble.backgroundColor = .clear
            bubble.hasShadow = false
            bubble.ignoresMouseEvents = true
            bubble.hidesOnDeactivate = false
            bubble.animationBehavior = .none
            bubble.isReleasedWhenClosed = false
            bubble.level = panel.level
            bubble.collectionBehavior = panel.collectionBehavior
            active = bubble
            bubble.alphaValue = 0
            // Keep the pet's position in the window stack. A system overlay
            // can be the first window at the pointer without accepting input.
            bubble.order(.above, relativeTo: panel.windowNumber)
            #if QA
            // Exercise real window opacity while keeping isolated test content invisible.
            view.isHidden = true
            #endif
            bubble.present(true, animated: panel.surface.isIdle)
        }
    }
}
