import SwiftUI
import AppKit

private struct DarlingDragStrip: NSViewRepresentable {
    var onClick: (() -> Void)? = nil
    var onDrag: () -> Void
    final class Strip: NSView {
        var onClick: (() -> Void)?
        var beforeDrag: (() -> Void)?
        private var press: NSEvent?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() {
            super.resetCursorRects()
            if onClick != nil { addCursorRect(bounds,cursor:.pointingHand) }
        }
        private func startDrag(_ event: NSEvent) {
            press=nil
            beforeDrag?()
            guard let window, !window.ignoresMouseEvents else {return}
            window.performDrag(with:event)
        }
        override func mouseDown(with event: NSEvent) {
            if onClick == nil { startDrag(event) }
            else { press=event }
        }
        private func moved(_ event: NSEvent, from down: NSEvent) -> Bool {
            let a=down.locationInWindow,b=event.locationInWindow
            return hypot(a.x-b.x,a.y-b.y) >= 4
        }
        override func mouseDragged(with event: NSEvent) {
            guard let press, moved(event,from:press) else {return}
            startDrag(press)
        }
        override func mouseUp(with event: NSEvent) {
            defer {press=nil}
            guard let press, !moved(event,from:press),
                  bounds.contains(convert(event.locationInWindow,from:nil)) else {return}
            onClick?()
        }
    }
    func makeNSView(context: Context) -> Strip { Strip() }
    func updateNSView(_ view: Strip, context: Context) {
        view.onClick=onClick
        view.beforeDrag=onDrag
    }
}

func swatch(_ rgb:Int) -> Color {
    Color(red:Double((rgb>>16)&255)/255, green:Double((rgb>>8)&255)/255, blue:Double(rgb&255)/255)
}
enum PetBadge {
    @MainActor static let avatar: NSImage? = {
        let art=Bundle.main.url(forResource:"B-anime",withExtension:"png") ??
            URL(fileURLWithPath:FileManager.default.currentDirectoryPath+"/Art/Style-Study-01/B-anime.png")
        guard let src=CGImageSourceCreateWithURL(art as CFURL,nil),
              let full=CGImageSourceCreateImageAtIndex(src,0,nil),
              let face=full.cropping(to:CGRect(x:173,y:0,width:683,height:683)) else {return nil}
        return NSImage(cgImage:face,size:NSSize(width:36,height:36))
    }()
}

/// Keep enough padding around the right tail that it never steals a hit
/// from a card above or below it.
private struct MessageBubble: Shape {
    func path(in rect:CGRect)->Path {
        let r = rect.insetBy(dx:0.5,dy:0.5)
        var p=Path(roundedRect:r,cornerRadius:15)
        let x=r.maxX, y=r.maxY
        p.move(to:CGPoint(x:x-1,y:y-17))
        p.addQuadCurve(to:CGPoint(x:x+3,y:y-2),control:CGPoint(x:x-1,y:y-6))
        p.addQuadCurve(to:CGPoint(x:x-16,y:y-4),control:CGPoint(x:x-5,y:y))
        p.closeSubpath()
        return p
    }
}

struct DarlingJobFloat: View {
    @ObservedObject var store: JobStore
    private var countBadge:some View {
        let active=store.activeCount, waiting=store.waitingCount, done=store.completedCount
        let ended=store.foreground.filter{$0.status.terminal}.count
        let counts=[active>0 ? "\(active) 运行":nil,
                    waiting>0 ? "\(waiting) 待操作":nil,
                    ended>0 ? "\(ended) \(done == ended ? "结束":"已停")":nil]
            .compactMap{$0}.joined(separator:" · ")
        let compact = active >= 10 || waiting >= 10 || ended >= 10
        return ViewThatFits(in:.horizontal) {
            Text(counts).fixedSize()
            HStack(spacing:compact ? 4:6) {
                if active > 0 { Text("\(Image(systemName:"waveform.path.ecg")) \(active)") }
                if waiting > 0 { Text("\(Image(systemName:"hand.raised.fill")) \(waiting)") }
                if ended > 0 { Text("\(Image(systemName:done == ended ? "checkmark.circle.fill":"stop.circle.fill")) \(ended)") }
            }.font(.system(size:compact ? 9.5:11,weight:.bold,design:.rounded)).monospacedDigit().fixedSize()
            Text("\(store.foreground.count) 项")
        }
        .font(.system(size:11,weight:.bold,design:.rounded)).lineLimit(1).monospacedDigit()
        .foregroundStyle(swatch(0xc6f5e4))
        .padding(.horizontal,8).padding(.vertical,4)
        .background(swatch(0x3f534f),in:Capsule())
        .accessibilityElement(children:.ignore).accessibilityLabel(counts).help(counts)
    }
    private var header: some View {
        HStack(spacing:5) {
            ZStack {
                Circle().fill(swatch(0xffd7cc))
                if let image=PetBadge.avatar {
                    Image(nsImage:image).resizable().scaledToFit().offset(y:1)
                } else { Image(systemName:"heart.fill").foregroundStyle(swatch(0xc83750)) }
            }.frame(width:33,height:33).clipShape(Circle()).overlay(Circle().stroke(swatch(0xffeadb),lineWidth:1.3))
                .overlay(DarlingDragStrip(onClick:{store.onShowHome?()},onDrag:{store.beginDrag()}))
                .help("打开「我的 02」 · 拖动可移动浮窗")
                .accessibilityElement(children:.ignore)
                .accessibilityLabel("打开我的 02")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction {store.onShowHome?()}
                .padding(.trailing,2)
            HStack(spacing:7) {
                if let notice=store.notice {
                    Text(notice).lineLimit(2).font(.system(size:11,weight:.medium))
                } else {
                    HStack(spacing:0) {
                        Text("02").italic().foregroundStyle(swatch(0xffb8bf))
                        Text("の仕事")
                    }.font(.system(size:16,weight:.heavy,design:.rounded)).fixedSize().accessibilityLabel("02の仕事")
                    countBadge
                }
                Spacer(minLength:0)
            }.frame(height:33).contentShape(Rectangle()).overlay(DarlingDragStrip(onDrag:{store.beginDrag()}))
            Button {store.collapsed=true} label:{
                Image(systemName:"chevron.up")
                    .font(.system(size:12,weight:.bold)).frame(width:22,height:30).contentShape(Rectangle())
            }.help("收进气泡").accessibilityLabel("收进气泡")
            Menu {
                Button("打开项目动态"){store.onShowJobs?()}
                Button(store.hidden ? "显示对话和项目名称":"隐藏对话和项目名称"){store.hidden.toggle()}
                Button("移回桌宠旁"){store.reposition()}
                Divider()
                Button("关闭弹幕浮窗"){store.floating=false}
            } label:{
                Image(systemName:"ellipsis").font(.system(size:15,weight:.bold)).frame(width:25,height:30)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().environment(\.colorScheme,.dark).help("弹幕设置").accessibilityLabel("弹幕设置")
        }.buttonStyle(.plain).foregroundStyle(swatch(0xfff3eb))
            .padding(.leading,7).padding(.trailing,11).frame(height:46)
            .background {
                ZStack {
                    LinearGradient(colors:[swatch(0x5d3043),swatch(0x382535),swatch(0x352332)],startPoint:.leading,endPoint:.trailing)
                    Canvas { ctx,size in
                        var p=Path()
                        for i in stride(from:-42,to:Int(size.width)+64,by:28) {
                            p.move(to:.init(x:i,y:0))
                            p.addLine(to:.init(x:i-37,y:46))
                        }
                        ctx.stroke(p,with:.color(.white.opacity(0.04)),lineWidth:9)
                    }
                }.clipShape(Capsule())
            }.overlay(Capsule().strokeBorder(swatch(0xffd8ba).opacity(0.86),lineWidth:0.8))
    }
    var body: some View {
        VStack(spacing:6) {
            header
            TimelineView(.periodic(from:.now,by:1)) { clock in
                let first=store.visibleCards.first(where:{$0.status == .ended})?.id
                VStack(spacing:6) {
                    ForEach(store.visibleCards) { job in
                        FloatCard(store:store,job:job,date:clock.date,featured:job.id == first)
                    }
                }.padding(.horizontal,5)
            }
            if store.visibleCards.count < store.foreground.count {
                Button("查看全部 \(store.foreground.count) 项") {store.onShowJobs?()}
                    .font(.system(size:11,weight:.semibold)).buttonStyle(.plain)
                    .foregroundStyle(.white).padding(.horizontal,14).frame(height:22)
                    .background(swatch(0x423042),in:Capsule())
            }
        }.frame(width:JobStore.floatingWidth-8).padding(4).fixedSize(horizontal:false,vertical:true)
            .shadow(color:swatch(0x270d20).opacity(0.16),radius:2,y:1)
    }
}

struct QuestionBadge: View {
    let count:Int
    var body:some View {
        Text("待答 \(count)")
            .font(.system(size:10.5,weight:.bold,design:.rounded)).monospacedDigit()
            .foregroundStyle(swatch(0x8a3a00)).padding(.horizontal,6).padding(.vertical,2)
            .background(swatch(0xffdb91),in:Capsule()).fixedSize()
            .accessibilityLabel("\(count) 个问题等待回答")
    }
}

private struct FloatCard: View {
    @ObservedObject var store: JobStore
    let job: DarlingJob
    let date: Date
    let featured: Bool
    @State private var hovered=false
    @State private var reminder=false
    private var warm:Bool { job.needsAttention || (job.status == .ended && !featured) }
    private var ink:Color {
        if job.status == .failed {return swatch(0x952344)}
        if warm {return swatch(0x724209)}
        if job.status.terminal {return swatch(0x902640)}
        return swatch(0x185d55)
    }
    private var paper:Color {
        if warm {return swatch(0xfff4d8)}
        if job.status.terminal {return swatch(0xffe8e7)}
        return swatch(job.status == .thinking ? 0xfffaf2:0xe0f6ee)
    }
    private var tone:Color { warm ? swatch(0xf2ac33):job.status.terminal ? swatch(0xdb4459):swatch(0x419f92) }
    private var statusIcon:String {
        if job.pendingQuestions > 0 && job.needsAttention { return "questionmark.bubble.fill" }
        return switch job.status {
        case .waiting: "hand.raised.fill"
        case .thinking: "sparkles"
        case .reviewing: "text.magnifyingglass"
        case .ended: "checkmark.circle.fill"
        case .interrupted: "pause.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        default:"waveform.path.ecg"
        }
    }
    private var summary:String {
        let seconds=max(0,Int(date.timeIntervalSince(job.end ?? job.updated)))
        return seconds<60 ? "刚刚":seconds<3600 ? "\(seconds/60) 分前":"\(seconds/3600) 小时前"
    }
    private var ribbon:some View {
        let seconds=store.remainingSeconds(for:job,at:date)
        return HStack(spacing:6) {
            Image(systemName:"pin.fill").font(.system(size:11,weight:.bold))
            Text(job.status.rawValue).font(.system(size:13,weight:.heavy,design:.rounded))
            Spacer()
            ForEach(0..<3,id:\.self) { i in
                Image(systemName:"sparkle").font(.system(size:i == 1 ? 10:6)).opacity(i == 1 ? 0.8:0.55)
            }
            Spacer()
            Text(String(format:"置顶  %02d:%02d",seconds/60,seconds%60)).monospacedDigit()
                .font(.system(size:11,weight:.bold)).padding(.horizontal,7).padding(.vertical,2.5)
                .background(.black.opacity(warm ? 0.07:0.13),in:Capsule())
        }.padding(.horizontal,12).frame(height:28)
            .foregroundStyle(warm ? swatch(0x573005):Color.white)
            .background(LinearGradient(colors:warm ? [swatch(0xffdf7c),swatch(0xffca51)]:[swatch(0xdf425b),swatch(0xb42345)],startPoint:.leading,endPoint:.trailing))
    }
    private var description:some View {
        HStack(spacing:6) {
            Text(job.source.displayName).font(.system(size:10.5,weight:.bold,design:.rounded)).padding(.horizontal,6).padding(.vertical,2)
                .background(tone.opacity(0.15),in:Capsule()).fixedSize()
            if job.status.terminal {
                Image(systemName:statusIcon)
            } else {Text(job.status.rawValue).fixedSize()}
            if let elapsed=job.elapsedLabel(now:date) {Text(elapsed).monospacedDigit().fixedSize().help(job.elapsedHint)}
            if let project=job.projectName(hidden:store.hidden) {
                Text("·").opacity(0.55)
                Text(project).truncationMode(.middle).lineLimit(1)
            }
            Spacer(minLength:0)
            if job.status.terminal {Text(summary).fixedSize()}
        }.font(.system(size:11,weight:.semibold)).foregroundStyle(ink)
    }
    var body: some View {
        Button { store.open(job) } label:{
            VStack(spacing:0) {
                if job.status.terminal { ribbon }
                HStack(spacing:10) {
                    if !job.status.terminal {
                        Image(systemName:statusIcon)
                            .font(.system(size:16,weight:.semibold)).foregroundStyle(ink)
                            .frame(width:35,height:35)
                            .background(tone.opacity(0.17),in:RoundedRectangle(cornerRadius:12))
                    }
                    VStack(alignment:.leading,spacing:4) {
                        HStack(spacing:6) {
                            Text(job.label(hidden:store.hidden)).lineLimit(1).truncationMode(.tail)
                                .font(.system(size:14,weight:.bold)).foregroundStyle(swatch(0x36262c))
                            Spacer(minLength:0)
                            if job.pendingQuestions > 0 && job.needsAttention {
                                QuestionBadge(count:job.pendingQuestions)
                            }
                            Image(systemName:"arrow.up.right").font(.system(size:11,weight:.bold))
                                .foregroundStyle(ink.opacity(hovered ? 1:0.68))
                        }
                        description
                    }
                }.padding(.horizontal,12).frame(height:58)
            }.foregroundStyle(ink).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .background(paper)
        .clipShape(RoundedRectangle(cornerRadius:15))
        .background {if !job.status.terminal {MessageBubble().fill(paper)}}
        .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(tone.opacity(hovered ? 1:0.56),lineWidth:hovered ? 1.5:0.8))
        .onHover {hovered=$0}
        .help(job.help(hidden:store.hidden))
        .contextMenu {
            JobOpenActions(store:store,job:job)
            Button("添加日历提醒…"){reminder=true}.disabled(store.onReminder == nil)
            Button("打开项目动态"){store.onShowJobs?()}
        }.popover(isPresented:$reminder) { JobReminderEditor(store:store,job:job) }
    }
}
