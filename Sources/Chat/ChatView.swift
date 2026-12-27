import AppKit
import SwiftUI

/// Cocoa sends Return to the input method first. Only a committed newline
/// submits the message. A marked selection (e.g. pinyin) stays in the editor.
private struct ChatInput: NSViewRepresentable {
    @ObservedObject var chat:ChatSession
    final class Field:NSTextView {
        weak var chat:ChatSession?
        private let edits = UndoManager()
        override var undoManager:UndoManager? {edits}
        override func didChangeText() {
            super.didChangeText()
            if !hasMarkedText() { chat?.draft = string }
        }
        override func keyDown(with event:NSEvent) {
            guard !hasMarkedText() else {super.keyDown(with:event);return}
            if [36,76].contains(event.keyCode) {
                if event.modifierFlags.intersection([.shift,.option]).isEmpty {
                    chat?.draft = string; chat?.send()
                } else {insertNewline(nil)}
            } else if event.keyCode == 53 { window?.performClose(nil) }
            else {super.keyDown(with:event)}
        }
        func sync(_ value:String) {
            guard !hasMarkedText(), string != value else {return}
            string = value
            edits.removeAllActions()
            setSelectedRange(NSRange(location:(value as NSString).length,length:0))
        }
    }
    func makeNSView(context:Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let field = Field(frame:CGRect(x:0,y:0,width:280,height:46))
        field.chat = chat
        field.isRichText = false
        field.importsGraphics = false
        field.isAutomaticQuoteSubstitutionEnabled = false
        field.isAutomaticDashSubstitutionEnabled = false
        field.allowsUndo = true
        field.drawsBackground = false
        field.font = .systemFont(ofSize:14)
        field.textColor = .labelColor
        field.isVerticallyResizable = true
        field.autoresizingMask = [.width]
        field.textContainer?.widthTracksTextView = true
        field.textContainerInset = .init(width:0,height:4)
        field.setAccessibilityLabel("对 02 说")
        scroll.documentView = field
        return scroll
    }
    func updateNSView(_ view:NSScrollView,context:Context) {
        guard let field = view.documentView as? Field else {return}
        field.sync(chat.draft)
        field.isEditable = !chat.busy
    }
}

struct ChatView: View {
    @ObservedObject var chat:ChatSession
    @State private var adding = false
    @State private var confirmClear = false
    @Environment(\.colorScheme) private var scheme
    private var accent: Color {scheme == .dark ? Color(red:1,green:0.6,blue:0.66) : Color(red:0.78,green:0.18,blue:0.30)}
    private var paper:Color {scheme == .dark ? Color(red:0.14,green:0.12,blue:0.14):Color(red:1,green:0.98,blue:0.967)}
    private var avatar:some View {
        ZStack {
            Circle().fill(Color.pink.opacity(0.14))
            if let image = PetBadge.avatar {
                Image(nsImage:image).resizable().scaledToFit()
            } else {Image(systemName:"heart.fill").foregroundStyle(accent)}
        }.clipShape(Circle())
    }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                avatar.frame(width:37,height:37)
                VStack(alignment:.leading,spacing:2) {
                    Text("02 · Darling").font(.system(size:16,weight:.bold,design:.rounded))
                    Text(chat.provider.label + (chat.profile.model.isEmpty ? "" : " · " + chat.profile.model))
                        .foregroundStyle(.secondary).font(.caption).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Button {confirmClear = true} label:{Image(systemName:"square.and.pencil").frame(width:26,height:30)}
                    .accessibilityLabel("新对话").help("清空这次对话").disabled(chat.turns.isEmpty && chat.draft.isEmpty && !chat.busy)
                    .alert("开始新对话？",isPresented:$confirmClear) {
                        Button("取消",role:.cancel){}
                        Button("清空对话",role:.destructive){chat.clear()}
                    } message:{Text("清除 02 窗口里的消息和草稿。服务端和命令行工具的记录由对应服务管理。")}
                Button {chat.settings?()} label:{Image(systemName:"slider.horizontal.3").frame(width:26,height:30)}
                    .accessibilityLabel("模型设置").help("模型设置")
            }.padding(.horizontal,16).padding(.vertical,11).buttonStyle(.plain)
            Divider()
            dialogue
            if let error = chat.error {
                HStack {
                    Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:0)
                    Button("设置"){chat.settings?()}
                    if !chat.draft.isEmpty {Button("重试"){chat.send()}}
                }.controlSize(.small).padding(.horizontal,14).padding(.bottom,8)
            }
            composer
        }.background(paper).tint(accent)
    }
    private var greeting:some View {
        VStack(alignment:.leading,spacing:10) {
            let options = chat.traits?() ?? CompanionOptions()
            Text("在听呢，\(options.name)。").font(.system(size:19,weight:.semibold,design:.rounded))
            Text("今天，想从哪儿说起？").foregroundStyle(.secondary)
            HStack(spacing:7) {
                ForEach(["给我打打气","聊点轻松的","陪我理理思路"],id:\.self) { phrase in
                    Button {chat.draft = phrase} label:{
                        Text(phrase).font(.system(size:12,weight:.medium)).padding(.horizontal,10).padding(.vertical,6)
                            .background(accent.opacity(0.085),in:Capsule())
                    }.buttonStyle(.plain).foregroundStyle(accent)
                }
            }.padding(.top,4)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,10)
    }
    private func bubble(_ text:String,mine:Bool) -> some View {
        HStack(alignment:.top,spacing:7) {
            if mine { Spacer(minLength:29) }
            else { avatar.frame(width:25,height:25) }
            Text(verbatim:mine ? text : text.replacingOccurrences(of:"Darling",with:chat.traits?().name ?? "Darling"))
                .textSelection(.enabled).font(.system(size:14)).lineSpacing(3)
                .fixedSize(horizontal:false,vertical:true)
                .padding(.horizontal,12).padding(.vertical,9)
                .background(mine ? accent.opacity(0.135) : Color(nsColor:.controlBackgroundColor),
                            in:RoundedRectangle(cornerRadius:14))
            if !mine { Spacer(minLength:8) }
        }
    }
    private var dialogue:some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    if chat.turns.isEmpty && chat.sending == nil {greeting}
                    ForEach(chat.turns) { turn in
                        VStack(alignment:.trailing,spacing:5) {
                            if let kind = turn.attachment {
                                Label("仅该轮 · " + kind.rawValue,systemImage:"paperclip").font(.caption).foregroundStyle(.secondary)
                            }
                            bubble(turn.input,mine:true)
                        }
                        bubble(turn.answer,mine:false)
                    }
                    if let text = chat.sending {
                        bubble(text,mine:true)
                        HStack(spacing:8){ProgressView().controlSize(.small);Text("让我想想…")}.foregroundStyle(.secondary)
                    }
                    Color.clear.frame(height:1).id("end")
                }.frame(maxWidth:.infinity,alignment:.leading).padding(15)
            }
            .onChange(of:chat.sending,initial:true) { _,_ in
                DispatchQueue.main.async { proxy.scrollTo("end",anchor:.bottom) }
            }
            .onChange(of:chat.attached) { _,_ in
                DispatchQueue.main.async { proxy.scrollTo("end",anchor:.bottom) }
            }
        }
    }
    private var composer:some View {
        VStack(spacing:6) {
            if let summary = chat.attached {
                VStack(alignment:.leading,spacing:4) {
                    HStack {
                        Label("仅本次附上 · " + summary.kind.rawValue,systemImage:"paperclip").font(.caption.bold())
                        Spacer()
                        Button {chat.attach(nil)} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).disabled(chat.busy)
                    }
                    ScrollView {Text(verbatim:summary.text).font(.caption).frame(maxWidth:.infinity,alignment:.leading)}
                        .frame(height:53)
                }.foregroundStyle(.secondary).padding(.horizontal,7)
            }
            ChatInput(chat:chat).id(chat.editorID).frame(height:51)
            HStack(spacing:9) {
                Button {adding.toggle()} label:{Image(systemName:"plus.circle").font(.system(size:17))}
                    .accessibilityLabel("附上摘要").help("选择并预览本轮摘要").buttonStyle(.plain).disabled(chat.busy)
                    .popover(isPresented:$adding,arrowEdge:.top){ChatAttachmentPicker(chat:chat,close:{adding = false})}
                Text(chat.attached == nil ? "回车发送 · ⇧ 回车换行" : "发送时会附上这份摘要")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if chat.busy {
                    Button("停止"){chat.cancel()}.disabled(chat.saving)
                } else {
                    Button {chat.send()} label:{
                        Image(systemName:"arrow.up.circle.fill").font(.system(size:26,weight:.semibold)).foregroundStyle(accent)
                    }.buttonStyle(.plain).disabled(chat.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel("发送").help("发送")
                }
            }.padding(.horizontal,5)
        }.padding(8).background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).stroke(accent.opacity(0.24)))
            .padding(.horizontal,12).padding(.bottom,8)
        .safeAreaInset(edge:.bottom,spacing:0) {
            Text("不自动附加资料 · 最多携带最近 6 轮普通对话")
                .font(.caption2).foregroundStyle(.secondary).padding(.bottom,8)
        }
    }
}

private struct ChatAttachmentPicker:View {
    @ObservedObject var chat:ChatSession
    let close:()->Void
    @State private var kind = ChatAttachment.agenda
    @State private var names = false
    var body:some View {
        let sample = chat.context?(kind,names)
        let anonymous = chat.context?(kind,false)
        let named = chat.context?(kind,true)
        VStack(alignment:.leading,spacing:11) {
            Text("只附在下一条消息里").font(.headline)
            Picker("内容",selection:$kind) {
                ForEach(ChatAttachment.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().onChange(of:kind) { _,_ in names = false }
            if anonymous != named { Toggle("包含可见的名称",isOn:$names) }
            ScrollView {
                Text(verbatim:sample?.text ?? "暂无可分享的内容。可在「陪伴与互动」检查日程、工作和记忆设置。")
                    .frame(maxWidth:.infinity,alignment:.leading).font(.callout).lineSpacing(3)
            }.frame(height:97)
            Text("这轮消息和回复不会自动附在后续对话中。").foregroundStyle(.secondary).font(.caption)
            HStack {
                Spacer()
                Button("取消",action:close)
                Button("附上摘要") {chat.attach(sample);close()}.disabled(sample == nil).buttonStyle(.borderedProminent)
            }
        }.padding(16).frame(width:324)
    }
}
