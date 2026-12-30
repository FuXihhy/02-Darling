import SwiftUI
import AppKit

/// A single-line capture with optional notes. No scheduling controls live in this list.
@MainActor struct WishListView: View {
    @ObservedObject var store: WishStore
    @Binding var query: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var field: Field?
    @State private var scrollHome = 0
    private enum Field { case title, note }
    private var accent: Color {PlannerTheme.red}
    private var animation: Animation? {reduceMotion ? nil : .easeInOut(duration: 0.18)}
    private var activeSearch: Bool {!query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty}
    private var enabled: Bool {!store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty}

    var body: some View {
        let matches = store.matching(query)
        let ideas = matches.filter { !$0.fulfilled }
        let done = matches.filter(\.fulfilled)
        VStack(alignment: .leading, spacing: 12) {
            if let error = store.error {Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(accent)}
            capture
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        Color.clear.frame(height: 1).id("firstWish")
                        if matches.isEmpty {
                            VStack(spacing: 9) {
                                Image(systemName: activeSearch ? "magnifyingglass" : "heart.text.square")
                                    .font(.system(size: 30, weight: .light)).foregroundStyle(accent)
                                Text(activeSearch ? "没找到这个想法" : "有点想做，就先记在这里").font(.headline)
                                Text(activeSearch ? "也可以搜备注里的字。" : "想吃的小面，想去的北海道，都不用先选日子。")
                                    .foregroundStyle(.secondary).font(.callout)
                            }.frame(maxWidth: .infinity, minHeight: 168)
                        }
                        ForEach(ideas) { item in row(item) }
                        if !done.isEmpty {
                            let show = store.expanded || activeSearch
                            HStack(spacing: 8) {
                                if !activeSearch {
                                    Image(systemName: show ? "chevron.down" : "chevron.right")
                                        .font(.caption.weight(.medium)).frame(width: 11)
                                }
                                Text("如愿了  \(done.count)").font(.callout.weight(.semibold))
                                Rectangle().fill(.quaternary).frame(height: 1)
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9).padding(.vertical, 9).contentShape(Rectangle())
                            .onTapGesture { if !activeSearch { withAnimation(animation) {store.expanded.toggle()} } }
                            .accessibilityAddTraits(.isButton)
                            if show {ForEach(done) { item in row(item) }}
                        }
                        Color.clear.frame(height: 22)
                    }.padding(.trailing, 4)
                }
                .onChange(of: scrollHome) { _,_ in
                    withAnimation(animation) {proxy.scrollTo("firstWish", anchor: .top)}
                }
            }
            HStack(spacing: 7) {
                TodoWings().frame(width: 29, height: 17)
                if store.removed != nil {
                    Text("已移除")
                    Button("撤销") { undo() }.buttonStyle(.plain).foregroundStyle(accent)
                } else {
                    Text("CODE · 002").font(.system(size: 10, weight: .semibold, design: .rounded)).tracking(1.2)
                }
                Spacer()
                Text("点开写备注     ⌘ N  新想法")
            }.foregroundStyle(.secondary).font(.caption).frame(height: 19)
        }
        .disabled(store.blocked)
        .background(TodoKeys(key: handleKey))
        .onDisappear {store.editing = nil}
    }

    private var capture: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 11) {
                Image(systemName: "heart").font(.system(size: 16, weight: .medium)).foregroundStyle(accent)
                TextField("有什么想做的？", text: $store.draft)
                    .font(.system(size: 14)).textFieldStyle(.plain).focused($field, equals: .title)
                    .onSubmit {add()}.accessibilityIdentifier("wish.new")
                Button {
                    store.showNote.toggle()
                    field = store.showNote ? .note : .title
                } label: {
                    Label(store.showNote ? "收起备注" : (store.draftNote.isEmpty ? "加备注" : "有备注"),
                          systemImage: "text.alignleft")
                        .font(.callout).foregroundStyle(store.showNote || !store.draftNote.isEmpty ? accent : .secondary)
                }.buttonStyle(.plain).help("可选，随想法一起保存")
                Button {add()} label: {
                    Image(systemName: "return").frame(width: 30, height: 25)
                        .background(accent.opacity(enabled ? 1 : 0.08), in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(enabled ? Color.white : accent)
                }.buttonStyle(.plain).disabled(!enabled).help("记下来").accessibilityLabel("记下来")
            }
            if store.showNote {
                Divider().padding(.leading, 27)
                TextField("比如那家店在哪，或想和谁一起去", text: $store.draftNote, axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...4).focused($field, equals: .note)
                    .padding(.leading, 27).padding(.vertical, 3)
                    .accessibilityIdentifier("wish.new.note")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(accent.opacity(0.058), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(accent.opacity(field == nil ? 0.14 : 0.48)))
        .onChange(of: field) { _, value in if value != nil {store.editing = nil} }
    }

    @ViewBuilder private func row(_ item: Wish) -> some View {
        if store.editing == item.id {
            WishEdit(entry: item, store: store).id(item.id)
        } else {
            WishLine(store: store, item: item, query: query)
        }
    }
    private func add() {
        if store.add() != nil {query = ""; scrollHome += 1}
        field = .title
    }
    private func undo() {
        store.undoRemoval()
        query = ""
    }
    private func handleKey(_ event: NSEvent, _ editor: Bool) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .shift, .option])
        if flags == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "n": store.editing = nil; field = .title; return true
            case "z" where !editor && store.removed != nil: undo(); return true
            default: break
            }
            if [36,76].contains(event.keyCode), field != nil, store.editing == nil {
                if !event.isARepeat {add()}
                return true
            }
        }
        if flags.isEmpty, event.keyCode == 53, field != nil {
            field = nil
            return true
        }
        return false
    }
}

@MainActor private struct WishLine: View {
    @ObservedObject var store: WishStore
    let item: Wish
    let query: String
    @State private var target = false
    private static let dragType = "local.darling.wish-id"
    private var accent: Color {PlannerTheme.red}
    var body: some View {
        HStack(spacing: 12) {
            TodoDragGrip()
                .help("拖动排序").accessibilityLabel("拖动排序")
                .onDrag {
                    let provider = NSItemProvider()
                    provider.registerDataRepresentation(forTypeIdentifier: Self.dragType, visibility: .ownProcess) { handler in
                        handler(Data(item.id.uuidString.utf8), nil)
                        return nil
                    }
                    return provider
                }
            Button {store.editing = item.id} label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(item.fulfilled ? Color.secondary : Color.primary).lineLimit(2)
                    if !item.note.isEmpty {
                        Text(item.note).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }
                }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).help("编辑想法和备注")
            Button {store.mark(item.id)} label: {
                Image(systemName: item.fulfilled ? "heart.fill" : "heart")
                    .font(.system(size: 15)).foregroundStyle(item.fulfilled ? accent : Color.secondary)
                    .frame(width: 27, height: 30).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .help(item.fulfilled ? "放回想做的事" : "已经如愿了")
                .accessibilityLabel(item.fulfilled ? "放回想做的事" : "已经如愿了")
            Menu {
                Button("编辑想法和备注") {store.editing = item.id}
                Button(item.fulfilled ? "放回想做的事" : "如愿了") {store.mark(item.id)}
                Divider()
                Button("移除", role: .destructive) {store.remove(item.id)}
            } label: {
                Image(systemName: "ellipsis").frame(width: 22, height: 28)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多操作")
        }
        .padding(.horizontal, 11).padding(.vertical, 8)
        .background(target ? accent.opacity(0.09) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .bottom) {Divider().padding(.leading, 42)}
        .onDrop(of: [Self.dragType], isTargeted: $target) { providers in
            guard let source = providers.first else {return false}
            source.loadDataRepresentation(forTypeIdentifier: Self.dragType) { data, _ in
                guard let data, let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else {return}
                DispatchQueue.main.async {store.move(id, to: item.id, matching: query)}
            }
            return true
        }
    }
}

@MainActor private struct WishEdit: View {
    let entry: Wish
    @ObservedObject var store: WishStore
    @State private var title: String
    @State private var note: String
    @State private var closed = false
    @FocusState private var editingNote: Bool
    init(entry: Wish, store: WishStore) {
        self.entry = entry
        self.store = store
        _title = State(initialValue: entry.title)
        _note = State(initialValue: entry.note)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            TextField("想做的事", text: $title)
                .textFieldStyle(.plain).font(.system(size: 15, weight: .semibold))
                .onSubmit {editingNote = true}
            TextField("加点备注，随时回来补充", text: $note, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(2...6).focused($editingNote)
                .accessibilityIdentifier("wish.edit.note")
            HStack {
                Spacer()
                Button("取消") {closed = true; store.editing = nil}.keyboardShortcut(.cancelAction)
                Button("收好") {
                    if store.edit(entry.id, title: title, note: note) {
                        closed = true
                        store.editing = nil
                    }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
            }.controlSize(.small)
        }
        .padding(13)
        .background(PlannerTheme.red.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(PlannerTheme.red.opacity(0.24)))
        .onAppear {editingNote = true}
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            if !closed {store.edit(entry.id, title: title, note: note)}
        }
        .onDisappear {
            if !closed {store.edit(entry.id, title: title, note: note)}
        }
    }
}
