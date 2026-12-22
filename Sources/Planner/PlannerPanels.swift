import AppKit
import SwiftUI

@MainActor
final class PlannerPinPanel: NSPanel, NSWindowDelegate {
    private weak var store: PlannerStore?
    private let noteID: UUID

    /// Keep the whole title bar accessible on the screen with the largest
    /// visible overlap. Display changes can leave a saved frame off screen.
    static func fit(_ proposed: CGRect, visible: [CGRect], fallback: CGRect) -> CGRect {
        func overlap(_ box: CGRect) -> CGFloat {
            let intersection = box.intersection(proposed)
            return intersection.isNull ? 0 : intersection.width * intersection.height
        }
        let match = visible.max { overlap($0) < overlap($1) }
        let area = match.flatMap { overlap($0) > 0 ? $0 : nil } ?? fallback
        let width = min(area.width, max(265, proposed.width))
        let height = min(area.height, max(205, proposed.height))
        let x = min(area.maxX - width, max(area.minX, proposed.minX))
        let y = min(area.maxY - height, max(area.minY, proposed.minY))
        return CGRect(x: x, y: y, width: width, height: height)
    }

    init(store: PlannerStore, item: PlannerNote, focus: Bool) {
        self.store = store
        self.noteID = item.id
        let mouse = NSEvent.mouseLocation
        let reference = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        let area = reference?.visibleFrame ?? CGRect(x: 0, y: 0, width: 980, height: 730)
        let shift = CGFloat(store.panels.count % 6) * 22
        let placement = CGRect(x: mouse.x - 145 + shift, y: mouse.y - 110 - shift, width: 316, height: 260)
        super.init(contentRect: placement, styleMask: [.titled, .resizable, .closable, .utilityWindow], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        // A pinned note stays open on the desktop, without covering other apps.
        isFloatingPanel = false
        level = .normal
        title = "桌面便签"
        titlebarAppearsTransparent = true
        titleVisibility = .visible
        isMovableByWindowBackground = false
        minSize = NSSize(width: 265, height: 205)
        collectionBehavior = [.canJoinAllSpaces]
        let host = NSHostingView(rootView: PlannerPaper(store: store, id: item.id, floating: true, autoFocus: focus))
        host.sizingOptions = []
        contentView = host
        let screens = NSScreen.screens.map(\.visibleFrame)
        let desired: CGRect
        if let saved = item.frame, !saved.isInfinite, screens.contains(where: { $0.intersects(saved) }) {
            desired = Self.fit(saved, visible: screens, fallback: area)
        } else {
            // A fresh note should follow the pointer even if it straddles two screens.
            desired = Self.fit(placement, visible: [area], fallback: area)
        }
        setFrame(desired, display: false)
        delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(recoverFrame),
                    name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }
    @objc private func recoverFrame() {
        guard let screen = NSScreen.main else { return }
        let visible = NSScreen.screens.map(\.visibleFrame)
        let result = Self.fit(frame, visible: visible, fallback: screen.visibleFrame)
        if result != frame {
            setFrame(result, display: true)
            savePosition()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        store?.pin(noteID, false)
        return false
    }
    func windowDidMove(_ notification: Notification) { savePosition() }
    func windowDidEndLiveResize(_ notification: Notification) { savePosition() }
    func windowDidResignKey(_ notification: Notification) { store?.flush() }
    func savePosition() { store?.update(noteID) { $0.frame = frame } }
}

@MainActor
extension PlannerStore {
    func pin(_ id: UUID, _ show: Bool) {
        if !show {
            if let panel = panels.removeValue(forKey: id) {
                panel.savePosition()
                panel.delegate = nil
                panel.close()
                panel.contentView = nil
            }
        }
        update(id) { $0.pinned = show }
        if show { showPin(id, focus: true) }
    }
    func showPin(_ id: UUID, focus: Bool) {
        guard let item = note(id), item.pinned, !hidden else { return }
        let window = panels[id] ?? PlannerPinPanel(store: self, item: item, focus: focus)
        panels[id] = window
        if focus {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        } else { window.orderFront(nil) }
        window.savePosition()
    }
    func setPresentationHidden(_ value: Bool) {
        hidden = value
        if value {
            panels.values.forEach { $0.orderOut(nil) }
            reminder?.orderOut(nil)
        } else {
            for item in notes where item.pinned { showPin(item.id, focus: false) }
            reminder?.orderFrontRegardless()
            checkReminders()
        }
    }

    func discardReminder(_ id: UUID) {
        let active = pending.first == id
        pending.removeAll { $0 == id }
        if active {
            reminder?.close()
            reminder?.contentView = nil
            reminder = nil
            showNextReminder()
        }
    }

    func snooze(_ id: UUID, minutes: Int) {
        if var current = event(id) {
            current.deferred = Date().addingTimeInterval(Double(minutes * 60))
            save(current)
        }
        discardReminder(id)
    }

    func showNextReminder() {
        guard !hidden, reminder == nil, let id = pending.first, let event = event(id), let screen = NSScreen.main else { return }
        let rect = screen.visibleFrame
        let frame = NSRect(x: rect.maxX - 370, y: rect.maxY - 164, width: 352, height: 146)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        // Announce once without keeping an unanswered reminder above the user's work.
        panel.level = .normal
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: PlannerToast(store: self, item: event))
        panel.setFrame(frame, display: false)
        reminder = panel
        panel.orderFrontRegardless()
    }
}

@MainActor private struct PlannerToast: View {
    @ObservedObject var store: PlannerStore
    let item: PlannerEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("日历提醒", systemImage: "bell.fill").foregroundStyle(PlannerTheme.red).fontWeight(.semibold)
                Spacer()
                if let jump = store.onShowCalendar {
                    Button("日历") {
                        store.selectedDay = item.cycle == .once ? item.date : .now
                        store.discardReminder(item.id)
                        jump()
                    }.buttonStyle(.link)
                }
                if let id = item.noteID, let jump = store.onShowNotes {
                    Button("备忘") { store.selectedNote = id; store.discardReminder(item.id); jump() }.buttonStyle(.link)
                }
                if let link = item.link {
                    Button("资料") { store.openLink(link); store.discardReminder(item.id) }.buttonStyle(.link)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                if item.allDay { Text("全天").font(.callout).foregroundStyle(.secondary) }
                else { Text(item.date, style: .time).font(.callout.monospacedDigit()).foregroundStyle(.secondary) }
                Text(store.event(item.id)?.title ?? item.title).font(.title3.weight(.medium)).lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            HStack {
                Button("5 分钟后") { store.snooze(item.id, minutes: 5) }
                Button("10 分钟后") { store.snooze(item.id, minutes: 10) }
                Spacer()
                Button("知道了") { store.discardReminder(item.id) }.buttonStyle(.borderedProminent).tint(PlannerTheme.red)
            }
        }.padding(16).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
