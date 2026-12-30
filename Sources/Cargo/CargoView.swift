import AppKit
import SwiftUI
import QuickLook

// All actions are evaluated against the order on screen, never Set iteration order.
enum CargoIntent: String {
    case choose = "添加文件…", paste = "粘贴", preview = "快速查看", open = "打开"
    case copy = "复制", pin = "固定资料", group = "存为资料组…", rename = "重命名…"
    case edit = "编辑文字…", remove = "移出暂存舱", undo = "撤销移出"
    case todo = "创建待办", codex = "交给 Codex", selectAll = "全选", dismiss = "收起"
}

private enum CargoFilter: String, CaseIterable {
    case all = "全部", image = "图片", document = "文档", link = "链接", text = "文字", folder = "文件夹", pinned = "已固定"
    func matches(_ item:CargoItem)->Bool {
        switch self {
        case .all: true
        case .pinned: item.pinned
        case .image: item.kind == .image
        case .document: item.kind == .pdf || item.kind == .file
        case .link: item.kind == .link
        case .text: item.kind == .text
        case .folder: item.kind == .folder
        }
    }
}

/// Native Finder-style selection and dragging live in CargoBoard. The workbench and
/// floating window have independent selections while sharing one store.
@MainActor struct CargoView: View {
    @ObservedObject var store:CargoStore
    let compact:Bool
    let actions:CargoActions
    @State private var selected=Set<UUID>()
    @State private var query=""
    @State private var filter:CargoFilter = .all
    @State private var group=""
    @State private var list=false
    @State private var highlight=false
    @State private var prompt:CargoPrompt?
    @State private var preview:URL?
    @State private var focusItem:UUID?
    @State private var toast=""
    @Environment(\.colorScheme) private var scheme
    private var dark:Bool {scheme == .dark}
    private var red:Color {dark ? Color(red:1,green:0.48,blue:0.54):Color(red:0.775,green:0.20,blue:0.288)}
    private var groups:[String] {
        Array(Set(store.items.map(\.group).filter{!$0.isEmpty})).sorted{$0.localizedStandardCompare($1) == .orderedAscending}
    }
    private var filtering:Bool {filter != .all || !group.isEmpty || !query.isEmpty}
    private var visible:[CargoItem] {
        let term=query.trimmingCharacters(in:.whitespacesAndNewlines)
        return store.items.filter {
            filter.matches($0) && (group.isEmpty || group == $0.group) &&
                (term.isEmpty || $0.name.localizedCaseInsensitiveContains(term) ||
                 $0.group.localizedCaseInsensitiveContains(term) || $0.text?.localizedCaseInsensitiveContains(term) == true)
        }
    }
    private var picked:[CargoItem] {visible.filter{selected.contains($0.id)}}
    private var ids:[UUID] {picked.map(\.id)}
    private var target:Set<UUID> {Set(ids)}
    private var one:CargoItem? {picked.count == 1 ? picked.first:nil}
    private var noSelection:Bool {selected.isEmpty || picked.isEmpty}
    private func resetFilter(){query="";group="";filter = .all}
    private func spotlight(_ values:[UUID]) {
        guard let first=values.first else {return}
        resetFilter()
        selected=Set(values).intersection(store.items.map(\.id))
        focusItem=first
    }
    var body:some View {
        VStack(spacing:compact ? 10:16) {
            header
            if !compact {toolbar}
            surface
            footer
        }
        .padding(compact ? 13:23)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background {
            if compact {
                RoundedRectangle(cornerRadius:19,style:.continuous)
                    .fill(dark ? Color(white:0.132):Color(red:1,green:0.989,blue:0.984))
                    .overlay(RoundedRectangle(cornerRadius:19,style:.continuous).strokeBorder(red.opacity(0.21),lineWidth:1))
            }
        }
        .tint(red)
        .onAppear{spotlight(actions.spotlight);if store.items.isEmpty {toast=store.message}}
        .onChange(of:actions.spotlight){_,next in spotlight(next)}
        .onChange(of:visible.map(\.id)){_,next in selected.formIntersection(next)}
        .onChange(of:groups){_,next in if !next.contains(group) {group=""} }
        .onChange(of:store.message){_,value in toast=value}
        .task(id:toast) {
            guard !toast.isEmpty else {return}
            try? await Task.sleep(for:.seconds(4))
            if !Task.isCancelled {toast=""}
        }
        .sheet(item:$prompt) { request in
            CargoPromptEditor(request:request,red:red) { input in
                // The other shelf can open a preview while this editor is up.
                // Leave the draft in place if its attachment is now reserved.
                if request.intent != .group,!store.canEdit(request.ids) {return store.message}
                switch request.intent {
                case .rename: store.rename(request.ids,name:input)
                case .group: store.group(request.ids,name:input)
                case .edit: if let id=request.ids.first {store.updateText(id,text:input)}
                default: break
                }
                prompt=nil
                return nil
            }
        }
        .quickLookPreview($preview)
    }
    private var header:some View {
        HStack(spacing:compact ? 8:12) {
            HStack(spacing:compact ? 8:12) {
                CargoWings(accent:red).frame(width:compact ? 34:47,height:compact ? 31:43)
                VStack(alignment:.leading,spacing:compact ? 0:2) {
                    Text("暂存舱").font(.system(size:compact ? 16:23,weight:.bold))
                    Text("DROP SPACE  ·  002")
                        .font(.system(size:compact ? 8:10,weight:.semibold,design:.monospaced))
                        .tracking(compact ? 0.75:1.2).foregroundStyle(red)
                }
                Spacer(minLength:0)
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .background {
                if compact { CargoHandle(store:store) }
            }
            if compact {
                icon(actions.isPinned ? "pin.fill":"pin",actions.isPinned ? "取消置顶":"置顶暂存舱",
                     selected:actions.isPinned,action:actions.togglePin)
                icon("arrow.up.left.and.arrow.down.right","前往工作台",action:actions.openFull)
                icon("xmark","关闭暂存舱",action:actions.close)
            } else {
                HStack(spacing:7) {
                    Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索资料",text:$query).textFieldStyle(.plain)
                    if !query.isEmpty { Button{query=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain) }
                }.padding(.horizontal,10).frame(width:166,height:31)
                    .background(Color.primary.opacity(0.052),in:RoundedRectangle(cornerRadius:9))
                icon("macwindow.badge.plus","打开迷你暂存舱",action:actions.openFull)
                actionLabel("添加","plus",strong:true) {perform(.choose)}
                options
            }
        }.lineLimit(1)
    }
    private func icon(_ symbol:String,_ help:String,selected:Bool=false,action:@escaping ()->Void)->some View {
        Button(action:action){
            Image(systemName:symbol).font(.system(size:13,weight:.medium)).frame(width:27,height:27)
                .foregroundStyle(selected ? red:.secondary)
                .background(selected ? red.opacity(0.12):Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
    private func actionLabel(_ title:String,_ symbol:String,strong:Bool=false,action:@escaping ()->Void)->some View {
        Button(action:action) {
            HStack(spacing:5) {
                Image(systemName:symbol).font(.system(size:12,weight:.semibold))
                Text(title).font(.system(size:compact ? 12:13,weight:.medium))
            }.padding(.horizontal,compact ? 9:12).frame(height:compact ? 28:31)
                .foregroundStyle(strong ? Color.white:red)
                .background(strong ? Color(red:0.775,green:0.20,blue:0.288):red.opacity(0.09),in:RoundedRectangle(cornerRadius:9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).fixedSize()
    }
    private var toolbar:some View {
        HStack(spacing:4) {
            ForEach(CargoFilter.allCases,id:\.self) { item in
                let on=filter == item
                Button {filter=item} label:{
                    Text(item.rawValue).font(.system(size:13,weight:on ? .semibold:.regular))
                        .padding(.horizontal,9).frame(height:27)
                        .foregroundStyle(on ? red:Color.secondary)
                        .background(on ? red.opacity(0.11):.clear,in:RoundedRectangle(cornerRadius:8))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
            }
            Spacer(minLength:4)
            Menu {
                Button("所有资料组"){group=""}
                ForEach(groups,id:\.self) {g in Button(g) {group=g} }
                Divider()
                Button("将已选资料存为一组…"){perform(.group)}.disabled(noSelection)
            } label: {
                HStack(spacing:4) {
                    Image(systemName:group.isEmpty ? "square.stack":"square.stack.fill")
                    Text(group.isEmpty ? "资料组":group).truncationMode(.middle)
                    Image(systemName:"chevron.down").font(.caption2)
                }.font(.system(size:12,weight:.medium)).foregroundStyle(group.isEmpty ? Color.secondary:red)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(maxWidth:104)
            if !group.isEmpty {
                Button {group=""} label:{Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)}
                    .buttonStyle(.plain).help("退出当前资料组")
            }
            icon(list ? "square.grid.2x2":"list.bullet",list ? "网格显示":"列表显示"){list.toggle()}
        }.lineLimit(1)
    }
    private var surface:some View {
        ZStack {
            let shape=RoundedRectangle(cornerRadius:compact ? 13:17,style:.continuous)
            shape.fill(red.opacity(highlight ? 0.082:dark ? 0.026:0.021))
                .overlay(alignment:.bottomTrailing) {
                    CargoHatch(accent:red,compact:compact)
                        .padding(compact ? 8:13)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            if visible.isEmpty {
                VStack(spacing:compact ? 6:10) {
                    if filtering {
                        Image(systemName:"magnifyingglass").font(.title).foregroundStyle(red.opacity(0.65))
                    } else {
                        CargoWings(accent:red,large:true).frame(width:compact ? 110:164,height:compact ? 74:112)
                    }
                    Text(highlight ? "松开即可收好":filtering ? "没有符合条件的资料":"把资料拖到这里")
                        .font(.system(size:compact ? 14:17,weight:.semibold))
                    Text(filtering ? "试试其他关键词或分类":"图片、文档、链接或文字，也可按 ⌘V 粘贴")
                        .font(.system(size:compact ? 11:13)).foregroundStyle(.secondary)
                }.allowsHitTesting(false)
            }
            CargoBoardHost(store:store,items:visible,compact:compact,list:list,selection:$selected,
                           highlight:$highlight,focus:$focusItem,action:perform,
                           imported:{if filtering {resetFilter()}})
            shape.strokeBorder(red.opacity(highlight ? 0.85:dark ? 0.31:0.22),
                               style:StrokeStyle(lineWidth:highlight ? 2:1,dash:visible.isEmpty ? [5,4]:[]))
                .allowsHitTesting(false)
            if filtering && visible.isEmpty && !highlight {
                VStack {Spacer();Button("查看全部资料"){resetFilter()}.buttonStyle(.link).padding(.bottom,21)}
            }
            if highlight && !visible.isEmpty {
                Label("松开加入暂存舱",systemImage:"tray.and.arrow.down.fill")
                    .font(.headline).foregroundStyle(red).padding(11)
                    .background(.regularMaterial,in:Capsule()).allowsHitTesting(false)
            }
            if !toast.isEmpty && !highlight {
                VStack {
                    Spacer()
                    Text(toast).font(.system(size:12,weight:.medium))
                        .lineLimit(3).multilineTextAlignment(.center)
                        .padding(.vertical,7).padding(.horizontal,12)
                        .background(.regularMaterial,in:RoundedRectangle(cornerRadius:10))
                        .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(red.opacity(0.18)))
                        .padding(10)
                }.allowsHitTesting(false)
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private var footer:some View {
        HStack(spacing:compact ? 7:9) {
            if store.busy {ProgressView().controlSize(.small)}
            Text(noSelection ? "\(visible.count) 件":"已选 \(selected.count) 件")
                .font(.system(size:compact ? 12:13,weight:.medium)).monospacedDigit()
                .foregroundStyle(.secondary).lineLimit(1)
            if !compact && noSelection && !visible.isEmpty {
                Text("·  拖动空白处框选，空格预览").font(.system(size:12)).foregroundStyle(.secondary)
            }
            Spacer(minLength:2)
            if noSelection {
                if filtering {Button("清除筛选"){resetFilter()}.buttonStyle(.link)}
                if compact {actionLabel("添加","plus"){perform(.choose)}}
                actionLabel("粘贴","doc.on.clipboard"){perform(.paste)}
                    .help("从剪贴板添加资料  ⌘V")
            } else {
                if !compact {
                    icon("trash","移出暂存舱"){perform(.remove)}
                    icon("square.stack","存为资料组"){perform(.group)}
                }
                actionLabel(compact ? "待办":"创建待办","checklist"){perform(.todo)}
                organize
                actionLabel(compact ? "Codex":"交给 Codex","arrow.up.right",strong:true){perform(.codex)}
            }
            if compact {options}
        }.lineLimit(1)
    }
    private var organize:some View {
        Menu {
            Button("按类型整理到文件夹…"){export(.organized)}
            Button("导出副本…"){export(.copies)}
            Button("压缩为 ZIP…"){export(.zip)}
            Button("导出为 Markdown 清单…"){export(.markdown)}
            Divider()
            if picked.allSatisfy({$0.kind == .image || $0.kind == .pdf}) {
                Button("按当前顺序合并为 PDF…"){export(.pdf)}
            }
            if picked.allSatisfy({$0.kind == .pdf}) {
                Button("逐页拆分 PDF…"){export(.split)}
            }
            if picked.allSatisfy({$0.kind == .image}) {
                Menu("图片处理") {
                    if selected.count>1 {
                        Button("横向拼接…"){export(.horizontal)}
                        Button("纵向拼接…"){export(.vertical)}
                        Divider()
                    }
                    Button("缩小至最长边 1600 像素…"){export(.smaller)}
                    Button("转换为 PNG…"){export(.png)}
                    Button("转换为 JPEG…"){export(.jpeg)}
                }
                Button("识别图片文字…"){export(.ocr)}
            }
            Button("重命名…"){perform(.rename)}
            Button("存为资料组…"){perform(.group)}
            if selected.count>1 {Button("检查所选重复文件"){store.checkDuplicates(target)}}
        } label: {
            HStack(spacing:4) {
                Text("整理")
                Image(systemName:"chevron.down").font(.system(size:9,weight:.medium))
            }.font(.system(size:compact ? 12:13,weight:.medium))
                .padding(.horizontal,compact ? 9:12).frame(height:compact ? 28:31)
                .foregroundStyle(red).background(red.opacity(0.09),in:RoundedRectangle(cornerRadius:9))
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(store.busy)
    }
    private var options:some View {
        Menu {
            Button("添加文件或文件夹…"){perform(.choose)}
            Button("粘贴"){perform(.paste)}
            Button("全选"){perform(.selectAll)}.disabled(visible.isEmpty)
            if !noSelection {
                Divider()
                Button("复制"){perform(.copy)}
                Button(picked.allSatisfy(\.pinned) ? "取消固定":"固定资料"){perform(.pin)}
                if one?.kind == .text {Button("编辑文字…"){perform(.edit)}}
                if let url=one?.sourceURL {Button("打开来源网页"){NSWorkspace.shared.open(url)}}
                if let extract=actions.extractTasks, picked.contains(where:{$0.kind == .text}) {
                    Button("从文字提取待办"){extract(ids)}
                }
                Button("移出暂存舱",role:.destructive){perform(.remove)}
            }
            if store.canUndoRemove {Button("撤销移出"){perform(.undo)}}
            Divider()
            Button("检查全部重复文件"){store.checkDuplicates()}.disabled(store.busy || store.items.count<2)
            if !store.duplicateIDs.isEmpty {
                Button("选中重复副本（\(store.duplicateIDs.count)）") {
                    spotlight(store.items.filter{store.duplicateIDs.contains($0.id)}.map(\.id))
                }
            }
            Menu("自动清理未固定的资料") {
                Picker("保留时间",selection:$store.retentionDays) {
                    Text("不自动清理").tag(0)
                    ForEach([1,3,7,30],id:\.self) {days in Text("保留 \(days) 天").tag(days)}
                }.pickerStyle(.inline)
            }
        } label:{
            Image(systemName:"ellipsis").font(.system(size:14,weight:.bold))
                .frame(width:28,height:28).background(Color.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:8))
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多操作")
    }
    private func export(_ format:CargoExport) {
        let snapshot=target
        guard !snapshot.isEmpty else {return}
        let panel=NSOpenPanel()
        panel.title="选择保存位置"
        panel.canChooseFiles=false;panel.canChooseDirectories=true;panel.canCreateDirectories=true
        panel.prompt="导出到这里"
        let done:(NSApplication.ModalResponse)->Void = {status in
            if status == .OK,let dir=panel.url {store.export(snapshot,as:format,to:dir)}
        }
        if let parent=NSApp.keyWindow {panel.beginSheetModal(for:parent,completionHandler:done)}
        else {panel.begin(completionHandler:done)}
    }
    private func perform(_ action:CargoIntent) {
        switch action {
        case .choose:
            let panel=NSOpenPanel()
            panel.canChooseFiles=true;panel.canChooseDirectories=true;panel.allowsMultipleSelection=true
            panel.prompt="加入暂存舱"
            let done:(NSApplication.ModalResponse)->Void = {status in
                if status == .OK {resetFilter();store.add(panel.urls)}
            }
            if let parent=NSApp.keyWindow {panel.beginSheetModal(for:parent,completionHandler:done)}
            else {panel.begin(completionHandler:done)}
        case .paste:
            if store.accept(.general) {resetFilter()}
        case .selectAll: selected=Set(visible.map(\.id))
        case .dismiss:
            if !selected.isEmpty {selected=[]}
            else if filtering {resetFilter()}
            else if compact {actions.close()}
        case .undo:store.undoRemove()
        case .remove: if !noSelection {store.remove(target)}
        case .pin:store.pin(target,!picked.allSatisfy(\.pinned))
        case .copy:
            let data=store.pasteboardWriters(picked)
            if !data.isEmpty {NSPasteboard.general.clearContents();NSPasteboard.general.writeObjects(data)}
        case .group, .edit, .rename:
            guard !noSelection else {return}
            guard action == .group || store.canEdit(target) else {toast=store.message;return}
            let initial:String
            switch action {
            case .group:initial=picked.first?.group ?? ""
            case .edit:initial=one?.text ?? ""
            default:
                initial=one.map{(store.url($0).lastPathComponent as NSString).deletingPathExtension} ?? ""
            }
            prompt=CargoPrompt(intent:action,ids:target,input:initial,groups:groups)
        case .open:
            if let item=one {
                if item.kind == .text {perform(.edit)}
                else {store.open(item)}
            }
        case .preview: if let item=picked.first {preview=store.url(item)}
        case .todo:if !noSelection {actions.makeTodo(ids)}
        case .codex:if !noSelection {actions.handoff(ids)}
        }
    }
}


private struct CargoPrompt:Identifiable {
    let id=UUID()
    let intent:CargoIntent
    let ids:Set<UUID>
    let input:String
    let groups:[String]
}
private struct CargoPromptEditor:View {
    let request:CargoPrompt
    let red:Color
    let done:(String)->String?
    @State private var draft=""
    @State private var error:String?
    @FocusState private var focused:Bool
    @Environment(\.dismiss) private var dismiss
    private var title:String {
        switch request.intent {
        case .group:"存为资料组"
        case .edit:"编辑文字"
        default:request.ids.count == 1 ? "重命名":"批量重命名"
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            Label(title,systemImage:request.intent == .group ? "square.stack":"pencil")
                .font(.headline).foregroundStyle(red)
            if request.intent == .edit {
                TextEditor(text:$draft).focused($focused).font(.body)
                    .frame(height:156).padding(5)
                    .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(Color.secondary.opacity(0.28)))
            } else {
                HStack {
                    TextField(request.intent == .group ? "资料组名称":"输入名称",text:$draft)
                        .focused($focused).textFieldStyle(.roundedBorder)
                    if request.intent == .group && !request.groups.isEmpty {
                        Menu("已有分组") {
                            ForEach(request.groups,id:\.self) { name in Button(name){draft=name} }
                        }.fixedSize()
                    }
                }
                Text(request.intent == .group ? "同一组的资料可以在「资料组」里一起取用。" :
                        request.ids.count == 1 ? "保留文件扩展名，原文件不受影响。":"按当前顺序追加编号 01、02…，保留文件扩展名。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error {Text(error).foregroundStyle(.secondary).font(.caption).fixedSize(horizontal:false,vertical:true)}
            HStack {
                if request.intent == .group {Button("移出资料组"){error=done("")}}
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){error=done(draft)}.buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return,modifiers:request.intent == .edit ? [.command]:[])
                    .disabled(draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.frame(width:310).padding(20).tint(red)
            .onAppear{draft=request.input;focused=true}
    }
}

// An angular double wing around the cabin. The long outlines on the empty
// tray double as a target, leaving the contents area quiet once it's filled.
private struct CargoWings:View {
    let accent:Color
    var large=false
    @Environment(\.colorScheme) var scheme
    var body:some View {
        Canvas { context,size in
            let s=min(size.width/148,size.height/100)
            context.translateBy(x:size.width/2,y:size.height/2)
            context.scaleBy(x:s,y:s)
            func polygon(_ values:[CGFloat])->Path {
                var p=Path()
                for i in stride(from:0,to:values.count-1,by:2) {
                    let point=CGPoint(x:values[i],y:values[i+1])
                    if i==0 {p.move(to:point)} else {p.addLine(to:point)}
                }
                p.closeSubpath()
                return p
            }
            let dark=scheme == .dark
            let alloy=dark ? Color(white:0.78):Color(red:1,green:0.986,blue:0.965)
            let shadow=dark ? Color(red:0.88,green:0.33,blue:0.43):Color(red:0.53,green:0.112,blue:0.203)
            if large {
                let circle=Path(ellipseIn:CGRect(x:-43,y:-43,width:86,height:86))
                context.fill(circle,with:.color(accent.opacity(0.055)))
                context.stroke(circle,with:.color(accent.opacity(0.23)),style:StrokeStyle(lineWidth:1,dash:[8,4,2,4]))
                context.stroke(Path(ellipseIn:CGRect(x:-36,y:-36,width:72,height:72)),with:.color(accent.opacity(0.20)),lineWidth:0.7)
            }
            for side in [-1.0,1.0] {
                var mirror=context
                mirror.scaleBy(x:side,y:1)
                mirror.fill(polygon([4,-3,24,-13,72,-30,58,-9,20,2,43,-1,31,10,14,13]),with:.color(shadow))
                mirror.fill(polygon([7,-4,27,-15,72,-30,48,-16,16,-4]),with:.color(accent))
                mirror.fill(polygon([12,-1,33,-10,64,-24,56,-14,24,-2]),with:.color(alloy))
                mirror.fill(polygon([12,5,39,0,27,6,17,8]),with:.color(alloy))
                mirror.fill(polygon([6,8,29,13,9,18]),with:.color(accent))
                if large {
                    mirror.fill(polygon([48,20,50,25,55,27,50,29,48,34,46,29,41,27,46,25]),with:.color(accent.opacity(0.56)))
                    mirror.fill(Path(ellipseIn:CGRect(x:58,y:16,width:3,height:3)),with:.color(accent.opacity(0.5)))
                }
            }
            context.fill(polygon([0,-25,18,-4,15,14,0,33,-15,14,-18,-4]),with:.color(shadow))
            context.fill(polygon([0,-20,15,-3,11,12,0,27,-11,12,-15,-3]),with:.color(alloy))
            context.fill(polygon([0,-15,11,-2,0,19,-11,-2]),with:.color(accent))
            context.fill(polygon([0,-8,5,-1,0,6,-5,-1]),with:.color(.white))
        }.accessibilityHidden(true)
    }
}

@MainActor private struct CargoHandle:NSViewRepresentable {
    let store:CargoStore
    func makeNSView(context:Context)->Handle {Handle(frame:.zero)}
    func updateNSView(_ nsView:Handle,context:Context){nsView.store=store}
    final class Handle:NSView {
        weak var store:CargoStore?
        override init(frame frameRect:NSRect){
            super.init(frame:frameRect)
            registerForDraggedTypes(CargoStore.acceptedTypes)
        }
        required init?(coder:NSCoder){nil}
        override func mouseDown(with event:NSEvent){window?.performDrag(with:event)}
        override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation {
            sender.draggingPasteboard.types?.contains(CargoBoard.idsType)==true ? []:.copy
        }
        override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
            store?.accept(sender.draggingPasteboard) == true
        }
    }
}


private struct CargoHatch:View {
    var accent:Color
    var compact:Bool
    var body:some View {
        let span:CGFloat=compact ? 82:160
        ZStack(alignment:.bottomTrailing) {
            StreliziaMark(size:span*0.77)
                .saturation(0.72).opacity(compact ? 0.070:0.085)
                .offset(x:-span*0.09,y:-span*0.018)
            Canvas { context,size in
                let s=size.width/160
                context.scaleBy(x:s,y:s)
                var rail=Path()
                rail.move(to:.init(x:0,y:127));rail.addLine(to:.init(x:54,y:127))
                rail.addLine(to:.init(x:62,y:119));rail.addLine(to:.init(x:123,y:119))
                rail.addLine(to:.init(x:153,y:89));rail.addLine(to:.init(x:153,y:40))
                rail.addLine(to:.init(x:159,y:34));rail.addLine(to:.init(x:159,y:0))
                context.stroke(rail,with:.color(accent.opacity(0.18)),style:StrokeStyle(lineWidth:1.25,lineJoin:.round))
                for n in 0...2 {
                    let x=CGFloat(117-9*n)
                    var slot=Path()
                    slot.move(to:.init(x:x,y:124));slot.addLine(to:.init(x:x+7,y:124))
                    slot.addLine(to:.init(x:x+2,y:129));slot.addLine(to:.init(x:x-5,y:129))
                    slot.closeSubpath()
                    context.fill(slot,with:.color(accent.opacity(0.22)))
                }
            }.frame(width:span,height:span*0.82)
        }
    }
}
