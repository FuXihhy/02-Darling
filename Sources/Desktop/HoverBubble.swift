import AppKit
import Combine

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
    var activate: (() -> Void)?
    private var pressed = false
    override var isFlipped: Bool { true }

    init(_ line: HoverLine) {
        self.line = line
        let title = (line.text as NSString).size(withAttributes: [.font: font]).width
        let detail = ((line.detail ?? "") as NSString).size(withAttributes: [.font: detailFont]).width
        let width = min(276, ceil(max(title, detail)) + (line.hasLink ? 87 : 69))
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: line.detail == nil ? 60 : 78))
        if line.hasLink {
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
            let destination = line.workID != nil ? "打开工作来源":(line.opensWork ? "查看工作动态":"打开日历")
            setAccessibilityLabel([line.text, line.detail, destination].compactMap { $0 }.joined(separator: "，"))
        }
    }
    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { activate != nil }
    override func resetCursorRects() {
        if activate != nil { addCursorRect(bounds.insetBy(dx: 9, dy: 9), cursor: .pointingHand) }
    }
    override func mouseDown(with event: NSEvent) {
        pressed = outline().contains(convert(event.locationInWindow, from: nil))
    }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = false }
        if pressed && outline().contains(convert(event.locationInWindow, from: nil)) { activate?() }
    }
    override func accessibilityPerformPress() -> Bool {
        guard let activate else { return false }
        activate()
        return true
    }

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
        if line.symbol == "butterfly", let g = NSGraphicsContext.current?.cgContext {
            g.saveGState()
            g.translateBy(x: center.x, y: center.y)
            g.scaleBy(x: 0.096, y: 0.096)
            Butterfly.draw(g, phase: 0.5, candy: .init(x: 0, y: 65), opacity: 1)
            g.restoreGState()
        } else if let icon = NSImage(systemSymbolName: line.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) {
            icon.draw(in: CGRect(x: center.x-icon.size.width/2, y: center.y-icon.size.height/2,
                                 width: icon.size.width, height: icon.size.height))
        }
        func label(_ text: String, _ y: CGFloat, _ type: NSFont, _ ink: NSColor) {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            let box = CGRect(x: 50, y: y-10, width: bounds.width - (line.hasLink ? 83 : 65), height: 21)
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
        if line.hasLink {
            let arrow = NSBezierPath()
            arrow.move(to: .init(x: bounds.maxX - 26, y: center.y - 4))
            arrow.line(to: .init(x: bounds.maxX - 22, y: center.y))
            arrow.line(to: .init(x: bounds.maxX - 26, y: center.y + 4))
            arrow.lineWidth = 1.8
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            accent.setStroke()
            arrow.stroke()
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
        if !show { ignoresMouseEvents = true }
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
    weak var companion: LocalCompanion?
    var hasPending: Bool {waiting != nil}
    var isAside: Bool {source == .aside || source == .welcome || source == .hovering}
    private var active: SpeechPanel?
    var window: NSPanel? { active }
    private var conversation = HoverConversation()
    private var dialogue = InteractionDialogue()
    private var waiting: AnyCancellable?
    private var changes: AnyCancellable?
    private var expiry: DispatchWorkItem?
    private enum Source { case hovering, interaction, welcome, aside }
    private var source: Source?
    private let shouldGreet: () -> Bool
    private var lastWelcome: String?
    private var lastWorkLink = -Double.infinity

    init(shouldGreet: @escaping () -> Bool = { Int.random(in: 0..<3) == 0 }) {
        self.shouldGreet = shouldGreet
    }

    func cancel() { clear(animated: false) }

    private func clear(animated: Bool) {
        expiry?.cancel()
        expiry = nil
        changes = nil
        waiting = nil
        source = nil
        active?.present(false, animated: animated)
        active = nil
    }

    private func close(after delay: Double, animated: Bool, crossing: Bool = false) {
        expiry?.cancel()
        let request = DispatchWorkItem { [weak self, weak bubble = active] in
            guard let self, let bubble, self.active === bubble else { return }
            if crossing && bubble.frame.contains(NSEvent.mouseLocation) {
                self.close(after: 4, animated: animated)
            } else {
                self.clear(animated: animated)
            }
        }
        expiry = request
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: request)
    }

    func interact(to panel: PetPanel, planner: PlannerStore, jobs: JobStore) {
        cancel()
        let pet = panel.pet
        guard pet.visible, !pet.presenting, !pet.pass, panel.isVisible else { return }
        let time = ProcessInfo.processInfo.systemUptime
        let local = companion?.reply(.interact)
        let reply = local.map{InteractionDialogue.Reply(action:$0.action,line:$0.line)}
            ?? dialogue.next(mood: pet.mood.feeling(at: time), edge: pet.edge, focusing: pet.focus)
        // A shortcut to an existing collapsed control. No queries, thread
        // names, status summaries or work-history access for this reply.
        let offerWork = local == nil && !pet.focus && jobs.collapsed && !jobs.overlayFrames.isEmpty &&
            time-lastWorkLink>300 && [.tilt,.wink,.tiptoe,.nod].contains(reply.action)
        let spoken = offerWork ? HoverLine(symbol:"briefcase.fill",text:"一起看看工作进度吗？",
                                             detail:"展开 02の仕事",opensWork:true) : reply.line
        if offerWork {lastWorkLink=time}
        pet.mood.visit(at: time)
        pet.play(reply.action, at: time)
        if pet.now == reply.action {
            present(spoken, to: panel, planner: planner, jobs: jobs, source: .interaction)
        } else {
            // A sleeping pet queues the requested action after a natural
            // wake. Listen for the actual handoff, not a guessed duration.
            let start = pet.start
            waiting = pet.changesPublisher.sink { [weak self, weak panel, weak planner, weak jobs] in
                guard let self, let panel, let planner, let jobs else { return }
                let pet = panel.pet
                guard pet.visible, !pet.presenting, !pet.pass, panel.isVisible else {
                    self.cancel()
                    return
                }
                guard pet.start != start || pet.now == reply.action else { return }
                self.waiting = nil
                if pet.now == reply.action {
                    self.present(spoken, to: panel, planner: planner, jobs: jobs, source: .interaction)
                }
            }
        }
    }

    func aside(_ reply:CompanionReply, to panel:PetPanel, planner:PlannerStore, jobs:JobStore, petting:Bool) {
        cancel()
        if !petting {panel.pet.play(reply.action,automatic:true)}
        present(reply.line,to:panel,planner:planner,jobs:jobs,source:.aside)
    }

    func receipt(_ text:String, to panel:PetPanel, planner:PlannerStore, jobs:JobStore) {
        guard active == nil || isAside, !hasPending else {return}
        cancel()
        present(.init(symbol:"heart.fill",text:text),to:panel,planner:planner,jobs:jobs,source:.aside)
    }

    func welcome(to panel: PetPanel, planner: PlannerStore, jobs: JobStore) {
        let pet = panel.pet
        if let companion, companion.options.local {
            guard !pet.focus, pet.pace == .natural, active == nil, waiting == nil,
                  planner.reminder?.isVisible != true, let reply = companion.arrival() else {return}
            aside(reply,to:panel,planner:planner,jobs:jobs,petting:false)
            return
        }
        guard pet.hoverTalk, !pet.focus, pet.pace == .natural, active == nil,
              waiting == nil, shouldGreet() else { return }
        let greetings = ["我回来啦，想我了吗？", "Darling，给你带了颗星星。", "降落成功！又见面啦。"]
        let text = greetings.filter { $0 != lastWelcome }.randomElement()!
        lastWelcome = text
        present(.init(symbol: "sparkles", text: text), to: panel, planner: planner, jobs: jobs, source: .welcome)
    }

    func respond(_ change: HeadHover.Change, to panel: PetPanel, planner: PlannerStore, jobs: JobStore) {
        // Head-hover ends immediately when the pointer moves to a menu.
        // A deliberately requested reply has its own lifetime.
        guard source == nil || source == .hovering, waiting == nil else { return }
        switch change {
        case .none: return
        case .dismiss: cancel()
        case .fade:
            if (active?.contentView as? HoverBubble)?.line.hasLink == true {
                // Give the pointer time to cross the gap between the head
                // and an actionable date. Normal chatter never catches clicks.
                close(after: 1.1, animated: panel.surface.isIdle, crossing: true)
            } else {
                clear(animated: panel.surface.isIdle)
            }
        case .show:
            let pet = panel.pet
            guard active == nil, !pet.focus, pet.hoverTalk, panel.screen != nil, panel.isVisible,
                  planner.reminder?.isVisible != true else { return }
            if let reply = companion?.reply(.hover) {
                // A real head stroke cancels a pending hover. Don't have an
                // authored reply synthesize that same cancellation.
                pet.play(reply.action == .pat ? .shy : reply.action,automatic:true)
                present(reply.line,to:panel,planner:planner,jobs:jobs,source:.hovering)
                return
            }
            let line = conversation.next(at: Date(), entries: planner.entries, schedule: pet.hoverSchedule,
                                         edge: pet.edge, music: pet.audio || pet.now == .music, focusing: false)
            present(line, to: panel, planner: planner, jobs: jobs, source: .hovering)
        }
    }

    private func present(_ line: HoverLine, to panel: PetPanel, planner: PlannerStore, jobs: JobStore, source: Source) {
        let pet = panel.pet
        guard let screen = panel.screen, panel.isVisible, pet.visible, !pet.pass, !pet.presenting else { return }
        let view = HoverBubble(line)
        let pins = planner.panels.values.filter { $0.isVisible }.map { $0.frame }
        var blockers = jobs.overlayFrames + pins
        if let reminder = planner.reminder, reminder.isVisible { blockers.append(reminder.frame) }
        let position = HoverPlacement(pet: panel.frame, edge: pet.edge, size: view.bounds.size,
                                      area: screen.visibleFrame, avoiding: blockers)
        view.side = position.side
        view.tail = position.tail
        let bubble = SpeechPanel(contentRect: position.frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        if let day = line.calendarDay {
            view.activate = { [weak self, weak planner, weak bubble] in
                guard let self, let bubble, self.active === bubble, let planner else { return }
                self.cancel()
                // Opening an informational link must not acknowledge a reminder.
                planner.selectedDay = day
                planner.onShowCalendar?()
            }
        } else if line.opensWork {
            view.activate = { [weak self,weak jobs,weak bubble] in
                guard let self,let jobs,let bubble,self.active === bubble else {return}
                self.cancel()
                if let id = line.workID, let source = line.workSource,
                   let target = jobs.currentJobs(at:Date()).first(where:{$0.id == id && $0.source == source}) {
                    jobs.open(target)
                }
                else if jobs.overlayFrames.isEmpty || !jobs.collapsed {jobs.onShowJobs?()}
                else if jobs.collapsed {jobs.collapsed=false}
            }
        }
        bubble.contentView = view
        bubble.isOpaque = false
        bubble.backgroundColor = .clear
        bubble.hasShadow = false
        bubble.ignoresMouseEvents = view.activate == nil
        bubble.hidesOnDeactivate = false
        bubble.animationBehavior = .none
        bubble.isReleasedWhenClosed = false
        bubble.level = panel.level
        bubble.collectionBehavior = panel.collectionBehavior
        active = bubble
        self.source = source
        bubble.alphaValue = 0
        #if QA
        // Invisible offscreen checks must not steal clicks from the desktop.
        view.isHidden = true
        bubble.ignoresMouseEvents = true
        #endif
        bubble.order(.above, relativeTo: panel.windowNumber)
        bubble.present(true, animated: panel.surface.isIdle)
        if source != .hovering { close(after: 4, animated: panel.surface.isIdle) }
        let schedule = pet.hoverSchedule
        let height = pet.height
        let start = pet.start
        changes = pet.changesPublisher.sink { [weak self, weak panel] in
            guard let panel else { return }
            let pet = panel.pet
            if !panel.isVisible || !pet.visible || pet.presenting || pet.pass || pet.height != height ||
                pet.now == .lifted || (source != .interaction && pet.focus) ||
                ((source == .hovering || source == .welcome) && !pet.hoverTalk) ||
                (source == .hovering && schedule != pet.hoverSchedule) ||
                (source != .hovering && pet.now != nil && pet.start != start) {
                self?.cancel()
            }
        }
    }
}

