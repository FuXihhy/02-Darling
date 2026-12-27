import AppKit
import SwiftUI

// A sticky and the dashboard can be editing the same note. Focus, undo and
// marked text belong to a particular editor, never to the shared record.
@MainActor final class PaperWindow: ObservableObject {
    weak var anchor: NSView?
    weak var editor: NSTextView?
    var window: NSWindow? { anchor?.window }

    func focusEditor() {
        guard let editor, editor.isEditable else { return }
        editor.window?.makeFirstResponder(editor)
    }

    func endEditing() {
        guard let editor, let window = editor.window, window.firstResponder === editor else { return }
        window.makeFirstResponder(nil)
    }
}

struct NoteTextEditor: NSViewRepresentable {
    let text: Binding<String>
    let paper: PaperWindow
    let fontSize: CGFloat
    let writing: Binding<Bool>
    let spellCheck: Binding<Bool>
    @Environment(\.isEnabled) private var enabled

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let editor = Editor(frame: NSRect(origin: .zero, size: scroll.contentSize))
        editor.isRichText = false
        editor.importsGraphics = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isGrammarCheckingEnabled = false
        editor.allowsUndo = true
        editor.observeHistory()
        editor.drawsBackground = false
        editor.font = .systemFont(ofSize: fontSize)
        editor.textColor = .textColor
        editor.insertionPointColor = .textColor
        editor.setAccessibilityLabel("备忘内容")
        editor.isHorizontallyResizable = false
        editor.isVerticallyResizable = true
        editor.autoresizingMask = .width
        editor.minSize = .zero
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.textContainer?.containerSize = editor.maxSize
        editor.textContainer?.widthTracksTextView = true
        scroll.documentView = editor
        paper.editor = editor
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let editor = scroll.documentView as? Editor else { return }
        if editor.isEditable != enabled { editor.isEditable = enabled }
        editor.writing = writing
        editor.model = text
        editor.refresh()
        editor.spellCheck = spellCheck
        if editor.isContinuousSpellCheckingEnabled != spellCheck.wrappedValue {
            // AppKit draws and clears temporary spelling attributes without
            // replacing the text storage or breaking the input method's range.
            editor.isContinuousSpellCheckingEnabled = spellCheck.wrappedValue
        }
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: ()) {
        guard let editor = scroll.documentView as? Editor else { return }
        editor.writing = nil
        editor.model = nil
        editor.spellCheck = nil
    }

    private final class Editor: NSTextView {
        var writing: Binding<Bool>?
        var model: Binding<String>?
        var spellCheck: Binding<Bool>?
        private var composition: Composition?
        private let history = UndoManager()
        override var undoManager: UndoManager? { history }

        // The native text context menu and Settings control the same preference.
        override func toggleContinuousSpellChecking(_ sender: Any?) {
            spellCheck?.wrappedValue.toggle()
        }

        // The Edit menu would otherwise ask the window for its shared history.
        @objc func undo(_ sender: Any?) {
            if isEditable && !hasMarkedText() { history.undo() }
        }
        @objc func redo(_ sender: Any?) {
            if isEditable && !hasMarkedText() { history.redo() }
        }
        override func validateMenuItem(_ item: NSMenuItem) -> Bool {
            switch item.action {
            case #selector(undo(_:)): return isEditable && !hasMarkedText() && history.canUndo
            case #selector(redo(_:)): return isEditable && !hasMarkedText() && history.canRedo
            case #selector(toggleAutomaticSpellingCorrection(_:)): return false
            default: return super.validateMenuItem(item)
            }
        }

        // AppKit can replace text storage during undo without calling
        // didChangeText. Sync once the entire group has finished.
        func observeHistory() {
            for event in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(self, selector: #selector(historyChanged(_:)),
                                                       name: event, object: history)
            }
        }
        @objc private func historyChanged(_ event: Notification) { commitText() }

        // Never replace an input method's provisional range. Read the live
        // binding so a redraw queued by an earlier key cannot replay its text.
        func refresh() {
            guard !hasMarkedText(), let value = model?.wrappedValue, value != string else { return }
            let selection = selectedRange()
            // An edit in the other window invalidates this view's undo ranges.
            breakUndoCoalescing()
            history.removeAllActions()
            string = value
            let count = value.utf16.count
            let start = min(selection.location, count)
            setSelectedRange(NSRange(location: start, length: min(selection.length, count - start)))
        }

        override func didChangeText() {
            super.didChangeText()
            if !history.isUndoing && !history.isRedoing { commitText() }
        }

        // Keep the original selection, not the changing length of the pinyin.
        // If the other window really edited the body meanwhile, anchor the
        // replacement to the unchanged side. An overlapping edit must survive.
        private struct Composition {
            let original: String
            let range: NSRange

            func destination(in current: String) -> NSRange {
                let end = current.utf16.count
                guard let selection = Range(range, in: original) else {
                    return NSRange(location: end, length: 0)
                }
                let tail = original[selection.lowerBound...].utf16
                if current.utf16.suffix(tail.count).elementsEqual(tail) {
                    return NSRange(location: end - tail.count, length: range.length)
                }
                if current.utf16.starts(with: original[..<selection.upperBound].utf16) { return range }
                let suffix = zip(original[selection.upperBound...].reversed(), current.reversed())
                    .prefix { $0 == $1 }.count
                let insertion = current.index(current.endIndex, offsetBy: -suffix)
                return NSRange(insertion..<insertion, in: current)
            }
        }

        override func setMarkedText(_ text: Any, selectedRange: NSRange, replacementRange: NSRange) {
            if !hasMarkedText() {
                let range = replacementRange.location == NSNotFound ? self.selectedRange() : replacementRange
                composition = Composition(original: string, range: range)
            }
            super.setMarkedText(text, selectedRange: selectedRange, replacementRange: replacementRange)
            if !hasMarkedText() {
                // Cancelling composition over a selection can leave a gap in
                // the view. Wait for any matching insertText in this event.
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.hasMarkedText() else { return }
                    self.composition = nil
                    self.refresh()
                }
            }
        }

        override func insertText(_ text: Any, replacementRange: NSRange) {
            guard let composition, let current = model?.wrappedValue, current != composition.original else {
                super.insertText(text, replacementRange: replacementRange)
                return
            }
            self.composition = nil
            if hasMarkedText() {
                super.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: markedRange())
            }
            refresh()
            let destination = composition.destination(in: current)
            setSelectedRange(destination)
            super.insertText(text, replacementRange: destination)
        }

        private func commitText() {
            guard !hasMarkedText() else { return }
            composition = nil
            guard let model, model.wrappedValue != string else { return }
            model.wrappedValue = string
        }

        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            writing?.wrappedValue = true
            return true
        }

        override func resignFirstResponder() -> Bool {
            guard super.resignFirstResponder() else { return false }
            writing?.wrappedValue = false
            return true
        }
    }
}
