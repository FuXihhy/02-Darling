import SwiftUI

/// Keep the selected date stable while looking at a neighbour. Only the
/// lightweight wrappers observe each input delta, not all 42 date buttons.
@MainActor final class CalendarSlide: ObservableObject {
    struct Pair: Equatable {
        let from: Date
        let to: Date
        let mode: Int
        let vertical: Bool
        let direction: Int
    }
    final class Position: ObservableObject {
        @Published var value: CGFloat = 0
    }
    @Published private(set) var pair: Pair?
    private(set) var position = Position()
    private(set) var settling = false
    private var generation = 0

    func clear() {
        generation += 1
        settling = false
        if pair != nil { pair = nil }
    }

    func receive(_ pan: CalendarPan, store: PlannerStore, reduceMotion: Bool) {
        if reduceMotion {
            clear()
            if pan.commits { store.pageCalendar(pan.direction) }
            return
        }
        if pan.cancelled || pan.distance == 0 {
            if !settling, pair != nil { finish(commit: false) }
            return
        }
        let proposed = Pair(from: store.selectedDay, to: store.pageDestination(pan.direction),
                            mode: store.calendarMode, vertical: pan.vertical, direction: pan.direction)
        guard proposed.from != proposed.to else { clear(); return }
        if proposed != pair || settling {
            generation += 1
            settling = false
            position = Position()
            pair = proposed
        }
        if !pan.released {
            // A moderate swipe should reveal useful context on a large display.
            // Compress the last part of the travel to avoid a hard edge.
            let travel: CGFloat = pan.vertical ? (proposed.mode == 1 ? 150 : 310) : (proposed.mode == 0 ? 310 : 440)
            let raw = abs(pan.distance) / travel
            position.value = raw < 0.8 ? raw : 1 - 0.2 / (1 + (raw - 0.8) * 5)
            return
        }
        if pan.commits { store.pageCalendar(pan.direction) }
        finish(commit: pan.commits)
    }

    private func finish(commit: Bool) {
        settling = true
        generation += 1
        let token = generation
        let target: CGFloat = commit ? 1 : 0
        let duration = 0.12 + 0.16 * Double(abs(target - position.value))
        // A wheel click or very fast flick may arrive before the new page
        // has been laid out. Give both pages a common first frame.
        let start: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self, self.generation == token else { return }
            withAnimation(.timingCurve(0.21, 0.75, 0.27, 1, duration: duration), completionCriteria: .removed) {
                self.position.value = target
            } completion: { [weak self] in
                guard let self, self.generation == token else { return }
                self.clear()
            }
        }
        if position.value == 0 {
            if commit { DispatchQueue.main.asyncAfter(deadline: .now() + 0.016, execute: start) }
            else { clear() }
        } else { start() }
    }
}

/// Only the calendar grid and weekday strip track the gesture. Within the
/// same week, switching a single day keeps this strip in place.
@MainActor struct CalendarLane<Content: View>: View {
    let day: Date
    let slide: CalendarSlide
    let gap: CGFloat
    @ViewBuilder let content: (Date) -> Content
    var body: some View {
        let pair = slide.pair
        let sameWeek = pair?.mode == 2 && pair.map { PlannerDates.week($0.from) == PlannerDates.week($0.to) } == true
        let pages = sameWeek ? [day] : pair.map { [$0.from, $0.to] } ?? [day]
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(pages, id: \.self) { page in
                    CalendarPageOffset(position: slide.position, pair: sameWeek ? nil : pair,
                                       arriving: page == pair?.to, size: geo.size, gap: gap, content: content(page))
                        .allowsHitTesting(page == day)
                        .accessibilityHidden(page != day)
                        .transition(.identity)
                }
            }
        }.clipped().contentShape(Rectangle())
    }
}

private struct CalendarPageOffset<Content: View>: View {
    @ObservedObject var position: CalendarSlide.Position
    let pair: CalendarSlide.Pair?
    let arriving: Bool
    let size: CGSize
    let gap: CGFloat
    let content: Content
    var body: some View {
        let displacement = CGFloat(pair?.direction ?? 0) * ((arriving ? 1 : 0) - position.value)
        let vertical = pair?.vertical == true
        content.frame(width: size.width, height: size.height)
            .overlay {
                if let pair, arriving && !vertical {
                    Rectangle().fill(.quaternary).frame(width: 1)
                        .offset(x: -CGFloat(pair.direction) * (size.width + gap) / 2)
                        .allowsHitTesting(false)
                }
            }
            .offset(x: vertical ? 0 : (size.width + gap) * displacement,
                    y: vertical ? (size.height + gap) * displacement : 0)
    }
}

/// Two adjacent months often share a row. Join the grids on that Monday
/// and interpolate the row's size instead of showing the same week twice.
struct CalendarWeekFrame: Identifiable {
    var id: Date { monday }
    let monday: Date
    let start: CGRect
    let end: CGRect
    let displayedMonth: Date
    let alternate: Date?

    static func rows(_ selected: Date, pair: CalendarSlide.Pair?, expanded: Bool, size: CGSize) -> [Self] {
        func layout(_ day: Date) -> [(Date, CGRect)] {
            let dates = PlannerDates.days(day, monthly: true)
            let count = dates.count / 7
            let standard = size.height / CGFloat(count)
            let tall = expanded ? max(standard, min(112, size.height - CGFloat(count - 1) * 34)) : standard
            let plain = (size.height - tall) / CGFloat(count - 1)
            let selectedWeek = PlannerDates.week(day)
            var y: CGFloat = 0
            return stride(from: 0, to: dates.count, by: 7).map { index in
                let height = dates[index] == selectedWeek ? tall : plain
                defer { y += height }
                return (dates[index], CGRect(x: 0, y: y, width: size.width, height: height))
            }
        }
        let first = pair?.from ?? selected
        let source = layout(first)
        guard let pair else {
            return source.map { Self(monday: $0.0, start: $0.1, end: $0.1, displayedMonth: first, alternate: nil) }
        }
        let incoming = layout(pair.to)
        let from = Dictionary(uniqueKeysWithValues: source)
        let to = Dictionary(uniqueKeysWithValues: incoming)
        let forward = pair.direction > 0
        let shared = source.first { to[$0.0] != nil }?.0
        let outgoingEdge = shared.flatMap { from[$0]?.height } ?? 0
        let arrivingEdge = shared.flatMap { to[$0]?.height } ?? 0
        let entering = forward ? size.height - arrivingEdge : -size.height + arrivingEdge
        let leaving = forward ? -size.height + outgoingEdge : size.height - outgoingEdge
        return Set(from.keys).union(to.keys).sorted().map { monday in
            let a = from[monday], b = to[monday]
            return Self(monday: monday, start: a ?? b!.offsetBy(dx: 0, dy: entering),
                        end: b ?? a!.offsetBy(dx: 0, dy: leaving),
                        displayedMonth: a == nil ? pair.to : first, alternate: shared == monday ? pair.to : nil)
        }
    }
}

struct CalendarWeekOffset<Content: View>: View {
    @ObservedObject var position: CalendarSlide.Position
    let row: CalendarWeekFrame
    let content: Content
    let alternate: Content?
    var body: some View {
        let t = position.value
        let height = row.start.height + (row.end.height - row.start.height) * t
        ZStack {
            content.opacity(alternate == nil ? 1 : 1 - t)
            if let alternate { alternate.opacity(t).allowsHitTesting(false).accessibilityHidden(true) }
        }
        .frame(width: row.start.width, height: height)
        .offset(y: row.start.minY + (row.end.minY - row.start.minY) * t)
    }
}
