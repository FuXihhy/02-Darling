import SwiftUI
import AppKit

@MainActor final class CargoSheetDelegate:NSObject,NSWindowDelegate {
    var clear:(()->Void)?
    func windowWillClose(_ notification:Notification) {clear?()}
}

@MainActor final class CargoTransfer:NSObject,ObservableObject,NSWindowDelegate {
    @Published private(set) var window:NSWindow?
    private var work:Task<Void,Never>?
    private(set) var packing=false
    private var finishInBackground=false
    private weak var sourceStore:CargoStore?
    private var released:(ids:[UUID],message:String)?
    func finishPacking() async {
        if packing {await work?.value}
    }
    private var generation=UUID()
    private var root:URL?
    private var executable:URL?
    private var todoID:UUID?
    private var statusByID=[String:String]()
    private var drafts=[String:String]()
    private var key=""
    var didStart:((UUID?,String)->Void)?
    var didFinish:(()->Void)?
    @Published private(set) var records=[CargoItem]()
    @Published private(set) var brief:CargoBrief?
    @Published private(set) var jobID:String?
    @Published private(set) var state=""
    @Published private(set) var error=""
    @Published private(set) var output=""
    @Published private(set) var busy=false
    @Published private(set) var working=false
    @Published private(set) var project:URL?
    @Published var text=""
    @Published var confirmRisk=false
    @Published var preview=false
    private var isolated=false
    var protectedIDs:Set<UUID> {Set(records.map(\.id))}
    var hasCLI:Bool {executable != nil}
    var risk:Bool {brief.map{CargoBrief.sensitive($0.prompt(text))} ?? false}
    var canSubmit:Bool {
        !working && !isolated && hasCLI && brief?.blocked==false &&
            !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && (!risk || confirmRisk)
    }
    func status(for id:String)->String? {statusByID[id]}
    func present(ids:[UUID],store:CargoStore,title:String,todo:UUID?,executable:URL?,isolated:Bool) {
        if busy {bringForward();return}
        if let existing=store.preview,existing !== self,!existing.records.isEmpty {existing.bringForward();return}
        let wanted=Set(ids)
        let items=store.items.filter{wanted.contains($0.id)}
        guard items.count==wanted.count else {store.message="部分资料已移除，请重新选择。";return}
        let newKey=(todo?.uuidString ?? "")+items.map{$0.id.uuidString}.joined(separator:"/")
        if key==newKey,window != nil,released != nil || records.map(\.id)==items.map(\.id) {bringForward();return}
        saveDraft()
        sourceStore=store;released=nil
        key=newKey;todoID=todo;root=store.root;self.isolated=isolated;self.executable=executable
        text=drafts[key] ?? title;jobID=nil;project=nil;output="";preview=false
        store.preview=self
        records=items
        if window==nil {
            let w=NSWindow(contentRect:NSRect(x:0,y:0,width:530,height:540),
                           styleMask:[.titled,.resizable,.closable,.miniaturizable],backing:.buffered,defer:false)
            w.title="交给 Codex";w.isReleasedWhenClosed=false;w.delegate=self
            w.minSize=NSSize(width:475,height:495)
            let host=NSHostingView(rootView:CargoTransferView(flow:self))
            host.sizingOptions=[]
            w.contentView=host;w.center()
            if isolated {w.alphaValue=0;w.ignoresMouseEvents=true}
            window=w
        }
        prepare();bringForward()
    }
    func bringForward() {
        finishInBackground=false
        if let released,output.isEmpty {restorePreview(released)}
        if isolated {window?.orderFrontRegardless();return}
        NSApp.activate()
        if window?.isMiniaturized==true {window?.deminiaturize(nil)}
        window?.makeKeyAndOrderFront(nil)
    }
    private func releaseBackgroundPreview() {
        guard finishInBackground else {return}
        finishInBackground=false
        // Keep the answer, task draft and thread reachable from the dashboard.
        // A retry must review the current copies, not the previous send's bytes.
        released=(records.map(\.id),error.isEmpty ? state:error)
        records=[];brief=nil;confirmRisk=false
    }
    private func restorePreview(_ saved:(ids:[UUID],message:String)) {
        guard let sourceStore else {return}
        let current=Dictionary(uniqueKeysWithValues:sourceStore.items.map{($0.id,$0)})
        let restored=saved.ids.compactMap{current[$0]}
        guard restored.count==saved.ids.count else {
            error=saved.message+" 部分资料已移除，请恢复资料或重新选择。"
            return
        }
        released=nil
        records=restored
        prepare()
        error=saved.message+(restored.isEmpty ? "":" 已重新加载资料，请确认后再发送。")
    }
    func hide(){window?.orderOut(nil)}
    private func saveDraft() {
        if !key.isEmpty {drafts[key]=output.isEmpty ? text:nil}
        if drafts.count>12,let old=drafts.keys.first(where:{$0 != key}) {drafts.removeValue(forKey:old)}
    }
    func windowWillClose(_ notification:Notification) {
        if busy {return}
        saveDraft();cancel();records=[];brief=nil;project=nil;jobID=nil;released=nil;sourceStore=nil
        window?.contentView=nil;window=nil
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {
        if busy {finishInBackground=true;hide();return false}
        return true
    }
    func openThread(_ id:String) {
        guard !isolated,DarlingJob.validID(id),let url=URL(string:"codex://threads/\(id)") else {return}
        if !NSWorkspace.shared.open(url) {
            error="未找到能打开会话的应用。可以从本窗口查看答复。"
            if jobID==id {bringForward()}
        }
    }
    func remove(_ item:CargoItem) {
        guard !busy,released==nil else {return}
        records.removeAll{$0.id==item.id}
        prepare()
    }
    private func prepare() {
        guard let root else {return}
        cancel()
        error="";state="正在准备预览…";brief=nil;confirmRisk=false
        let token=generation
        let records=self.records
        working=true
        work=Task { [weak self] in
            let read=Task.detached(priority:.userInitiated){try CargoBrief.prepare(records,root:root)}
            do {
                let value=try await withTaskCancellationHandler(operation:{try await read.value},onCancel:{read.cancel()})
                guard let self,token==self.generation else {return}
                self.brief=value;self.state="";self.working=false
            } catch {
                guard let self,token==self.generation else {return}
                self.error=(error as? CargoIssue)?.errorDescription ?? "预览失败，请检查暂存资料是否可用。"
                self.state="";self.working=false
            }
        }
    }
    func chooseFolder(forExport:Bool) {
        guard let window,!isolated,!working else {return}
        let token=generation
        let panel=NSOpenPanel()
        panel.canChooseFiles=false;panel.canChooseDirectories=true;panel.canCreateDirectories=true
        panel.prompt=forExport ? "在此创建任务包":"选择项目"
        panel.beginSheetModal(for:window){ [weak self] result in
            guard result == .OK,let path=panel.url,let self,token==self.generation else {return}
            if forExport {self.export(to:path)} else {self.project=path}
        }
    }
    func clearProject(){project=nil}
    func copyText() {
        guard !isolated else {return}
        let pb=NSPasteboard.general
        pb.clearContents();pb.setString(text,forType:.string);state="已复制任务说明"
    }
    func export(to path:URL) {
        guard !working,!records.isEmpty,let root else {return}
        error="";busy=true;working=true;packing=true;state="正在整理本地资料…"
        let items=records,task=text,token=generation
        work=Task {
            do {
                try Task.checkCancellation()
                let pack=Task.detached(priority:.userInitiated){try CargoBrief.export(items,root:root,task:task,directory:path)}
                let dest=try await withTaskCancellationHandler(operation:{try await pack.value},onCancel:{pack.cancel()})
                guard token==generation else {return}
                state="任务包已保存在本机"
                if !isolated {NSWorkspace.shared.activateFileViewerSelecting([dest])}
            } catch is CancellationError {
                state="已停止，保留任务说明"
            } catch {
                guard token==generation else {return}
                self.error=(error as? CargoIssue)?.errorDescription ?? "无法保存任务包，请检查目录权限和可用空间。"
                state=""
            }
            packing=false;working=false;busy=false
            // A local export sent to the background no longer needs the
            // preview after the worker finishes. Don't leave an invisible lock.
            if finishInBackground {finishInBackground=false;window?.close()}
        }
    }
    private func started(_ id:String,token:UUID) {
        guard generation==token,jobID==nil else {return}
        jobID=id;statusByID[id]="运行中"
        if working {state="Codex 正在处理…"} else {statusByID[id]=output.isEmpty ? "未完成":"本轮结束"}
        didStart?(todoID,id)
    }
    func send() {
        guard canSubmit,let brief,let executable else {return}
        startSend(brief,executable:executable)
    }
#if QA
    func sendFixture() {
        guard isolated,!working,let brief,let root else {return}
        startSend(brief,executable:root.deletingLastPathComponent().appendingPathComponent("codex"))
    }
#endif
    private func startSend(_ brief:CargoBrief,executable:URL) {
        guard let root else {return}
        // Retain an empty working directory so a later resume has a valid cwd.
        // Neither the shelf nor the temporary image directory is the project.
        let project=self.project ?? root.deletingLastPathComponent().appendingPathComponent("Codex Tasks",isDirectory:true)
        if self.project==nil {
            do {try CargoDisk.prepare(project)}
            catch {self.error="无法创建工作目录，请选择一个项目后重试。";return}
        }
        let task=text
        cancel();working=true;busy=true;error="";output="";state="正在发起新对话…";jobID=nil
        let token=generation
        work=Task {
            do {
                let result=try await brief.send(task:task,tool:executable,project:project) { [weak self] id in
                    Task { @MainActor in self?.started(id,token:token) }
                }
                guard token==generation else {return}
                output=result;state=jobID==nil ? "收到答复，未返回会话编号":"本轮结束"
            } catch {
                guard token==generation else {return}
                self.error=(error as? ChatFailure)?.message ?? "发送失败，资料和说明已保留。可以保存任务包手动继续。"
                state=""
            }
            if let jobID {statusByID[jobID]=output.isEmpty ? "未完成":"本轮结束"}
            working=false;busy=false;releaseBackgroundPreview();didFinish?()
        }
    }
    func cancel() {
        // Keep the preview reserved and wait for the worker to clean up its
        // staging directory before letting a different handoff take over.
        if packing {work?.cancel();state="正在停止打包…";return}
        generation=UUID();work?.cancel();work=nil;packing=false
        if busy {
            state="已停止，保留任务说明"
            if let jobID {statusByID[jobID]="已停止"}
            releaseBackgroundPreview()
            didFinish?()
        }
        working=false;busy=false
    }
}

private struct CargoTransferView:View {
    @ObservedObject var flow:CargoTransfer
    private let red=Color(red:0.8,green:0.21,blue:0.29)
    var body:some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Image(systemName:"paperplane.fill").foregroundStyle(red)
                Text("新建 Codex 对话").font(.title3.bold())
                Spacer()
                Button { flow.chooseFolder(forExport:false) } label:{
                    Label(flow.project?.lastPathComponent ?? "独立任务",systemImage:"folder")
                        .lineLimit(1)
                }.disabled(flow.working).help(flow.project?.path ?? "可选项目目录，默认使用独立的本机目录")
                if flow.project != nil { Button {flow.clearProject()} label:{Image(systemName:"xmark")}.disabled(flow.working) }
            }
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    if flow.output.isEmpty {
                        HStack {
                            Text("资料 · \(flow.records.count)").font(.headline)
                            Spacer()
                            Button(flow.preview ? "收起正文":"查看发送内容"){flow.preview.toggle()}
                                .buttonStyle(.plain).foregroundStyle(red).disabled(flow.brief==nil)
                        }
                        ForEach(flow.records) { item in
                            VStack(alignment:.leading,spacing:4) {
                                HStack {
                                    Image(systemName:"paperclip").foregroundStyle(.secondary)
                                    Text(item.name).lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    Button {flow.remove(item)} label:{Image(systemName:"minus.circle")}
                                        .buttonStyle(.borderless).help("本次不附加").disabled(flow.busy)
                                }
                                if let p=flow.brief?.parts.first(where:{$0.id==item.id}) {
                                    if let warning=p.warning {Text(warning).font(.caption).foregroundStyle(.orange)}
                                    if flow.preview,let data=p.image,let image=NSImage(data:data) {
                                        Image(nsImage:image).resizable().scaledToFit().frame(maxHeight:172)
                                    }
                                }
                            }.padding(9).background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:9))
                        }
                        if flow.preview,let brief=flow.brief {
                            Text(brief.prompt(flow.text)).font(.callout).textSelection(.enabled)
                                .frame(maxWidth:.infinity,alignment:.leading)
                        }
                        Text("任务说明").font(.headline)
                        TextEditor(text:$flow.text).font(.body).frame(minHeight:82)
                            .scrollContentBackground(.hidden).padding(8)
                            .background(.background,in:RoundedRectangle(cornerRadius:9))
                            .disabled(flow.busy).onChange(of:flow.text){_,_ in flow.confirmRisk=false}
                        HStack {
                            ForEach(["总结要点","对比分析","整理成笔记","提取待办"],id:\.self) { s in
                                Button(s){flow.text += (flow.text.isEmpty ? "":"\n")+s}.disabled(flow.busy)
                            }
                        }.controlSize(.small)
                        Text("只发送上列文件名、文字、链接和图片。网页不自动访问，图片最长边 2048 像素。目录仅用于归属，不启用文件读取工具。Codex 可能保存对话并消耗额度。")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        if !flow.hasCLI {Text("未找到本机 Codex 命令行工具。可以保存任务包并复制说明。").foregroundStyle(.orange)}
                        if flow.risk {
                            Toggle("内容疑似包含密钥或本机路径，我已检查并同意发送",isOn:$flow.confirmRisk).foregroundStyle(.orange)
                        }
                    } else {
                        Text(flow.output).textSelection(.enabled).lineSpacing(4).frame(maxWidth:.infinity,alignment:.leading)
                    }
                }.padding(.trailing,4)
            }
            if !flow.state.isEmpty || !flow.error.isEmpty || flow.jobID != nil {
                HStack {
                    if flow.working {ProgressView().controlSize(.small)}
                    Text(flow.error.isEmpty ? flow.state:flow.error).font(.callout)
                        .foregroundStyle(flow.error.isEmpty ? Color.secondary:Color.red)
                    Spacer()
                    if let id=flow.jobID { Button("打开会话"){flow.openThread(id)} }
                }
            }
            Divider()
            HStack {
                Button("本地打包…"){flow.chooseFolder(forExport:true)}.disabled(flow.working || flow.records.isEmpty)
                Button("复制说明"){flow.copyText()}.disabled(flow.text.isEmpty)
                Spacer()
                if flow.busy {Button("停止"){flow.cancel()}}
                Button(flow.busy ? "后台运行":"关闭"){flow.window?.performClose(nil)}.keyboardShortcut(.cancelAction)
                if flow.output.isEmpty {
                    Button("确认发送"){flow.send()}.buttonStyle(.borderedProminent).disabled(!flow.canSubmit)
                }
            }
        }.padding(20).frame(minWidth:460,minHeight:455).background(Color(nsColor:.windowBackgroundColor)).tint(red)
    }
}
