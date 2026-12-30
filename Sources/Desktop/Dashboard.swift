import SwiftUI
import AppKit

enum SectionID:String, CaseIterable {
    case cargo = "暂存舱", tasks = "待办清单", pet = "我的 02", jobs = "项目动态", planner = "日历", notes = "备忘录", prefs = "设置"
    var symbol:String {
        switch self {
        case .cargo:"shippingbox";case .tasks:"checklist";case .pet:"heart";case .jobs:"waveform.path.ecg";case .planner:"calendar"
        case .notes:"book.closed";case .prefs:"gearshape"
        }
    }
}
final class Navigation:ObservableObject {
    @Published var cargoSpotlight:[UUID]=[]
    @Published var tab:SectionID = .pet
    @Published var sound=false
    @Published var timer=false
    var reset:(()->Void)?
    var setVisible:((Bool)->Void)?
    var close:(()->Void)?
}
private let red02=Color(red:0.77,green:0.207,blue:0.281)
private let pale02=Color(red:0.985,green:0.939,blue:0.914)

struct DarlingHome:View {
    @ObservedObject var nav:Navigation
    @ObservedObject var pet:PetControls
    let planner:PlannerStore
    let jobs:JobStore
    let ambient:AmbientStore
    let companion:LocalCompanion
    let hub:CargoHub
    @Environment(\.colorScheme) var scheme
    private var dark:Bool { scheme == .dark }
    var body:some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:5) {
                VStack(alignment:.leading,spacing:3) {
                    HStack(spacing:7){
                        Image(systemName:"heart.fill").font(.system(size:14)).foregroundStyle(red02)
                        Text("Darling").font(.system(size:24,weight:.semibold,design:.serif).italic())
                    }
                    Text("CODE · 002").font(.system(size:10,weight:.medium,design:.monospaced)).tracking(2.8).foregroundStyle(.secondary)
                }.padding(.leading,12).padding(.top,16).padding(.bottom,27)
                ForEach([SectionID.pet,.jobs,.tasks,.planner,.notes,.cargo],id:\.self) { item in
                    if item == .tasks { Divider().padding(.horizontal,10).padding(.vertical,4) }
                    sideButton(item)
                }
                Spacer()
                if !pet.presenting { TransferShortcut(flow:hub.transfer) }
                if pet.presenting {
                    Button("结束演示隐藏") {pet.presenting=false}.buttonStyle(.borderedProminent).padding(.bottom,8)
                }
                sideButton(.prefs)
                Divider().padding(.vertical,8)
                FootControls(nav:nav,ambient:ambient)
            }.padding(.horizontal,14).padding(.vertical,18).frame(width:179)
                .background(dark ? Color(red:0.145,green:0.132,blue:0.15):Color(red:0.969,green:0.957,blue:0.942))
            Divider()
            Group {
                switch nav.tab {
                case .tasks: TodoView(store:hub.todo,cargo:hub.store)
                case .cargo: CargoView(store:hub.store,compact:false,actions:hub.actions(spotlight:nav.cargoSpotlight))
                case .pet: PetRoom(pet:pet,nav:nav,hub:hub)
                case .planner: PlannerCalendarView(store:planner)
                case .jobs: JobsView(store:jobs)
                case .notes: PlannerNotesView(store:planner)
                case .prefs: PrefsPage(pet:pet,nav:nav,jobs:jobs,planner:planner,companion:companion,hub:hub)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(dark ? Color(red:0.112,green:0.105,blue:0.126):Color(red:0.998,green:0.994,blue:0.987))
        }.tint(red02).frame(minWidth:850,minHeight:565)
    }
    func sideButton(_ page:SectionID)-> some View {
        let selected=nav.tab==page
        return Button {nav.tab=page} label:{
            HStack(spacing:11) {
                Image(systemName:page.symbol).font(.system(size:15,weight:.medium)).frame(width:20)
                Text(page.rawValue).font(.system(size:14,weight:selected ? .semibold:.regular))
                Spacer()
            }.padding(.horizontal,12).frame(height:38)
                .foregroundStyle(selected ? (dark ? .white:red02):Color.primary.opacity(0.82))
                .background(selected ? red02.opacity(dark ? 0.45:0.105):Color.clear,in:RoundedRectangle(cornerRadius:10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
    }
}
private struct TransferShortcut:View {
    @ObservedObject var flow:CargoTransfer
    var body:some View {
        if flow.window != nil {
            Button {flow.bringForward()} label:{
                Label(flow.busy ? "Codex 处理中" : (flow.output.isEmpty ? "任务预览":"查看答复"),
                      systemImage:flow.busy ? "clock":"arrow.up.forward.square")
                    .font(.system(size:13,weight:.medium)).foregroundStyle(.secondary)
                    .lineLimit(1).padding(.leading,12).frame(height:30)
            }.buttonStyle(.plain).help("回到交给 Codex 的任务窗口")
        }
    }
}
struct FootControls:View {
    @ObservedObject var nav:Navigation
    @ObservedObject var ambient:AmbientStore
    var body:some View {
        HStack(spacing:0) {
            Button {nav.sound.toggle()} label:{
                Label(ambient.playing ? "播放中":"声音",systemImage:ambient.playing ? "waveform":"headphones")
                    .frame(height:28)
            }.buttonStyle(.plain).popover(isPresented:$nav.sound,arrowEdge:.trailing){SoundPopover(store:ambient)}
            Spacer()
            Button {nav.timer.toggle()} label:{
                Label(ambient.focusComplete ? "已完成" : (ambient.focusing || ambient.paused ? ambient.timeLabel:"专注"),systemImage:ambient.focusComplete ? "checkmark.circle" : (ambient.paused ? "pause.circle":"timer")).monospacedDigit().frame(height:28)
            }.buttonStyle(.plain).popover(isPresented:$nav.timer,arrowEdge:.trailing){FocusPopover(store:ambient)}
        }.font(.system(size:12,weight:.medium)).lineLimit(1).padding(.horizontal,5)
    }
}
private struct PetRoom:View {
    @ObservedObject var pet:PetControls
    let nav:Navigation
    let hub:CargoHub
    @Environment(\.colorScheme) var scheme
    private var dark:Bool { scheme == .dark }
    var body: some View {
        VStack(alignment:.leading,spacing:20) {
            HStack {
                Text("我的 02").font(.system(size:25,weight:.bold))
                Spacer()
                Button {nav.reset?()} label:{Label("找回桌宠",systemImage:"scope")}
                    .help("移到主屏幕右下角并关闭鼠标穿透")
                Toggle(pet.visible ? "显示桌宠":"召回02",isOn:Binding(get:{pet.visible},set:{ value in
                    if let setVisible=nav.setVisible {setVisible(value)} else {pet.visible=value}
                })).toggleStyle(.switch).controlSize(.small).padding(.leading,6)
                    .help(pet.visible ? "隐藏02":"召回02，回到上次的位置")
            }
            HStack(spacing:23) {
                VStack(spacing:14) {
                    ZStack {
                        WindowScene(dark:dark)
                        PetPreview(pet:pet,cargo:hub).padding(.horizontal,18).padding(.top,8).padding(.bottom,38)
                        VStack {
                            HStack {
                                Text("002").font(.system(size:17,weight:.heavy,design:.rounded)).italic()
                                Spacer()
                                Image(systemName:"sparkle").font(.system(size:15))
                            }.padding(17).foregroundStyle(dark ? .white.opacity(0.7):red02.opacity(0.67))
                            Spacer()
                            Text(pet.now?.rawValue ?? (pet.focus ? "专注中":(pet.audio ? "听音乐":pet.pace.rawValue+"待机")))
                                .font(.system(size:12,weight:.medium)).padding(.bottom,14)
                        }.allowsHitTesting(false)
                    }.clipShape(RoundedRectangle(cornerRadius:18))
                    VStack(spacing:8) {
                        HStack(spacing:8) {
                            Text("桌宠大小").font(.system(size:13,weight:.medium))
                            Spacer()
                            Menu {
                                Button("小号　160 pt"){pet.resize(160)}
                                Button("默认　242 pt"){pet.resize(PetControls.defaultHeight)}
                                Button("大号　360 pt"){pet.resize(360)}
                                Button("特大　480 pt"){pet.resize(480)}
                            } label:{
                                Text("\(Int(pet.height)) pt").monospacedDigit()
                            }.fixedSize().controlSize(.small).help("选择常用尺寸")
                            Button {pet.resize(PetControls.defaultHeight)} label:{
                                Image(systemName:"arrow.counterclockwise")
                            }.buttonStyle(.plain).accessibilityLabel("恢复默认大小").help("恢复默认大小（242 pt）")
                        }
                        HStack(spacing:9) {
                            Button {pet.resize(pet.height-10)} label:{Image(systemName:"minus")}
                                .disabled(pet.height<=PetControls.sizes.lowerBound).accessibilityLabel("缩小桌宠")
                            Slider(value:Binding(get:{pet.height},set:{pet.resize($0)}),in:PetControls.sizes)
                                .controlSize(.small).accessibilityLabel("桌宠大小").accessibilityValue("\(Int(pet.height)) 点")
                            Button {pet.resize(pet.height+10)} label:{Image(systemName:"plus")}
                                .disabled(pet.height>=PetControls.sizes.upperBound).accessibilityLabel("放大桌宠")
                        }.buttonStyle(.plain).font(.system(size:12,weight:.medium))
                    }.padding(.horizontal,4)
                    Picker("待机",selection:$pet.pace) {
                        ForEach(Pace.allCases,id:\.self){Text($0.rawValue).tag($0)}
                    }.labelsHidden().pickerStyle(.segmented).accessibilityLabel("待机模式")
                }.frame(minWidth:234,maxWidth:.infinity)
                Gallery(pet:pet).frame(minWidth:307,maxWidth:.infinity)
            }
        }.padding(25)
    }
}
private struct WindowScene:View {
    let dark:Bool
    var body:some View {
        ZStack {
            LinearGradient(colors:dark ? [Color(red:0.17,green:0.17,blue:0.26),Color(red:0.32,green:0.225,blue:0.28)]:[Color(red:0.975,green:0.862,blue:0.858),Color(red:1,green:0.95,blue:0.87)],startPoint:.topLeading,endPoint:.bottomTrailing)
            Canvas { ctx,s in
                let w=s.width,h=s.height
                let rim=Color.white.opacity(dark ? 0.2:0.67)
                let span=min(w*0.8,h*0.82)
                var window=Path()
                window.move(to:.init(x:(w-span)/2,y:h))
                window.addLine(to:.init(x:(w-span)/2,y:0.10*h+span/2))
                window.addArc(center:.init(x:w/2,y:0.10*h+span/2),radius:span/2,startAngle:.degrees(180),endAngle:.degrees(360),clockwise:false)
                window.addLine(to:.init(x:(w+span)/2,y:h))
                ctx.fill(window,with:.linearGradient(Gradient(colors:[Color.white.opacity(dark ? 0.065:0.34),.clear]),startPoint:.zero,endPoint:.init(x:0,y:h)))
                ctx.stroke(window,with:.color(rim),lineWidth:2)
                var p=Path()
                p.move(to:.init(x:w/2,y:h*0.102));p.addLine(to:.init(x:w/2,y:h))
                p.move(to:.init(x:(w-span)/2,y:h*0.10+span/2));p.addLine(to:.init(x:(w+span)/2,y:h*0.10+span/2))
                ctx.stroke(p,with:.color(rim),lineWidth:1.5)
                for n in 1...16 {
                    let x=Double(n*37%101)/101*w, y=Double(n*67%95)/110*h
                    var petal=Path(ellipseIn:CGRect(x:-3,y:-6,width:6,height:12))
                    petal=petal.applying(CGAffineTransform(translationX:x,y:y).rotated(by:Double(n)*1.4))
                    ctx.fill(petal,with:.color(n%2==0 ? Color.white.opacity(0.55):Color.pink.opacity(0.18)))
                }
                ctx.fill(Path(ellipseIn:.init(x:w*0.28,y:h-51,width:w*0.44,height:9)),with:.color(Color(red:0.45,green:0.15,blue:0.23).opacity(0.11)))
            }
        }
    }
}
private struct ButterflyMark: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 16
        var shape = Path()
        for side: CGFloat in [-1, 1] {
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: rect.midX + side * scale * x, y: rect.midY + scale * y)
            }
            shape.move(to: point(0, 0.5))
            shape.addCurve(to: point(7, -5), control1: point(1.6, -2.6), control2: point(6.4, -7.2))
            shape.addCurve(to: point(4, 1), control1: point(7.6, -2), control2: point(6.8, 0.7))
            shape.addCurve(to: point(0, 1.6), control1: point(8.7, 4.9), control2: point(1.8, 8.9))
            shape.move(to: point(0, 0.5))
            shape.addQuadCurve(to: point(1.6, -4.3), control: point(0, -2.7))
        }
        return shape
    }
}

private struct Gallery:View {
    @ObservedObject var pet:PetControls
    @State private var hovering:Routine?
    private var routines:[Routine]{Routine.gallery.filter{!pet.showFavorites || pet.favorites.contains($0)}}
    var body:some View {
        VStack(alignment:.leading,spacing:8){
            HStack {
                Text("动作图鉴").font(.system(size:17,weight:.semibold))
                Spacer()
                Button {pet.showFavorites.toggle()} label:{
                    Label(pet.showFavorites ? "全部":"收藏",systemImage:pet.showFavorites ? "square.grid.2x2":"heart")
                }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            if routines.isEmpty {
                VStack(spacing:9){
                    Image(systemName:"heart").font(.title)
                    Text("点动作旁的爱心就能收藏").font(.callout)
                    Button("查看全部动作"){pet.showFavorites=false}
                }.frame(maxWidth:.infinity,maxHeight:.infinity).foregroundStyle(.secondary)
            } else {
                let items = routines
                // Share the available height across rows before giving any
                // extra space to the gap below playback controls.
                Grid(horizontalSpacing:8, verticalSpacing:5) {
                    ForEach(0..<((items.count + 1) / 2), id: \.self) { row in
                        GridRow {
                            cell(items[2 * row])
                            if 2 * row + 1 < items.count {
                                cell(items[2 * row + 1])
                            } else {
                                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                            }
                        }
                    }
                }.layoutPriority(1)
            }
            HStack {
                Button {if pet.playlist {pet.play(nil)}else{pet.playAll()}} label:{
                    Label(pet.playlist ? "结束连播":"连播",systemImage:pet.playlist ? "stop.fill":"play.fill")
                }.disabled(routines.isEmpty && !pet.playlist)
                if pet.now != nil && !pet.playlist {Button("停止"){pet.play(nil)}}
                Spacer()
                Text("\(routines.count) 个动作").font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength:0)
            Divider()
            HStack {
                Toggle("视线跟随",isOn:$pet.track)
                Spacer()
                Toggle("待机呼吸",isOn:$pet.breathing)
            }.toggleStyle(.switch).controlSize(.small)
            Text("右键展开圆环，双击写便签。\n停在头顶听她说话，左右轻扫摸摸头。\n拖给她暂存资料，按住 ⌥ 滚动调大小。").font(.system(size:12)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func cell(_ a: Routine) -> some View {
        HStack(spacing:0) {
            Button {pet.play(a)} label:{
                HStack(spacing:7) {
                    Group {
                        if a == .butterfly {
                            ButterflyMark().stroke(style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                                .frame(width: 15, height: 15)
                        } else {
                            Image(systemName:a.icon).scaleEffect(x:a == .runLeft ? -1:1,y:1)
                        }
                    }.frame(width:19).foregroundStyle(red02)
                    Text(a.rawValue).font(.system(size:13,weight:.medium))
                    Spacer(minLength:0)
                }.padding(.leading,11).frame(minHeight:26,idealHeight:36,maxHeight:36).contentShape(Rectangle())
            }
            .help(a == .sleepy ? Text("每次有 2/3 的机会侧躺，1/3 站着睡。安睡约 31 秒，摸摸头可叫醒她") : Text("播放\(a.rawValue) · \(a.duration, specifier: "%.1f") 秒"))
            Button {if pet.favorites.contains(a){pet.favorites.remove(a)}else{pet.favorites.insert(a)}} label:{
                Image(systemName:pet.favorites.contains(a) ? "heart.fill":"heart")
                    .foregroundStyle(pet.favorites.contains(a) ? red02:Color.secondary.opacity(0.55))
                    .font(.system(size:11)).frame(width:29).frame(minHeight:26,idealHeight:36,maxHeight:36).contentShape(Rectangle())
            }.accessibilityLabel("收藏"+a.rawValue)
        }.buttonStyle(.plain).background(pet.now==a ? red02.opacity(0.14):Color.primary.opacity(hovering==a ? 0.09:0.042),in:RoundedRectangle(cornerRadius:10))
        .overlay(alignment:.bottom) {
            if pet.now==a {
                TimelineView(.periodic(from:.now,by:1.0/24)) { _ in
                    let phase=min(1,max(0,(ProcessInfo.processInfo.systemUptime-pet.start)/a.duration))
                    GeometryReader { proxy in
                        Capsule().fill(red02.opacity(0.75)).frame(width:proxy.size.width*phase)
                    }.frame(height:2).padding(.horizontal,10)
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .onHover {hovering = $0 ? a:nil}
    }
}
private struct PrefsPage:View {
    @ObservedObject var pet:PetControls
    let nav:Navigation
    @ObservedObject var jobs: JobStore
    @ObservedObject var planner:PlannerStore
    let companion:LocalCompanion
    let hub:CargoHub
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("设置").font(.title.bold()).padding(.horizontal,24).padding(.top,22)
            Form {
                CompanionSettings(companion:companion, pet:pet, jobs:jobs)
                Section("桌面") {
                    Toggle(isOn:$pet.showMenuBarIcon) {
                        VStack(alignment:.leading,spacing:4) {
                            HStack(spacing:7) {
                                Text("在菜单栏显示图标")
                                Image(nsImage:DarlingApp.menuIcon()).foregroundStyle(.secondary).accessibilityHidden(true)
                            }
                            Text("关闭后，重新打开 02 · Darling 也能召回 02 或恢复交互。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityLabel("在菜单栏显示图标")
                    OrbitSettings(pet:pet)
                    Toggle("桌宠置顶",isOn:$pet.inFront)
                    Text("只影响 02 和她的气泡。展开的「02の仕事」单独置顶，主窗口与桌面便签保持普通层级。").font(.caption).foregroundStyle(.secondary)
                    Toggle("待机呼吸",isOn:$pet.breathing)
                    Text("自然和安静待机时轻轻起伏。关闭后仍会眨眼和追视。").font(.caption).foregroundStyle(.secondary)
                    Toggle("锁定位置",isOn:$pet.frozen)
                    Toggle("靠近屏幕边缘时吸附",isOn:$pet.snap)
                    Toggle("拖到屏幕边缘时探头",isOn:$pet.peekEnabled)
                    Text("按住拖近边缘就会探头，往回拉可直接恢复全身。").font(.caption).foregroundStyle(.secondary)
                    Toggle("全屏时隐藏桌宠",isOn:$pet.hideFullScreen)
                    Toggle("鼠标穿透",isOn:$pet.pass)
                    Text("穿透后，重新打开应用并点「找回桌宠」即可恢复交互。").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text("自然待机动作间隔")
                        Slider(value:$pet.extraDelay,in:15...180,step:5)
                        Text("约 \(Int(pet.extraDelay)) 秒").monospacedDigit()
                    }
                    Button("找回桌宠并恢复交互"){nav.reset?()}
                }
                CargoPreferences(hub:hub,store:hub.store)
                Section("启动与提醒") {
                    LoginItemSetting()
                }
                Section("备忘录") {
                    Toggle("拼写检查", isOn: $planner.notesSpellCheck)
                        .accessibilityIdentifier("settings.notes.spellCheck")
                    Text("在备忘录和桌面便签中用下划线标出可能拼错的词，右键可查看建议。使用 macOS 拼写词典，不会自动改字。")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("删除或清空备忘前询问", isOn: $planner.askBeforeDeletingNotes)
                    Text("桌面便签按 ⌘ Return 保存并关闭。工作台中按 Esc 或 ⌘ Return 结束编辑，误删后按 ⌥⌘Z 撤销。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("连接") {
                    Toggle("本机 Codex 项目动态",isOn:$jobs.enabled)
                    Toggle("本机 Antigravity 项目动态",isOn:$jobs.antigravityEnabled)
                    Text("两个来源可同时开启。Codex 还会在本机活动记录中匹配提问和回复标记，用于待答计数。不会保存或转发问答正文。名称与弹幕浮窗可在「项目动态」关闭。").font(.caption).foregroundStyle(.secondary)
                    #if DRAFT
                    ScheduleDraftButton(planner:planner)
                    #endif
                }
                Section("隐私与显示") {
                    Toggle("演示隐藏",isOn:$pet.presenting)
                    Text("隐藏桌宠、项目浮窗和桌面便签，暂停声音。可在工作台左下角结束演示隐藏。").font(.caption).foregroundStyle(.secondary)
                    Button("打开本地数据文件夹") {
                        if let dir=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first {
                            NSWorkspace.shared.open(dir.appendingPathComponent("02-Darling"))
                        }
                    }
                }
                HStack {
                    Text("Darling   /   CODE:002     ·     0.1.0   预览版").font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Button("退出 02 · Darling") { NSApp.terminate(nil) }
                }
            }.formStyle(.grouped)
        }
    }
}
