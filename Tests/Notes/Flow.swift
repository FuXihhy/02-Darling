import SwiftUI
import AppKit

@main @MainActor
struct NoteFlow {
    static func settle(_ delay: TimeInterval = 0.18) {
        RunLoop.main.run(until: Date().addingTimeInterval(delay))
    }

    static func window<V: View>(_ content: V, _ width: CGFloat, _ height: CGFloat) -> NSWindow {
        let host = NSHostingView(rootView: content.frame(width: width, height: height).background(Color(nsColor: .windowBackgroundColor)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.contentView = host
        // AppKit must attach SwiftUI controls for clicks. Never activate this process or accept user input.
        win.alphaValue = 0
        win.ignoresMouseEvents = true
        win.orderBack(nil)
        win.layoutIfNeeded()
        settle()
        return win
    }

    static func snapshot(_ win: NSWindow, _ name: String) throws {
        let host = win.contentView!
        host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/notes/\(name).png"))
    }

    static func first<T: NSView>(_ type: T.Type, in root: NSView) -> T? {
        if let result = root as? T, (root as? NSTextView)?.isFieldEditor != true { return result }
        for view in root.subviews {
            if let child = first(type, in: view) { return child }
        }
        return nil
    }

    static func key(_ char: String, code: UInt16, flags: NSEvent.ModifierFlags, in window: NSWindow) -> Bool {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: char, charactersIgnoringModifiers: char, isARepeat: false, keyCode: code)!
        let handled = window.performKeyEquivalent(with: event)
        settle()
        return handled
    }

    static func click(_ win: NSWindow, x: CGFloat, y: CGFloat) {
        let point = CGPoint(x: x, y: win.frame.height - y)
        let time = ProcessInfo.processInfo.systemUptime
        for which in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = localClickEvent(which, in: win, at: point, time: time)
            NSApp.postEvent(event, atStart: false)
        }
        while let e = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseUp], until: Date(timeIntervalSinceNow: 0.1),
                                     inMode: .default, dequeue: true) { win.sendEvent(e) }
        settle()
    }

    static func fill(_ value: String, in window: NSWindow) {
        let field = first(NSTextField.self, in: window.contentView!)!
        field.stringValue = value
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
        settle()
    }

    static func selectScope(_ scope: NotesScope, in window: NSWindow) {
        let picker = first(NSSegmentedControl.self, in: window.contentView!)!
        picker.selectedSegment = NotesScope.allCases.firstIndex(of: scope)!
        picker.sendAction(picker.action, to: picker.target)
        settle()
    }

    static func editor(_ window: NSWindow) -> NSTextView? {
        first(NSTextView.self, in: window.contentView!)
    }

    static func screens() {
        let left = CGRect(x: -1000, y: 0, width: 1000, height: 720)
        let right = CGRect(x: 0, y: 0, width: 1200, height: 768)
        let across = CGRect(x: -248, y: 640, width: 400, height: 300)
        let moved = PlannerPinPanel.fit(across, visible: [left, right], fallback: right)
        precondition(left.contains(moved) && moved.size == across.size)
        let restored = PlannerPinPanel.fit(moved, visible: [right], fallback: right)
        precondition(right.contains(restored))
        let minimum = PlannerPinPanel.fit(.zero, visible: [left, right], fallback: right)
        precondition(minimum.size == CGSize(width: 265, height: 205))
    }

    static func firstPage(in folder: URL) throws {
        let store = PlannerStore(directory: folder)
        store.hidden = true
        let page = window(PlannerNotesView(store: store), 665, 565)
        defer { page.close() }
        try snapshot(page, "first-page")
        let firstView = editor(page)!
        precondition(store.notes.isEmpty)
        click(page, x: 565, y: 426)
        precondition(page.firstResponder === firstView && store.notes.isEmpty)
        precondition(key("f", code: 3, flags: [.command], in: page))
        precondition(page.firstResponder !== firstView)
        click(page, x: 243, y: 462)  // blank left margin of the paper
        precondition(page.firstResponder === firstView && store.notes.isEmpty)
        precondition(key("n", code: 45, flags: [.command], in: page))
        precondition(page.firstResponder === firstView && store.notes.isEmpty)
        store.flush()
        precondition(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("planner-v1.json").path))
        let marked = NSAttributedString(string: "shudian", attributes: [.underlineStyle: 1])
        firstView.setMarkedText(marked, selectedRange: NSRange(location: 7, length: 0),
                                replacementRange: NSRange(location: NSNotFound, length: 0))
        settle()
        precondition(firstView.hasMarkedText() && page.firstResponder === firstView)
        precondition(store.notes.isEmpty, "An unfinished composition must not create a note")
        firstView.insertText("书店", replacementRange: firstView.markedRange())
        settle()
        precondition(store.notes.count == 1 && store.notes.first?.text == "书店")
        precondition(page.firstResponder === firstView && editor(page) === firstView)
        let saved = store.notes[0]
        firstView.insertText("清单", replacementRange: firstView.selectedRange())
        settle()
        precondition(store.note(saved.id)?.text == "书店清单")
        click(page, x: 144, y: 375) // Empty space below a short list
        precondition(store.selectedNote == nil && editor(page)?.string == "")
        precondition(store.notes.count == 1 && store.note(saved.id)?.text == "书店清单")
        click(page, x: 144, y: 375)
        precondition(store.selectedNote == nil && store.notes.count == 1)
        click(page, x: 85, y: 174)
        precondition(store.selectedNote == saved.id && editor(page)?.string == "书店清单")
        fill("没有这一条", in: page)
        precondition(editor(page)?.string == "" && store.selectedNote == nil)
        click(page, x: 495, y: 310)
        let second = editor(page)!
        precondition(page.firstResponder === second && store.notes.count == 1)
        second.insertText("买明信片", replacementRange: second.selectedRange())
        settle()
        precondition(store.notes.count == 2 && store.note(saved.id)?.text == "书店清单")
        precondition(store.note(store.selectedNote)?.text == "买明信片" && page.firstResponder === second)
        precondition(first(NSTextField.self, in: page.contentView!)?.stringValue == "")
        fill("买明信片", in: page)
        click(page, x: 85, y: 385)
        precondition(store.selectedNote == nil && store.notes.count == 2)
        precondition(first(NSTextField.self, in: page.contentView!)?.stringValue == "买明信片")
        click(page, x: 430, y: 389)
        let third = editor(page)!
        precondition(page.firstResponder === third && third.string.isEmpty)
        third.setMarkedText(marked, selectedRange: NSRange(location: 7, length: 0),
                            replacementRange: NSRange(location: NSNotFound, length: 0))
        settle()
        precondition(third.hasMarkedText() && store.notes.count == 2 && store.selectedNote == nil)
        third.insertText("书店地址", replacementRange: third.markedRange())
        settle()
        precondition(page.firstResponder === third && store.note(store.selectedNote)?.text == "书店地址")
        precondition(store.notes.count == 3 && store.notes.contains { $0.text == "买明信片" })
        precondition(first(NSTextField.self, in: page.contentView!)?.stringValue == "")
        store.flush()
        precondition(PlannerStore(directory: folder).notes == store.notes)
        print("PASS blank page single click, empty ⌘N, marked Chinese input, stable caret and safe no-result write")
    }

    static func color(_ win: NSWindow, at point: CGPoint) -> Int {
        let view = win.contentView!
        view.layoutSubtreeIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        let x = Int(point.x * Double(rep.pixelsWide) / view.bounds.width)
        let y = Int(point.y * Double(rep.pixelsHigh) / view.bounds.height)
        let color = rep.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
        return Int(color.redComponent * 255) << 16 | Int(color.greenComponent * 255) << 8 | Int(color.blueComponent * 255)
    }

    static func styles(_ store: PlannerStore, id: UUID, notes: NSWindow, pin: NSWindow, folder: URL) throws {
        precondition(pin.level == .normal)
        let previous = store.note(id)!
        var papers = Set<Int>(), pins = Set<Int>(), selections = Set<Int>()
        for i in [1, 2, 3, 0] {
            let chooser = window(PaperStyleChooser(selection: store.note(id)!.motif) { selected in
                store.update(id) { $0.motif = selected }
            }, 298, 102)
            if i == 1 { try snapshot(chooser, "chooser") }
            click(chooser, x: 44 + 70 * CGFloat(i), y: 48)
            chooser.close()
            precondition(store.note(id)?.motif == i && store.selectedNote == id)
            precondition(store.note(id)?.edited == previous.edited)
            precondition(editor(pin)?.string == previous.text && editor(notes)?.string == previous.text)
            papers.insert(color(notes, at: .init(x: 275, y: 400)))
            pins.insert(color(pin, at: .init(x: 9, y: 95)))
            selections.insert(color(notes, at: .init(x: 29, y: 180)))
            try snapshot(notes, "style-\(i)")
            try snapshot(pin, "pin-\(i)")
            store.flush()
            precondition(PlannerStore(directory: folder).note(id)?.motif == i)
        }
        precondition(papers.count == 4, "Expected four distinct editor paper colours")
        precondition(pins.count == 4, "Expected four distinct sticky paper colours")
        precondition(selections.count == 4, "Expected four distinct sidebar selection colours")
        print("PASS 4 style clicks, distinct paper, sidebar, normal-level desktop note, preserved editing timestamp, restart")
    }

    static func main() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("02-Notes-" + UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        try firstPage(in: root.appendingPathComponent("blank"))
        let store = PlannerStore(directory: root)
        store.hidden = true  // Pin events only touch our temporary store.
        for i in 1...12 {
            let id = store.newNote()
            store.update(id) {
                $0.text = "笔记 \(i)\n今天的阅读重点第 \(i) 项和接下来要继续跟进的工作内容"
                $0.favorite = i % 2 == 0
                $0.pinned = i % 3 == 0
                $0.motif = i % 4
            }
        }
        let sample = store.newNote()
        store.update(sample) {
            $0.text = "周末的书店\n\n想找一本关于东京街景的摄影集。\n顺路喝一杯热牛奶。"
            $0.favorite = true
            $0.pinned = true
            $0.link = URL(string: "https://example.org/seattle/long-note-example/图片书目")
        }
        store.onShowNotes = {}
        store.onShowCalendar = {}
        let original = Calendar.current.date(byAdding: .day, value: 3, to: Date())!
        store.schedule(sample, for: original)
        let notes = window(PlannerNotesView(store: store), 665, 565)
        try snapshot(notes, "library")
        let pin = PlannerPinPanel(store: store, item: store.note(sample)!, focus: false)
        pin.setFrame(NSRect(x: 20, y: 52, width: 265, height: 205), display: false)
        settle()
        try snapshot(pin, "pin")
        try styles(store, id: sample, notes: notes, pin: pin, folder: root)
        var saved = false
        let popup = window(NoteReminderEditor(store: store, id: sample) { saved = true }, 310, 504)
        try snapshot(popup, "reminder")
        click(popup, x: 96, y: 333)  // 明天
        fill("1415", in: popup)
        click(popup, x: 125, y: 391)
        let wheel = first(PlannerWheelView.self, in: popup.contentView!)!
        precondition(wheel.accessibilityPerformIncrement())
        settle()
        try snapshot(popup, "reminder-wheel")
        let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: popup.windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        wheel.keyDown(with: enter)
        settle()
        precondition(first(NSTextField.self, in: popup.contentView!)?.stringValue == "15:15")
        print("PASS reminder manual time → hour wheel → manual time")
        fill("29:83", in: popup)
        _ = key("\r", code: 36, flags: [], in: popup)
        precondition(!saved && store.linked(sample)?.date == original)
        fill("１４：１５", in: popup)
        precondition(key("\r", code: 36, flags: [], in: popup) && saved)
        precondition(PlannerDates.calendar.isDateInTomorrow(store.selectedDay))
        precondition(PlannerDates.time(store.selectedDay) == "14:15")
        precondition(store.linked(sample)?.date == store.selectedDay)
        screens()
        let row = store.note(sample)!
        precondition(NotesFilter(scope: .favorites).rows(in: store.notes).count == 7)
        precondition(NotesFilter(scope: .pinned).rows(in: store.notes).count == 5)
        precondition(NotesFilter(query: " EXAMPLE.ORG ").matches(row))
        precondition(NotesFilter(query: " 图片书目 ").matches(row))
        precondition(NotesFilter(query: "东京").preview(row)?.contains("东京") == true)
        precondition(NotesFilter(query: "东京").rows(in: store.notes) == [row])
        precondition(NotesFilter(query: "不存在的标题").rows(in: store.notes).isEmpty)

        precondition(editor(notes)?.string == row.text)
        precondition(editor(pin)?.string == row.text)
        let originalRows = store.notes
        click(notes, x: 120, y: 225) // Five-point gap between the first two rows
        precondition(store.selectedNote == nil && editor(notes)?.string == "")
        try snapshot(notes, "collapsed")
        click(notes, x: 118, y: 170)
        precondition(store.selectedNote == sample && editor(notes)?.string == row.text)
        click(notes, x: 400, y: 300)
        let composing = editor(notes)!
        let preedit = NSAttributedString(string: "shudian", attributes: [.underlineStyle: 1])
        composing.setMarkedText(preedit, selectedRange: NSRange(location: 7, length: 0),
                                replacementRange: NSRange(location: NSNotFound, length: 0))
        settle()
        precondition(composing.hasMarkedText() && store.notes == originalRows)
        click(notes, x: 12, y: 220) // Blank outer margin
        precondition(store.selectedNote == nil && store.notes == originalRows && editor(notes)?.string == "")
        click(notes, x: 118, y: 170)
        precondition(store.selectedNote == sample && editor(notes)?.string == row.text)
        let sidebar = first(NSScrollView.self, in: notes.contentView!)!
        sidebar.contentView.scroll(to: CGPoint(x: 0, y: 224))
        sidebar.reflectScrolledClipView(sidebar.contentView)
        settle()
        precondition(sidebar.contentView.bounds.minY > 0 && store.selectedNote == sample)
        click(notes, x: 170, y: 528) // The bottom strip is independent of scroll position
        precondition(store.selectedNote == nil && editor(notes)?.string == "" && store.notes == originalRows)
        precondition(sidebar.contentView.bounds.minY > 0)
        let reopenedPage = window(PlannerNotesView(store: store), 665, 565)
        precondition(store.selectedNote == nil && editor(reopenedPage)?.string == "")
        reopenedPage.close()
        print("PASS short-list space, row gap, scrolling, fixed bottom space and reopening the blank page")
        fill("笔记 5", in: notes)
        try snapshot(notes, "search")
        precondition(store.note(store.selectedNote)?.title == "笔记 5")
        precondition(editor(notes)?.string == store.note(store.selectedNote)?.text)
        fill("找不到啦", in: notes)
        try snapshot(notes, "empty")
        precondition(store.selectedNote == nil && editor(notes)?.string == "")
        fill("东京", in: notes)
        let replacement = "行程更新\n周日去逛书店。"
        editor(notes)?.insertText(replacement, replacementRange: NSRange(location: 0, length: (row.text as NSString).length))
        settle()
        precondition(store.selectedNote == sample && store.note(sample)?.text == replacement)
        precondition(editor(notes)?.string == replacement && editor(pin)?.string == replacement)
        precondition(store.linked(sample)?.title == "行程更新")
        let searchField = first(NSTextField.self, in: notes.contentView!)!
        precondition(searchField.stringValue.isEmpty)
        let pinAddition = "带上借书证。"
        editor(pin)!.insertText(pinAddition, replacementRange: NSRange(location: (replacement as NSString).length, length: 0))
        settle()
        precondition(editor(notes)?.string == replacement + pinAddition)

        selectScope(.favorites, in: notes)
        click(notes, x: 563, y: 96)  // 取消收藏
        precondition(store.note(sample)?.favorite == false)
        precondition(store.note(store.selectedNote)?.favorite == true)
        selectScope(.pinned, in: notes)
        precondition(store.note(store.selectedNote)?.pinned == true)
        let pinned = store.selectedNote!
        click(notes, x: 590, y: 96)  // 收回便签
        precondition(store.note(pinned)?.pinned == false)
        precondition(store.selectedNote != pinned && store.note(store.selectedNote)?.pinned == true)
        fill("不存在的标题", in: notes)
        let initialCount = store.notes.count
        precondition(key("n", code: 45, flags: [.command], in: notes))
        precondition(store.notes.count == initialCount + 1 && searchField.stringValue.isEmpty)
        precondition(notes.firstResponder === editor(notes))
        precondition(key("n", code: 45, flags: [.command], in: notes))
        precondition(store.notes.count == initialCount + 1)
        precondition(store.note(store.selectedNote)?.pinned == false)
        precondition(key("f", code: 3, flags: [.command], in: notes))
        precondition(notes.firstResponder === searchField.currentEditor())
        // The header action should work even with keyboard focus in the search field.
        click(notes, x: 475, y: 38)  // 新建便签
        try snapshot(notes, "new")
        let new = store.selectedNote!
        precondition(store.note(new)?.pinned == true && editor(notes)?.string == "")
        precondition(first(NSScrollView.self, in: notes.contentView!)!.contentView.bounds.minY > 0)
        let noteEditor = editor(notes)!
        precondition(notes.makeFirstResponder(noteEditor))
        settle()
        // Simulate the NSTextInputClient composition and final commit, without changing system input sources.
        let marked = NSAttributedString(string: "tiandian", attributes: [.underlineStyle: 1])
        noteEditor.setMarkedText(marked, selectedRange: NSRange(location: 8, length: 0),
                                 replacementRange: NSRange(location: NSNotFound, length: 0))
        settle()
        precondition(noteEditor.hasMarkedText())
        noteEditor.insertText("甜点", replacementRange: noteEditor.markedRange())
        settle()
        precondition(!noteEditor.hasMarkedText() && store.note(new)?.text == "甜点")
        notes.appearance = NSAppearance(named: .darkAqua)
        settle()
        try snapshot(notes, "dark")

        // Exercise the sticky window's close button without showing any windows.
        store.panels[sample] = pin
        _ = pin.windowShouldClose(pin)
        settle()
        precondition(store.note(sample)?.pinned == false && store.panels[sample] == nil)
        precondition(store.note(sample)?.frame?.size == CGSize(width: 265, height: 205))
        precondition(store.note(sample)?.text == replacement + pinAddition)
        store.pin(sample, true)
        let future = Calendar.current.startOfDay(for: Date().addingTimeInterval(3 * 86400))
        store.schedule(sample, for: future)
        precondition(store.entries.count == 1 && store.linked(sample)?.date == future)
        store.flush()
        let reopened = PlannerStore(directory: root)
        precondition(reopened.note(sample)?.pinned == true)
        precondition(reopened.note(sample)?.text == replacement + pinAddition)
        precondition(reopened.linked(sample)?.title == "行程更新")
        precondition(reopened.onDay(future).map(\.noteID) == [sample])
        reopened.removeEvent(reopened.linked(sample)!.id)
        precondition(reopened.entries.isEmpty && reopened.note(sample) != nil)
        reopened.schedule(sample, for: future)
        reopened.removeNote(sample)
        precondition(reopened.entries.isEmpty && reopened.note(sample) == nil)
        reopened.flush()
        popup.close()
        notes.close()
        print("PASS notes UI, search, editing, filters, shortcuts, sticky panel, reminder and reload")
    }
}
