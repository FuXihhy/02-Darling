import AppKit

extension NoteFlow {
    static func spellCheck(in folder: URL) throws {
        let suite = "local.darling.test.spell." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let store = PlannerStore(directory: folder, preferences: prefs)
        store.testingPanel = true
        let sample = "This is a mispeling in our note."
        let id = store.newNote(PlannerNote(text: sample))
        let page = window(PlannerNotesView(store: store), 665, 565)
        store.pin(id, true)
        settle()
        let pin = store.panels[id]!
        defer { store.pin(id, false); page.close() }
        let a = editor(page)!, b = editor(pin)!
        let editors = [a, b]
        precondition(!store.notesSpellCheck && editors.allSatisfy { !$0.isContinuousSpellCheckingEnabled })
        let range = (sample as NSString).range(of: "mispeling")
        let location = range.location + 1
        func underlined(_ view: NSTextView) -> Bool {
            let value = view.layoutManager?.temporaryAttribute(.spellingState, atCharacterIndex: location,
                                                                effectiveRange: nil) as? NSNumber
            return (value?.intValue ?? 0) & 1 != 0
        }
        store.notesSpellCheck = true
        settle()
        precondition(editors.allSatisfy { $0.isContinuousSpellCheckingEnabled && !$0.isAutomaticSpellingCorrectionEnabled })
        precondition(PlannerStore(directory: folder, preferences: prefs).notesSpellCheck)
        let spell = NSSpellChecker.shared.checkSpelling(of: sample, startingAt: range.location)
        if NSLocationInRange(location, spell) {
            let deadline = Date(timeIntervalSinceNow: 3)
            while Date() < deadline && !editors.allSatisfy(underlined) { settle(0.05) }
            precondition(editors.allSatisfy(underlined), "Native spell-check marker did not appear in both editors")
            try snapshot(pin, "spelling-on")
            print("PASS macOS spell checker highlighted a misspelled word in both open editors")
        } else {
            // The user's language and learned words may not flag our test word.
            for view in editors { view.setSpellingState(1, range: range) }
            print("SKIP dictionary did not flag the test word, using synthetic markers for the clearing check")
        }
        b.toggleContinuousSpellChecking(nil)
        settle()
        precondition(!store.notesSpellCheck && !PlannerStore(directory: folder, preferences: prefs).notesSpellCheck)
        precondition(editors.allSatisfy { !$0.isContinuousSpellCheckingEnabled && !underlined($0) && $0.string == sample })
        try snapshot(pin, "spelling-off")

        precondition(pin.makeFirstResponder(b))
        b.setSelectedRange(NSRange(location: sample.utf16.count, length: 0))
        b.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: b.selectedRange())
        let pending = b.markedRange()
        for active in [true, false, true] {
            store.notesSpellCheck = active
            settle()
            precondition(editor(pin) === b && pin.firstResponder === b && b.hasMarkedText() && b.markedRange() == pending)
            precondition(b.string == sample + "ni" && store.note(id)?.text == sample && a.string == sample)
        }
        b.insertText("你", replacementRange: b.markedRange())
        b.breakUndoCoalescing()
        settle()
        precondition(a.string == sample + "你" && store.note(id)?.text == a.string)
        let selection = b.selectedRange()
        store.notesSpellCheck = false
        settle()
        precondition(b.selectedRange() == selection && b.undoManager?.canUndo == true)
        b.undoManager?.undo()
        settle()
        precondition(a.string == sample && b.string == sample && store.note(id)?.text == sample)
        print("PASS spelling opt-in, persistence, context menu toggle, marker removal, IME selection and undo")
    }
}
