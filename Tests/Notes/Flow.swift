import SwiftUI
import AppKit

@main @MainActor
struct NoteFlow {
    static func settle(_ delay: TimeInterval = 0.18) {
        RunLoop.main.run(until: Date().addingTimeInterval(delay))
    }

    static func window<V: View>(_ content: V, _ width: CGFloat, _ height: CGFloat,
                                style: NSWindow.StyleMask = [.borderless]) -> NSWindow {
        let host = NSHostingView(rootView: content.frame(width: width, height: height).background(Color(nsColor: .windowBackgroundColor)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let win = NSWindow(contentRect: host.frame, styleMask: style, backing: .buffered, defer: false)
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
        let folder = ProcessInfo.processInfo.environment["DARLING_NOTES_PREVIEWS"] ?? "build/notes"
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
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

    static func draftsAndTitles(in folder: URL) throws {
        let store = PlannerStore(directory: folder)
        store.hidden = true
        let original = store.newNote(PlannerNote(text: "书店清单\n一本摄影集", favorite: true))
        let page = window(PlannerNotesView(store: store), 665, 565)
        defer { page.close() }
        for i in 0..<4 {
            if i == 3 { click(page, x: 587, y: 38) } // New note toolbar action
            else { precondition(key("n", code: 45, flags: [.command], in: page)) }
            let draft = editor(page)!
            precondition(page.firstResponder === draft && draft.string.isEmpty && store.selectedNote == nil)
            if i == 3 {
                draft.insertText(" \t\n　", replacementRange: draft.selectedRange())
                settle()
            }
            click(page, x: 120, y: 528)
            precondition(store.selectedNote == nil && editor(page)?.string == "")
            store.flush()
            precondition(PlannerStore(directory: folder).notes.map(\.id) == [original])
            click(page, x: 85, y: 174)
            precondition(store.selectedNote == original)
        }
        try snapshot(page, "no-empty-rows")
        click(page, x: 587, y: 38)
        click(page, x: 590, y: 96) // Bookmark a blank draft, then dismiss it.
        click(page, x: 120, y: 528)
        precondition(store.notes.count == 1)
        click(page, x: 587, y: 38)
        let editorView = editor(page)!
        let spaces = " \t\n　\n  "
        editorView.insertText(spaces, replacementRange: editorView.selectedRange())
        settle()
        editorView.setMarkedText("du", selectedRange: NSRange(location: 2, length: 0),
                                 replacementRange: NSRange(location: NSNotFound, length: 0))
        settle()
        precondition(editorView.hasMarkedText() && store.notes.count == 1)
        let words = "读书会  \n  \n  记得带书签"
        editorView.insertText(words, replacementRange: editorView.markedRange())
        settle()
        let new = store.selectedNote!
        precondition(editor(page) === editorView && page.firstResponder === editorView)
        precondition(store.notes.count == 2 && store.note(new)?.text == spaces + words)
        precondition(store.note(new)?.title == "读书会" && store.note(new)?.favorite == false)
        precondition(NotesFilter().preview(store.note(new)!) == "记得带书签")
        let date = Date().addingTimeInterval(7200)
        store.schedule(new, for: date)
        precondition(store.linked(new)?.title == "读书会")
        store.update(new) { $0.text = "　\r\n \t\r\n  周末读书会  \r\n  记得带书签" }
        settle()
        precondition(store.linked(new)?.title == "周末读书会" && editorView.string == store.note(new)?.text)
        try snapshot(page, "first-content-line")
        click(page, x: 587, y: 38)
        click(page, x: 615, y: 96) // A pin alone should not persist a blank note.
        let tentative = store.pinDraft!
        precondition(tentative.pinned && store.note(tentative.id) == nil && store.notes.count == 2)
        store.pin(tentative.id, false)
        precondition(store.pinDraft == nil)
        // Existing blank records from earlier versions still need to survive.
        let pinned = store.newNote(PlannerNote(pinned: true))
        settle()
        try snapshot(page, "title-required")
        let legacy = store.newNote()
        let attachment = store.newNote(PlannerNote(text: " \u{3000}\n", link: URL(string: "https://example.org/book")))
        for id in [legacy, attachment, pinned] {
            store.schedule(id, for: date)
            store.save(PlannerEntry(title: "新备忘", date: date, noteID: id))
            precondition(store.linked(id) == nil)
        }
        var closed = false
        let popup = window(NoteReminderEditor(store: store, id: pinned) { closed = true }, 310, 575)
        _ = key("\r", code: 36, flags: [], in: popup)
        precondition(!closed && store.linked(pinned) == nil)
        popup.close()
        store.flush()
        let reopened = PlannerStore(directory: folder)
        precondition(reopened.notes == store.notes && reopened.entries == store.entries)
        precondition(reopened.note(pinned)?.pinned == true && reopened.note(attachment)?.link != nil)
        // Simulate a v19 linked title, including a legacy blank row, without
        // mutating that archive simply by opening it.
        let file = folder.appendingPathComponent("planner-v1.json")
        var archive = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        var events = archive["events"] as! [[String: Any]]
        events[0]["title"] = "新备忘"
        archive["events"] = events
        let oldData = try JSONSerialization.data(withJSONObject: archive)
        try oldData.write(to: file)
        let upgraded = PlannerStore(directory: folder)
        upgraded.flush()
        let after = try Data(contentsOf: file)
        precondition(upgraded.notes == store.notes && upgraded.linked(new)?.title == "周末读书会" && after == oldData)
        print("PASS ⌘N ×3 + toolbar cancellation, whitespace and Chinese composition, first nonblank title, legacy data, blank sticky/attachment and reminder guard")
    }

    static func temporaryPin(in folder: URL) throws {
        let store = PlannerStore(directory: folder)
        store.testingPanel = true
        let file = folder.appendingPathComponent("planner-v1.json")
        let seed = PlannerNote(favorite: true, motif: 3)
        store.quickNote(seed)
        settle()
        let first = store.panels[seed.id]!
        precondition(first.alphaValue == 0 && first.ignoresMouseEvents)
        let input = editor(first)!
        precondition(first.makeFirstResponder(input))
        input.insertText(" \t\n　", replacementRange: input.selectedRange())
        settle()
        first.setFrame(NSRect(x: 30, y: 65, width: 315, height: 240), display: false)
        first.savePosition()
        store.quickNote()
        store.quickNote()
        settle()
        precondition(store.panels.count == 1 && store.panels[seed.id] === first && input === editor(first))
        precondition(store.pinDraft?.motif == seed.motif && store.pinDraft?.frame == first.frame)
        precondition(store.notes.isEmpty && store.selectedNote == nil)
        store.setPresentationHidden(true)
        precondition(!first.isVisible)
        store.setPresentationHidden(false)
        settle()
        precondition(first.isVisible && editor(first) === input && input.string == " \t\n　")
        store.flush()
        precondition(!FileManager.default.fileExists(atPath: file.path))
        first.performClose(nil)
        settle()
        store.flush()
        precondition(store.pinDraft == nil && store.panels.isEmpty && !FileManager.default.fileExists(atPath: file.path))

        let active = store.newNote(PlannerNote(text: "不会误选另一条", favorite: true))
        store.notesFilter = NotesFilter(query: "误选", scope: .favorites)
        let preserved = store.notesFilter
        store.quickNote()
        settle()
        let discarded = store.pinDraft!
        let panel = store.panels[discarded.id]!
        precondition(panel.makeFirstResponder(editor(panel)!))
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
            characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        NSApp.sendEvent(escape)
        settle()
        precondition(store.pinDraft == nil && store.panels[discarded.id] == nil && !panel.isVisible)
        store.flush()
        precondition(store.notesFilter == preserved && store.selectedNote == active)
        precondition(PlannerStore(directory: folder).notes.map(\.id) == [active])

        store.quickNote(seed)
        settle()
        let saved = store.panels[seed.id]!
        let text = editor(saved)!
        precondition(saved.makeFirstResponder(text))
        saved.setFrame(NSRect(x: 20, y: 55, width: 321, height: 262), display: false)
        saved.savePosition()
        text.insertText("首字", replacementRange: text.selectedRange())
        settle()
        precondition(saved.firstResponder === text && editor(saved) === text && store.panels[seed.id] === saved)
        text.insertText("没有丢", replacementRange: text.selectedRange())
        settle()
        store.flush()
        let copy = PlannerStore(directory: folder)
        let restored = copy.note(seed.id)!
        precondition(restored.pinned && restored.favorite && restored.motif == 3 && restored.frame == saved.frame)
        precondition(restored.text == "首字没有丢" && copy.notes.count == 2 && store.pinDraft == nil)
        saved.performClose(nil)
        settle()
        precondition(store.note(seed.id)?.pinned == false && store.note(seed.id)?.text == restored.text)
        print("PASS transient sticky reuses one editor, preserves style and frame, no writes for whitespace/close/Esc, resumes after hide, commits first text once")
    }

    static func saveAndClosePin(in folder: URL) throws {
        let store = PlannerStore(directory: folder)
        store.testingPanel = true
        let file = folder.appendingPathComponent("planner-v1.json")
        func submit(_ win: NSWindow, keypad: Bool = false, repeated: Bool = false) {
            let text = keypad ? "\u{03}" : "\r"
            NSApp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: keypad ? [.command, .numericPad] : .command,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber,
                context: nil, characters: text, charactersIgnoringModifiers: text,
                isARepeat: repeated, keyCode: keypad ? 76 : 36)!)
        }
        store.quickNote()
        settle()
        let empty = store.panels[store.pinDraft!.id]!
        editor(empty)!.insertText(" \t\n", replacementRange: NSRange(location: 0, length: 0))
        submit(empty)
        precondition(store.pinDraft == nil && store.panels.isEmpty && !empty.isVisible)
        precondition(!FileManager.default.fileExists(atPath: file.path))

        let other = store.newNote(PlannerNote(text: "另一条便签"))
        store.pin(other, true)
        let seed = PlannerNote(favorite: true, motif: 3)
        store.quickNote(seed)
        settle()
        let panel = store.panels[seed.id]!
        let text = editor(panel)!
        precondition(panel.firstResponder === text)
        text.setMarkedText("ming", selectedRange: NSRange(location: 4, length: 0),
                           replacementRange: NSRange(location: NSNotFound, length: 0))
        submit(panel)
        precondition(text.hasMarkedText() && text.string == "ming" && store.note(seed.id) == nil)
        text.insertText("明天", replacementRange: text.markedRange())
        text.insertNewline(nil)
        text.insertText("开会", replacementRange: text.selectedRange())
        store.schedule(seed.id, for: .now.addingTimeInterval(7200))
        submit(panel, repeated: true)
        precondition(panel.isVisible)
        let frame = panel.frame
        submit(panel)
        // Verify before the usual delayed autosave or another run-loop turn.
        let reopened = PlannerStore(directory: folder)
        let copy = reopened.note(seed.id)!
        precondition(!copy.pinned && !panel.isVisible && store.panels[seed.id] == nil)
        precondition(copy.text == "明天\n开会" && copy.favorite && copy.motif == 3 && copy.frame == frame)
        precondition(reopened.linked(seed.id)?.title == "明天" && reopened.note(other)?.pinned == true)
        let second = store.panels[other]!
        precondition(second.isVisible)
        let page = window(PlannerNotesView(store: store), 665, 565)
        defer { page.close() }
        precondition(page.makeFirstResponder(editor(page)!))
        submit(page)
        precondition(page.firstResponder !== editor(page) && page.isVisible && second.isVisible)

        // Force an atomic write error in this isolated folder, then retry.
        store.update(other) { $0.link = URL(string: "https://example.org/sample") }
        store.schedule(other, for: .now.addingTimeInterval(7200))
        second.setFrame(NSRect(origin: second.frame.origin, size: second.minSize), display: true)
        settle()
        let moved = folder.appendingPathExtension("saved")
        try FileManager.default.moveItem(at: folder, to: moved)
        let secondText = editor(second)!
        secondText.insertText("新内容", replacementRange: NSRange(location: 0, length: 0))
        submit(second, keypad: true)
        precondition(second.isVisible && store.note(other)?.pinned == true && store.storageError != nil)
        settle()
        precondition(second.minSize == CGSize(width: 265, height: 205) && secondText.visibleRect.height > 20)
        precondition(second.firstResponder === secondText && secondText.string == "新内容另一条便签")
        try FileManager.default.moveItem(at: moved, to: folder)
        submit(second, keypad: true)
        let retried = PlannerStore(directory: folder).note(other)!
        precondition(!second.isVisible && !retried.pinned && retried.text == "新内容另一条便签")
        precondition(store.storageError == nil && store.panels.isEmpty)
        print("PASS sticky ⌘Return and keypad, immediate persistence, IME and repeat guards, blank draft, unrelated windows, failed write and retry")
    }

    // Exercise the actual sticky and dashboard, including redraws *between*
    // marked updates and the autosave deadline. No system input or pasteboard.
    static func stickyTyping(in folder: URL) {
        let store = PlannerStore(directory: folder)
        store.testingPanel = true
        let seed = PlannerNote(motif: 3)
        let id = seed.id
        store.quickNote(seed)
        settle()
        let pin = store.panels[id]!
        let view = editor(pin)!
        precondition(pin.alphaValue == 0 && pin.ignoresMouseEvents && pin.firstResponder === view)
        defer { store.pin(id, false) }

        func mark(_ spelling: String) {
            view.setMarkedText(NSAttributedString(string: spelling, attributes: [.underlineStyle: 1]),
                               selectedRange: NSRange(location: spelling.utf16.count, length: 0),
                               replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        func checkMarked(_ spelling: String, after prefix: String) {
            precondition(view === editor(pin) && pin.firstResponder === view && view.hasMarkedText())
            precondition(view.string == prefix + spelling)
            precondition(view.markedRange() == NSRange(location: prefix.utf16.count, length: spelling.utf16.count))
            precondition(view.selectedRange() == NSRange(location: view.string.utf16.count, length: 0))
        }
        func commit(_ text: String) {
            view.insertText(text, replacementRange: view.hasMarkedText() ? view.markedRange() : view.selectedRange())
        }
        mark("ni")
        pin.setFrame(NSRect(x: 20, y: 55, width: 321, height: 262), display: false)
        pin.savePosition()
        settle(0.08)
        checkMarked("ni", after: "")
        precondition(store.notes.isEmpty)
        commit("你")
        mark("hao") // No run-loop turn between completing a word and starting another.
        settle(0.08)
        checkMarked("hao", after: "你")
        commit("好")
        settle(0.12)
        mark("s")
        mark("shi")
        settle(0.45)
        checkMarked("shi", after: "你好")
        precondition(PlannerStore(directory: folder).note(id)?.text == "你好")
        store.update(id) { $0.favorite.toggle(); $0.motif = 1 }
        store.schedule(id, for: .now.addingTimeInterval(7200))
        store.flush()
        let page = window(PlannerNotesView(store: store), 665, 565)
        defer { page.close() }
        checkMarked("shi", after: "你好")
        precondition(editor(page)?.string == "你好" && store.linked(id)?.title == "你好")
        commit("世")
        view.insertNewline(nil)
        mark("jie")
        settle(0.08)
        checkMarked("jie", after: "你好世\n")
        commit("界")
        for char in "abc0123456789" { commit(String(char)) }
        let typed = "你好世\n界abc0123456789"
        func saved(_ expected: String) {
            settle(0.08)
            store.flush()
            let reopened = PlannerStore(directory: folder)
            precondition(view.string == expected && editor(page)?.string == expected)
            precondition(store.note(id)?.text == expected && reopened.note(id)?.text == expected)
            precondition(reopened.linked(id)?.title == expected.components(separatedBy: "\n")[0])
        }
        saved(typed)
        print("PASS sticky consecutive IME updates across draft promotion, resize, autosave, style, reminder and newline")

        view.breakUndoCoalescing()
        commit("😊")
        saved(typed + "😊")
        view.breakUndoCoalescing()
        for (name, expected) in [("undo:", typed), ("redo:", typed + "😊")] {
            let action = NSSelectorFromString(name)
            let menuItem = NSMenuItem(title: name, action: action, keyEquivalent: "z")
            precondition(view.validateMenuItem(menuItem))
            precondition(NSApp.sendAction(action, to: view, from: menuItem))
            store.message = nil  // unrelated redraw must not resurrect an undone edit
            saved(expected)
        }
        view.selectAll(nil)
        mark("quan")
        store.update(id) { $0.favorite.toggle() }
        settle(0.08)
        checkMarked("quan", after: "")
        mark("") // Cancel replacement of a selection.
        saved(typed + "😊")
        view.selectAll(nil)
        mark("quan")
        commit("全")
        mark("abc")
        view.unmarkText()
        saved("全abc")
        print("PASS sticky undo/redo menu, cancelled replacement, unmark, mirror, linked title and disk reload")

        // Disappearing dashboard must not finalize a clear made in the sticky.
        view.selectAll(nil)
        view.deleteBackward(nil)
        settle(0.08)
        precondition(store.pendingText(id) == "")
        store.selectedNote = nil
        settle()
        precondition(store.noteAlert == nil && store.pendingText(id) == "" && store.note(id) != nil)
        mark("chong")
        store.flush()
        settle(0.08)
        checkMarked("chong", after: "")
        commit("重新写")
        store.selectedNote = id
        saved("重新写")
        let other = editor(page)!
        precondition(page.makeFirstResponder(other))
        other.setSelectedRange(NSRange(location: other.string.utf16.count, length: 0))
        other.insertText("好", replacementRange: other.selectedRange())
        other.setMarkedText("le", selectedRange: NSRange(location: 2, length: 0),
                            replacementRange: NSRange(location: NSNotFound, length: 0))
        store.flush()
        settle(0.08)
        precondition(other.hasMarkedText() && view.string == "重新写好")
        other.insertText("了", replacementRange: other.markedRange())
        saved("重新写好了")
        precondition(view.undoManager?.canUndo == false)
        print("PASS closing sibling during replacement, dashboard composition and independent undo histories")

        // A composition can outlive a window switch. Test concurrent changes
        // at the caret, after a selection, and in the selected word itself.
        func interleave(_ local: NSRange, _ remote: NSRange, _ added: String, _ expected: String) {
            view.setSelectedRange(local)
            mark("jia")
            other.insertText(added, replacementRange: remote)
            settle(0.08)
            precondition(view.hasMarkedText() && store.note(id)?.text == other.string)
            commit("甲")
            saved(expected)
        }
        let end = NSRange(location: 5, length: 0)
        interleave(end, end, "乙", "重新写好了乙甲")
        let word = NSRange(location: 2, length: 1)
        interleave(word, NSRange(location: 7, length: 0), "😊", "重新甲好了乙甲😊")
        interleave(word, word, "丙", "重新丙甲好了乙甲😊")
        print("PASS concurrent edits survive IME commit at the same caret, after the selection and across an overlap")
    }


    static func filterNavigation(in folder: URL) throws {
        let store = PlannerStore(directory: folder)
        store.hidden = true
        let outside = store.newNote(PlannerNote(text: "周末的书店"))
        let first = store.newNote(PlannerNote(text: "读书会\n借书证", favorite: true))
        let second = store.newNote(PlannerNote(text: "读书会\n书签", favorite: true))
        let page = window(PlannerNotesView(store: store), 665, 565)
        fill("读书会", in: page)
        selectScope(.favorites, in: page)
        store.selectedNote = first
        settle()
        page.contentView = nil
        page.close()
        let tab = window(PlannerNotesView(store: store), 665, 565)
        defer { tab.close() }
        let filter = NotesFilter(query: "读书会", scope: .favorites)
        precondition(store.selectedNote == first && store.notesFilter == filter)
        precondition(self.first(NSTextField.self, in: tab.contentView!)?.stringValue == filter.query)
        precondition(self.first(NSSegmentedControl.self, in: tab.contentView!)?.selectedSegment == 1)
        store.selectedNote = second
        settle()
        precondition(store.notesFilter == filter && store.previousSearch == nil)
        store.selectedNote = first
        settle()
        store.selectedNote = outside
        settle()
        precondition(!store.notesFilter.active && editor(tab)?.string == store.note(outside)?.text)
        try snapshot(tab, "jump-outside-search")
        click(tab, x: 170, y: 38)
        precondition(store.notesFilter == filter && store.selectedNote == first && store.previousSearch == nil)
        try snapshot(tab, "restored-search")
        precondition(key("n", code: 45, flags: [.command], in: tab))
        let draft = editor(tab)!
        draft.insertText("还书", replacementRange: draft.selectedRange())
        settle()
        precondition(editor(tab) === draft && tab.firstResponder === draft)
        draft.insertText("清单", replacementRange: draft.selectedRange())
        settle()
        precondition(store.note(store.selectedNote)?.text == "还书清单" && !store.notesFilter.active)
        click(tab, x: 170, y: 38)
        precondition(store.selectedNote == first && store.notesFilter == filter)
        store.flush()
        precondition(!PlannerStore(directory: folder).notesFilter.active)
        print("PASS search and favorites survive tab recreation, in-scope jump, out-of-scope jump and return to selected result, no persisted search")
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

    static func mutedReminders(in folder: URL) throws {
        let store = PlannerStore(directory: folder)
        store.testingPanel = true
        store.onShowCalendar = {}
        store.onShowNotes = {}
        let sample = store.newNote(PlannerNote(text: "借书证办理\n准备证件和照片。"))
        let calendar = Calendar.current
        let future = calendar.date(byAdding: .day, value: 3, to: Date())!
        let date = calendar.date(bySettingHour: 14, minute: 30, second: 37, of: future)!
        store.schedule(sample, for: date)
        var entry = store.linked(sample)!
        entry.offsets = []
        store.save(entry)
        store.schedule(sample, for: date)
        precondition(store.linked(sample)?.offsets.isEmpty == true)
        let notes = window(PlannerNotesView(store: store), 665, 565)
        let pin = window(PlannerPaper(store: store, id: sample, floating: true, autoFocus: false), 265, 182)
        defer { notes.close(); pin.close() }
        try snapshot(notes, "muted-note")
        try snapshot(pin, "muted-pin")
        var closed = 0
        func popup(_ height: CGFloat = 544) -> NSWindow {
            window(NoteReminderEditor(store: store, id: sample) { closed += 1 }, 310, height)
        }
        let unchanged = popup()
        try snapshot(unchanged, "muted-reminder")
        click(unchanged, x: 270, y: 518)
        unchanged.close()
        precondition(closed == 1 && store.linked(sample)?.date == date)
        precondition(store.entries.count == 1 && store.linked(sample)?.offsets.isEmpty == true)
        let edited = popup()
        fill("1545", in: edited)
        precondition(key("\r", code: 36, flags: [], in: edited))
        edited.close()
        let revised = store.linked(sample)!
        precondition(closed == 2 && revised.id == entry.id && revised.offsets.isEmpty)
        precondition(PlannerDates.time(revised.date) == "15:45")
        store.flush()
        let reload = PlannerStore(directory: folder)
        reload.testingPanel = true
        reload.checkReminders(now: revised.date.addingTimeInterval(90), resuming: true)
        precondition(reload.pending.isEmpty && reload.linked(sample)?.offsets.isEmpty == true)
        let cancelled = popup()
        click(cancelled, x: 275, y: 421)
        click(cancelled, x: 212, y: 518)
        cancelled.close()
        precondition(closed == 3 && store.linked(sample)?.offsets.isEmpty == true)
        let enabled = popup()
        click(enabled, x: 275, y: 421)
        try snapshot(enabled, "enabled-reminder")
        click(enabled, x: 270, y: 518)
        enabled.close()
        precondition(closed == 4 && store.linked(sample)?.offsets == [0] && store.entries.count == 1)
        try snapshot(notes, "enabled-note")
        store.checkReminders(now: revised.date)
        precondition(store.pending.count == 1 && store.pending.first?.event == entry.id)
        store.respond(to: store.pending, minutes: 5, now: revised.date)
        let disabled = popup()
        click(disabled, x: 275, y: 421)
        click(disabled, x: 270, y: 518)
        disabled.close()
        precondition(closed == 5 && store.linked(sample)?.offsets.isEmpty == true)
        store.flush()
        let resumed = PlannerStore(directory: folder)
        resumed.testingPanel = true
        resumed.checkReminders(now: revised.date.addingTimeInterval(301), resuming: true)
        precondition(resumed.pending.isEmpty && resumed.entries.count == 1)
        print("PASS silent linked event, unchanged seconds, edit time, reload, cancel switch, explicit enable, once-only delivery and mute during snooze")

        var daily = store.linked(sample)!
        daily.allDay = true
        daily.cycle = .weekdays
        daily.offsets = [0, 1440]
        store.save(daily)
        let multiple = popup()
        try snapshot(multiple, "all-day-rule")
        precondition(key("\r", code: 36, flags: [], in: multiple))
        multiple.close()
        let same = store.linked(sample)!
        precondition(closed == 6 && same.allDay && same.cycle == .weekdays && same.offsets == [0, 1440])
        precondition(same.date == revised.date && store.selectedDay == same.firstOccurrence())
        print("PASS linked all-day, weekday start, custom offsets and actual calendar destination")

        var single = same
        single.cycle = .once
        single.allDay = false
        single.offsets = [0]
        store.save(single)
        store.toggle(single.id, on: single.date)
        settle()
        let done = popup()
        try snapshot(notes, "finished-note")
        try snapshot(pin, "finished-pin")
        try snapshot(done, "finished-reminder")
        precondition(key("\r", code: 36, flags: [], in: done))
        done.close()
        precondition(store.linked(sample)?.isDone(single.date) == true)
        store.flush()
        let checked = PlannerStore(directory: folder)
        checked.testingPanel = true
        checked.checkReminders(now: single.date.addingTimeInterval(10))
        precondition(checked.pending.isEmpty)
        let sameDay = popup()
        fill("1615", in: sameDay)
        precondition(key("\r", code: 36, flags: [], in: sameDay))
        sameDay.close()
        precondition(store.linked(sample)?.isDone(single.date) == true)
        let moved = popup(479)
        click(moved, x: 268, y: 293) // 一周后
        try snapshot(moved, "reschedule-finished")
        precondition(key("\r", code: 36, flags: [], in: moved))
        moved.close()
        var weekly = store.linked(sample)!
        precondition(!weekly.isDone(weekly.date) && weekly.offsets == [0] && PlannerDates.time(weekly.date) == "16:15")
        print("PASS completed one-off keeps the check on same-day edits, changing the date restores the alert")

        weekly.cycle = .week
        store.save(weekly)
        let later = calendar.date(byAdding: .day, value: 21, to: weekly.date)!
        store.selectedDay = later
        var jumps = 0
        store.onShowCalendar = { jumps += 1 }
        let jump = popup(559)
        click(jump, x: 258, y: 20)
        jump.close()
        precondition(jumps == 1 && store.selectedDay == later)
        let series = popup(559)
        fill("1730", in: series)
        precondition(key("\r", code: 36, flags: [], in: series))
        series.close()
        let changed = store.linked(sample)!
        precondition(calendar.isDate(changed.date, inSameDayAs: weekly.date))
        precondition(calendar.isDate(store.selectedDay, inSameDayAs: later))
        precondition(PlannerDates.time(store.selectedDay) == "17:30" && changed.occurrence(on: later) == store.selectedDay)
        try snapshot(notes, "later-occurrence")
        print("PASS jump and time-only edit from a later weekly occurrence keep the selected day and series start")

        for invalid in ["", "https://", "https:///path", "https://.", "https://%00", "http://?name", "codex://", "file://", "javascript:alert(0)"] {
            precondition(PlannerLink.url(invalid) == nil, "Unexpected URL accepted: \(invalid)")
        }
        for valid in [" https://example.org/新书清单 ", "http://localhost:8080", "codex://threads/demo", "file:///tmp/书店 清单.pdf"] {
            precondition(PlannerLink.url(valid) != nil, "Unexpected URL rejected: \(valid)")
        }
        print("PASS shared links reject incomplete URLs and preserve local files, international paths and Codex conversations")
    }

    static func clearAndUndo(in folder: URL) throws {
        let suite = "local.darling.delete-test." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let store = PlannerStore(directory: folder, preferences: prefs)
        store.testingPanel = true
        let text = "明信片展览\n带上相机"
        let id = store.newNote(PlannerNote(text: text))
        store.schedule(id, for: Date().addingTimeInterval(7200))
        let original = store.linked(id)!
        store.flush()
        let win = window(PlannerNotesView(store: store), 665, 565, style: [.titled, .closable])
        defer { win.close() }

        func clear() {
            let view = editor(win)!
            precondition(win.makeFirstResponder(view))
            settle()
            view.selectAll(nil)
            view.deleteBackward(nil)
            settle(0.45)
            precondition(view.string.isEmpty && store.noteAlert == nil)
        }
        func escape() {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber,
                context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                isARepeat: false, keyCode: 53)!
            NSApp.sendEvent(event)
            settle()
        }
        func answer(delete: Bool) throws {
            let alert = store.noteAlert!
            precondition(alert.window.alphaValue == 0 && alert.window.ignoresMouseEvents)
            precondition(win.attachedSheet === alert.window && alert.showsSuppressionButton)
            try snapshot(alert.window, delete ? "delete-confirm" : "clear-confirm")
            alert.suppressionButton!.performClick(nil)
            alert.buttons[delete ? 1 : 0].performClick(nil)
            settle(0.5)
            precondition(win.attachedSheet == nil)
        }
        clear()
        precondition(PlannerStore(directory: folder, preferences: prefs).note(id)?.text == text)
        precondition(store.linked(id) == original)
        editor(win)!.insertText("新标题", replacementRange: NSRange(location: 0, length: 0))
        settle()
        precondition(store.linked(id)?.title == "新标题" && store.noteAlert == nil)
        let view = editor(win)!
        precondition(win.makeFirstResponder(view))
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        for _ in 0..<3 {
            view.deleteBackward(nil)
            settle(0.08)
        }
        precondition(view.string.isEmpty && store.linked(id)?.title == "新标题")
        store.flush()
        precondition(PlannerStore(directory: folder, preferences: prefs).note(id)?.text == "新标题")
        escape()
        precondition(store.noteAlert?.informativeText.contains("「新标题」") == true)
        try answer(delete: false)
        precondition(store.askBeforeDeletingNotes && editor(win)?.string == "新标题")
        let saved = store.linked(id)
        store.requestNoteDeletion(id, in: win)
        settle()
        try answer(delete: true)
        let copy = PlannerStore(directory: folder, preferences: prefs)
        precondition(!copy.askBeforeDeletingNotes && copy.note(id) == nil && copy.linked(id) == nil)
        precondition(key("z", code: 6, flags: [.option,.command], in: win))
        precondition(store.linked(id) == saved && store.note(id)?.text == "新标题")
        clear()
        escape()
        precondition(store.noteAlert == nil && store.note(id) == nil)
        store.undoNoteRemoval()
        precondition(PlannerStore(directory: folder, preferences: prefs).linked(id) == saved)
        store.askBeforeDeletingNotes = true
        precondition(PlannerStore(directory: folder, preferences: prefs).askBeforeDeletingNotes)
        print("PASS pending clear, replacement, Escape, cancel, opt-out, re-enable and undo with linked calendar entry")

        final class CloseGate: NSObject, NSWindowDelegate {
            let store: PlannerStore
            init(_ store: PlannerStore) { self.store = store }
            func windowShouldClose(_ sender: NSWindow) -> Bool { !store.requestClearOnClose(sender) }
        }
        let gate = CloseGate(store)
        win.delegate = gate
        defer { withExtendedLifetime(gate) { win.delegate = nil } }
        settle()
        clear()
        win.performClose(nil)
        settle()
        try answer(delete: false)
        precondition(win.isVisible && editor(win)?.string == "新标题")
        clear()
        win.performClose(nil)
        settle()
        try answer(delete: true)
        precondition(!win.isVisible && store.note(id) == nil && store.linked(id) == nil)
        print("PASS cancel keeps the main window and text, confirmation finishes closing the window")
    }

    static func main() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("02-Notes-" + UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        try spellCheck(in: root.appendingPathComponent("spelling"))
        try reminderChoices(in: root.appendingPathComponent("choices"))
        try saveAndClosePin(in: root.appendingPathComponent("save-and-close"))
        stickyTyping(in: root.appendingPathComponent("typing"))
        try clearAndUndo(in: root.appendingPathComponent("clear-and-undo"))
        try temporaryPin(in: root.appendingPathComponent("temporary-pin"))
        try draftsAndTitles(in: root.appendingPathComponent("drafts"))
        try filterNavigation(in: root.appendingPathComponent("filters"))
        try mutedReminders(in: root.appendingPathComponent("muted"))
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
        let popup = window(NoteReminderEditor(store: store, id: sample) { saved = true }, 310, 544)
        try snapshot(popup, "reminder")
        click(popup, x: 96, y: 295)  // 明天
        fill("1415", in: popup)
        click(popup, x: 125, y: 344)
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
        precondition(store.notes.count == initialCount && searchField.stringValue == "不存在的标题")
        precondition(notes.firstResponder === editor(notes))
        precondition(key("n", code: 45, flags: [.command], in: notes))
        precondition(store.notes.count == initialCount && store.selectedNote == nil)
        precondition(editor(notes)?.string.isEmpty == true)
        precondition(key("f", code: 3, flags: [.command], in: notes))
        precondition(notes.firstResponder === searchField.currentEditor())
        // The header action should work even with keyboard focus in the search field.
        store.testingPanel = true
        store.hidden = false
        click(notes, x: 475, y: 38)  // 新建便签
        let new = store.pinDraft!.id
        let temporary = store.panels[new]!
        try snapshot(temporary, "new")
        precondition(store.notes.count == initialCount && store.selectedNote == nil && store.note(new) == nil)
        precondition(searchField.stringValue == "不存在的标题")
        let noteEditor = editor(temporary)!
        precondition(temporary.makeFirstResponder(noteEditor))
        settle()
        // Simulate the NSTextInputClient composition and final commit, without changing system input sources.
        let marked = NSAttributedString(string: "tiandian", attributes: [.underlineStyle: 1])
        noteEditor.setMarkedText(marked, selectedRange: NSRange(location: 8, length: 0),
                                 replacementRange: NSRange(location: NSNotFound, length: 0))
        settle()
        precondition(noteEditor.hasMarkedText() && store.notes.count == initialCount && store.note(new) == nil)
        noteEditor.insertText("甜点", replacementRange: noteEditor.markedRange())
        settle()
        precondition(!noteEditor.hasMarkedText() && store.note(new)?.text == "甜点")
        precondition(store.note(new)?.pinned == true && store.selectedNote == new && editor(notes)?.string == "甜点")
        precondition(store.pinDraft == nil && temporary.firstResponder === noteEditor && editor(temporary) === noteEditor)
        precondition(first(NSScrollView.self, in: notes.contentView!)!.contentView.bounds.minY > 0)
        store.pin(new, false)
        store.hidden = true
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
