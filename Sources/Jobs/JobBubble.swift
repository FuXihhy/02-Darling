import AppKit
import SwiftUI

/// AppKit screen coordinates. A full pet has room for the horns above the
/// forehead. A pet tucked into an edge uses a different, face-only viewport.
struct JobBubblePlacement {
    static let size = CGSize(width:64,height:49)
    struct Tail: Equatable {
        let left: Bool
        let up: Bool
    }
    let frame: CGRect
    let tail: Tail

    init(pet: CGRect?, panel: CGRect, workArea area: CGRect) {
        let size = Self.size
        func fitted(_ x: CGFloat, _ y: CGFloat) -> CGRect {
            CGRect(x:min(area.maxX-size.width,max(area.minX,x.rounded())),
                   y:min(area.maxY-size.height,max(area.minY,y.rounded())),
                   width:size.width,height:size.height)
        }
        guard let pet else {
            // Hiding the character doesn't remove the user's only way back
            // into their work. Keep the small control by the previous header.
            frame = fitted(panel.maxX-size.width-16,panel.maxY-size.height)
            tail = Tail(left:false,up:false)
            return
        }
        let ratio = pet.width / max(1,pet.height)
        let sidePeek = ratio < 0.69
        let topPeek = ratio > 1.1 && abs(area.maxY-pet.maxY) <= 3
        let headTop = pet.maxY-pet.height*(sidePeek ? 0.10 : 0.135)
        let room = headTop + size.height <= area.maxY
        let rightHand = !sidePeek || pet.midX < area.midX
        let offset = min(0.31*pet.width,pet.width*0.235+9)
        let floor = topPeek ? pet.minY+0.10*pet.height : pet.minY
        var candidates: [CGRect] = []
        for right in [rightHand,!rightHand] {
            let x = pet.midX+(right ? offset : -offset)-size.width/2
            if room { candidates.append(fitted(x,headTop)) }
            if topPeek || (sidePeek && !room) { candidates.append(fitted(x,floor-size.height)) }
        }
        // When the top edge blocks the usual position, stay beside the horn.
        for right in [rightHand,!rightHand] {
            let x = right ? pet.maxX-0.08*pet.width : pet.minX+0.08*pet.width-size.width
            candidates.append(fitted(x,headTop-size.height*0.64))
        }
        let face = CGRect(x:pet.minX+pet.width*0.15,y:pet.maxY-pet.height*(ratio>1 || sidePeek ? 0.91:0.46),
                          width:pet.width*0.70,height:pet.height*(ratio>1 || sidePeek ? 0.77:0.26))
        // A manually dragged panel can overlap the preferred corner. Keep the
        // thought on the free side while the panel closes and opens again.
        func covered(_ f:CGRect) -> CGFloat {
            let a=f.intersection(face), b=f.intersection(panel)
            return a.width*a.height*4+b.width*b.height
        }
        frame=candidates.min {covered($0)<covered($1)} ?? fitted(pet.midX-size.width/2,headTop)
        tail=Tail(left:frame.midX>=pet.midX,up:frame.midY<face.midY)
    }
}

enum WorkSignal: Equatable {
    case working, waiting, done, failed, paused
    init(_ cards: [DarlingJob]) {
        if cards.contains(where: { $0.needsAttention }) { self = .waiting }
        else if cards.contains(where: { $0.status.active }) { self = .working }
        else if cards.first?.status == .failed { self = .failed }
        else if cards.first?.status == .interrupted { self = .paused }
        else { self = .done }
    }
    var label: String {
        switch self {
        case .working: "工作中"
        case .waiting: "等你确认"
        case .done: "本轮结束"
        case .failed: "失败"
        case .paused: "已中断"
        }
    }
    var icon: String {
        switch self {
        case .working: "ellipsis"
        case .waiting: "exclamationmark"
        case .done: "checkmark"
        case .failed: "xmark"
        case .paused: "pause.fill"
        }
    }
    var tint: Color {
        switch self {
        case .working: swatch(0xc03258)
        case .waiting: swatch(0xa9540a)
        case .done: swatch(0x16725e)
        case .failed: swatch(0xa92143)
        case .paused: swatch(0x604964)
        }
    }
}

/// Use the complete set of unexpired cards. The panel can only show four
/// rows, which may all be pinned while another conversation is still running.
struct WorkSignals: Equatable {
    let primary: WorkSignal
    let active, waiting, questions, ended: Int
    let failed, interrupted: Int
    init(_ cards: [DarlingJob]) {
        primary = WorkSignal(cards)
        var counts: [DarlingJobStatus:Int] = [:]
        for job in cards {counts[job.status,default:0] += 1}
        active = (counts[.running] ?? 0) + (counts[.thinking] ?? 0) + (counts[.reviewing] ?? 0)
        waiting = cards.reduce(0) { $0 + $1.attentionCount }
        questions = waiting - (counts[.waiting] ?? 0)
        ended = counts[.ended] ?? 0
        failed = counts[.failed] ?? 0
        interrupted = counts[.interrupted] ?? 0
    }
    // Keep in-progress counts visible when an approval arrives. The orange
    // exclamation takes the sparkle's place rather than hiding the live dots.
    var cornerAlert: Bool { waiting > 0 && active > 0 }
    var leading: WorkSignal { cornerAlert ? .working : primary }
    var leadingCount: Int {
        switch leading {
        case .working: active
        case .waiting: waiting
        case .done: ended
        case .failed: failed
        case .paused: interrupted
        }
    }
    var showsDone: Bool { ended > 0 && leading != .done }
    var label: String {
        let groups:[(String,Int)] = [("待回答",questions), (WorkSignal.waiting.label, waiting-questions),
                                     (WorkSignal.working.label,active),(WorkSignal.done.label,ended),
                                     (WorkSignal.failed.label,failed),(WorkSignal.paused.label,interrupted)]
        return groups.compactMap { title,n in
            n > 0 ? "\(title) \(n)" : nil
        }.joined(separator:"，")
    }
}

/// The numbers are attached to their glyphs; no extra window or hit area.
/// A third digit is possible when both local sources are connected.
struct WorkThought: View {
    let signals:WorkSignals
    let tail:JobBubblePlacement.Tail
    let hover:Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var paired:Bool { signals.showsDone }
    private var extraDigits:Int {
        (signals.leadingCount>9 ? 1:0) + (paired && signals.ended>9 ? 1:0)
    }
    private var metrics: (font: CGFloat, icon: CGFloat, dot: CGFloat) {
        if max(signals.leadingCount, signals.ended) >= 100 {
            return paired ? (9, 8, 2.3) : (11, 13, 3.6)
        }
        if !paired { return (13, 15, 4.4) }
        switch extraDigits {
        case 0: return (12, 12, 3.25)
        case 1: return (11.5, 11, 3.1)
        default: return (10.5, 9.5, 2.65)
        }
    }

    var body: some View {
        let state=signals.leading
        let color=state.tint
        let baseY = tail.up ? 28.0:20.5
        let accent = state == .waiting ? swatch(0xffedba) : state == .done ? swatch(0xd9fff0) : swatch(0xffe0e6)
        return ZStack {
            ForEach(0..<2,id:\.self) { n in
                let d:CGFloat = n == 0 ? 7:4
                Circle().fill(swatch(0xfff9ef))
                    .overlay(Circle().stroke(swatch(0x713746),lineWidth:1))
                    .frame(width:d,height:d)
                    .position(x:32+(tail.left ? -1:1)*(n == 0 ? 10:15),y:baseY+(tail.up ? -1:1)*(n == 0 ? 18:24))
            }
            RoundedRectangle(cornerRadius:14.5,style:.circular)
                .fill(LinearGradient(colors:[.white,hover ? accent:swatch(0xfff8ed)],
                                     startPoint:.top,endPoint:.bottom))
                .overlay(RoundedRectangle(cornerRadius:14.5,style:.circular).stroke(swatch(0x713746),lineWidth:1.2))
                .frame(width:paired ? 59:51,height:29).position(x:32,y:baseY)
                .animation(reduced ? nil:.easeInOut(duration:0.19),value:paired)
            HStack(spacing:extraDigits==0 ? 5:3) {
                counter(state,signals.leadingCount)
                if paired {
                    counter(.done,signals.ended)
                        .transition(.scale(scale:0.6).combined(with:.opacity))
                }
            }
            .fixedSize()
            .position(x:32,y:baseY+0.6)
            .animation(reduced ? nil:.easeInOut(duration:0.19),value:signals)
            if signals.cornerAlert {
                let width: CGFloat = signals.waiting < 10 ? 18 : (signals.waiting < 100 ? 24 : 29)
                HStack(spacing:1) {
                    Image(systemName:signals.questions > 0 ? "questionmark":"exclamationmark")
                        .font(.system(size:8,weight:.black))
                    Text(signals.waiting > 99 ? "99+" : String(signals.waiting))
                        .font(.system(size:9.5,weight:.heavy,design:.rounded)).monospacedDigit()
                        .contentTransition(reduced ? .identity:.numericText(value:Double(signals.waiting)))
                }
                .foregroundStyle(Color.white)
                .frame(width:width,height:12.5)
                .background(swatch(0xc35c07),in:Capsule())
                .overlay(Capsule().stroke(.white,lineWidth:1))
                .position(x:tail.left ? 62-width/2 : 2+width/2,y:baseY-13.1)
            } else {
                Image(systemName:"sparkle")
                    .font(.system(size:11,weight:.bold))
                    .foregroundStyle(color)
                    .padding(1).background(.white,in:Circle())
                    .position(x:tail.left ? 53:11,y:baseY-(paired ? 11.8:11))
            }
        }
        .frame(width:JobBubblePlacement.size.width,height:JobBubblePlacement.size.height)
        .shadow(color:swatch(0x5c1d32).opacity(0.19),radius:1.25,y:1)
    }
    private func counter(_ signal:WorkSignal,_ count:Int) -> some View {
        let (typeSize, icon, _) = metrics
        return HStack(spacing:paired ? (extraDigits==2 ? 1.0:1.5):4) {
            if signal == .working {
                if reduced {
                    dots(phase:nil)
                } else {
                    TimelineView(.animation(minimumInterval:1.0/20)) { tick in
                        dots(phase:tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1.9))
                    }
                }
            } else if signal == .done {
                Image(systemName:signal.icon)
                    .font(.system(size:icon*0.66,weight:.black,design:.rounded))
                    .frame(width:icon,height:icon)
                    .background(swatch(0xc8f1dd),in:Circle())
            } else {
                Image(systemName:signal.icon)
                    .font(.system(size:icon*0.86,weight:.heavy,design:.rounded))
            }
            Text(verbatim:String(count))
                .font(.system(size:typeSize,weight:.bold,design:.rounded))
                .monospacedDigit()
                .tracking(extraDigits==2 ? -0.75:0)
                .contentTransition(reduced ? .identity:.numericText(value:Double(count)))
        }.foregroundStyle(signal.tint)
    }
    private func dots(phase:Double?) -> some View {
        let diameter = metrics.dot
        return HStack(spacing:paired ? (extraDigits==2 ? 1.0:1.25):2.5) {
            ForEach(0..<3,id:\.self) { n in
                let t=min(1,max(0,((phase ?? 0)-Double(n)*0.16)/0.58))
                let lift=pow(sin(t*Double.pi),2)
                Circle().fill(swatch([0x993049,0xc03258,0xeb6278][n]))
                    .frame(width:diameter,height:diameter).offset(y:-(paired ? 2.7:3.3)*lift)
            }
        }.frame(height:14)
    }
}

/// A small independent click target. No transparent extension to the pet's
/// window, so the desktop is still usable between the pet and the work cards.
struct WorkBubble: View {
    @ObservedObject var store: JobStore
    let tail: JobBubblePlacement.Tail
    @State private var hover = false

    var body: some View {
        let signals=WorkSignals(store.foreground)
        let hint=(store.collapsed ? "展开":"收起")+"02の仕事 · "+signals.label
        Button { store.collapsed.toggle() } label: {
            WorkThought(signals:signals,tail:tail,hover:hover).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hint)
        .help(hint)
        .onHover { hover=$0 }
        .contextMenu {
            Button(store.collapsed ? "展开02の仕事":"收起02の仕事"){store.collapsed.toggle()}
            Button("打开项目动态"){store.onShowJobs?()}
            Button("关闭弹幕浮窗"){store.floating=false}
        }
    }
}
