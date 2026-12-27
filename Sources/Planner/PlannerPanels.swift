import AppKit
import SwiftUI

/// Rebuild the optional binding as the draft changes, keeping the editor's
/// identity (and any marked text) when a first input promotes it to a note.
@MainActor private struct PinnedPaper: View {
    @ObservedObject var store: PlannerStore
    let id: UUID
    let focus: Bool
    var body: some View {
        PlannerPaper(store: store, id: id, floating: true, autoFocus: focus,
                     draft: store.pinDraft?.id == id ? Binding($store.pinDraft) : nil)
    }
}

@MainActor
final class PlannerPinPanel: NSPanel, NSWindowDelegate {
    private static let minimumSize = NSSize(width: 265, height: 205)
    private weak var store: PlannerStore?
    private let noteID: UUID
    private var previousApp: NSRunningApplication?

    /// Keep the whole title bar accessible on the screen with the largest
    /// visible overlap. Display changes can leave a saved frame off screen.
    static func fit(_ proposed: CGRect, visible: [CGRect], fallback: CGRect) -> CGRect {
        func overlap(_ box: CGRect) -> CGFloat {
            let intersection = box.intersection(proposed)
            return intersection.isNull ? 0 : intersection.width * intersection.height
        }
        let match = visible.max { overlap($0) < overlap($1) }
        let area = match.flatMap { overlap($0) > 0 ? $0 : nil } ?? fallback
        let width = min(area.width, max(minimumSize.width, proposed.width))
        let height = min(area.height, max(minimumSize.height, proposed.height))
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
        minSize = Self.minimumSize
        collectionBehavior = [.canJoinAllSpaces]
        let host = NSHostingView(rootView: PinnedPaper(store: store, id: item.id, focus: focus))
        host.sizingOptions = []
        // A root NSHostingView resets the panel's content minimum to zero
        // on layout. Keep AppKit's content view in charge of live resizing.
        let container = contentView!
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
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

    func beginWriting() {
        // Double-clicking the nonactivating pet can interrupt another app.
        // Remember it only for this uninterrupted writing session.
        if !NSApp.isActive, let app = NSWorkspace.shared.frontmostApplication,
           app != .current { previousApp = app }
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    func saveAndClose() {
        guard let store, !store.requestClearIfNeeded(noteID),
              store.saveClosedPin(noteID, frame: frame) else { return }
        let target = isKeyWindow ? previousApp : nil
        store.pin(noteID, false)
        if let target, NSApp.isActive, !target.isTerminated, !target.isHidden {
            NSApp.yieldActivation(to: target)
            target.activate(from: .current, options: [])
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        store?.pin(noteID, false)
        return false
    }
    func windowDidMove(_ notification: Notification) { savePosition() }
    func windowDidEndLiveResize(_ notification: Notification) { savePosition() }
    func windowDidResignKey(_ notification: Notification) {
        previousApp = nil
        store?.flush()
    }
    func savePosition() {
        guard let store else { return }
        if store.pinDraft?.id == noteID {
            if store.pinDraft?.frame != frame { store.pinDraft?.frame = frame }
        } else {
            store.update(noteID) { $0.frame = frame }
        }
    }
}

@MainActor
extension PlannerStore {
    func pin(_ id: UUID, _ show: Bool) {
        if !show {
            if requestClearIfNeeded(id) { return }
            if let panel = panels.removeValue(forKey: id) {
                panel.savePosition()
                panel.delegate = nil
                panel.close()
                panel.contentView = nil
            }
            if pinDraft?.id == id { pinDraft = nil; return }
        }
        update(id) { $0.pinned = show }
        if show { showPin(id, focus: true) }
    }
    func showPin(_ id: UUID, focus: Bool) {
        guard let item = note(id) ?? pinDraft, item.id == id, item.pinned, !hidden else { return }
        let window = panels[id] ?? PlannerPinPanel(store: self, item: item, focus: focus)
        panels[id] = window
        if testingPanel {
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.orderBack(nil)
        } else if focus {
            window.beginWriting()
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
            if let pinDraft { showPin(pinDraft.id, focus: false) }
            checkReminders(resuming: true)
        }
    }

    func renderReminders(announce: Bool = false) {
        guard !pending.isEmpty else {
            reminder?.orderOut(nil)
            reminder?.contentView = nil
            reminder?.close()
            reminder = nil
            return
        }
        guard mayPresent, let screen = reminder?.screen ?? NSScreen.main else { return }
        let rect = screen.visibleFrame
        let single = pending.count == 1
        let width = min(single ? 388.0 : 416.0, rect.width - 24)
        let title = event(pending[0].event)?.title ?? ""
        let wraps = (title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 18, weight: .semibold)]).width > width - 32
        let height = min(single ? (wraps ? 182.0 : 164.0) : 76 + 136 * CGFloat(min(3, pending.count)), rect.height - 24)
        let old = reminder?.frame
        let right = min(rect.maxX, max(rect.minX + width, old?.maxX ?? rect.maxX - 18))
        let top = min(rect.maxY, max(rect.minY + height, old?.maxY ?? rect.maxY - 18))
        let frame = NSRect(x: right - width, y: top - height, width: width, height: height)
        let panel = reminder ?? NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered, defer: false)
        if reminder == nil {
            panel.isReleasedWhenClosed = false
            panel.level = .normal
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.isMovableByWindowBackground = true
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.moveToActiveSpace]
            if testingPanel { panel.alphaValue = 0; panel.ignoresMouseEvents = true }
            reminder = panel
        }
        let view = PlannerToast(store: self, cards: pending, today: reminderDay)
        if let host = panel.contentView as? NSHostingView<PlannerToast> {
            host.rootView = view
        } else {
            let host = NSHostingView(rootView: view)
            host.sizingOptions = []
            panel.contentView = host
        }
        panel.setFrame(frame, display: true)
        if announce || !panel.isVisible { panel.orderFrontRegardless() }
    }
}

@MainActor private struct PlannerToast: View {
    let store: PlannerStore
    let cards: [PlannerNotice]
    let today: Date
    @Environment(\.colorScheme) private var scheme
    private var accent: Color {
        scheme == .dark ? Color(red: 1, green: 0.58, blue: 0.64) : Color(red: 0.70, green: 0.15, blue: 0.25)
    }
    private var single: Bool { cards.count == 1 }
    private var missed: Int { cards.filter(\.missed).count }
    private var heading: String {
        if single {
            if missed > 0 { return "错过的提醒" }
            return store.isRestored(cards[0]) ? "待确认的提醒" : "日历提醒"
        }
        return missed == cards.count ? "错过的提醒" : "提醒汇总"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Label(heading, systemImage: missed > 0 ? "bell.badge.fill" : "bell.fill")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(accent)
                if single {
                    Spacer()
                    links(cards[0])
                } else {
                    Text("\(cards.count) 项").font(.callout.weight(.medium))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(PlannerTheme.red.opacity(0.10), in: Capsule())
                    Spacer()
                    Button("全部知道了") { store.respond(to: cards) }
                        .buttonStyle(.link).accessibilityIdentifier("alert.all")
                }
            }.frame(height: 24).padding(.horizontal, 16).padding(.top, 12)
            if single {
                row(cards[0]).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 14)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(cards) { card in
                            row(card).padding(.vertical, 9).padding(.horizontal, 12)
                                .frame(height: 130)
                                .background(.background.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }.padding(.horizontal, 10).padding(.vertical, 2)
                }.padding(.top, 8)
                Text("按提醒时间从近到远排列，确认不会将日程标为完成。")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).frame(height: 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(PlannerTheme.red.opacity(0.14)))
        .tint(PlannerTheme.red)
        .environment(\.locale, Locale(identifier: "zh_CN"))
    }

    @ViewBuilder private func links(_ card: PlannerNotice) -> some View {
        if let item = store.event(card.event) {
            HStack(spacing: 10) {
                if let id = item.noteID, let jump = store.onShowNotes {
                    Button("备忘") { store.selectedNote = id; store.respond(to: [card]); jump() }
                }
                if let link = item.link {
                    Button("资料") { store.openLink(link); store.respond(to: [card]) }
                }
                if store.onShowCalendar != nil {
                    Button("日历") { store.openCalendar(card) }.accessibilityIdentifier("alert.calendar")
                }
            }.buttonStyle(.link).font(.callout.weight(.medium))
        }
    }
    private func detail(_ card: PlannerNotice) -> String {
        if card.missed {
            let fire = ReminderTiming(card.trigger, at: today, allDay: false)
            return "原提醒 " + (fire.day.isEmpty ? fire.date : fire.day) + " " + fire.time
        }
        if store.isRestored(card) { return "上次未确认" }
        return card.offset.map { PlannerDates.offsetLabel($0) } ?? "稍后提醒"
    }
    @ViewBuilder private func row(_ card: PlannerNotice) -> some View {
        if let item = store.event(card.event) {
            let when = card.timing(at: today, allDay: item.allDay)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if !when.day.isEmpty {
                        Text(when.day).font(.system(size: 14, weight: .bold)).foregroundStyle(accent)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                    }
                    Text(when.time).font(.system(size: 16, weight: .semibold).monospacedDigit())
                    Text(when.date).font(.callout).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if !single { links(card) }
                }.lineLimit(1).minimumScaleFactor(0.85)
                Text(item.title).font(.system(size: single ? 18 : 15, weight: .semibold))
                    .lineLimit(2).help(item.title).fixedSize(horizontal: false, vertical: true)
                Text(detail(card)).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    ForEach([5,10], id: \.self) { n in
                        Button("\(n) 分钟后") { store.respond(to: [card], minutes: n) }
                            .accessibilityIdentifier("alert.delay.\(n)")
                    }
                    Spacer()
                    Button { store.respond(to: [card]) } label: {
                        Text("知道了").fontWeight(.semibold).foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 4)
                            .background(PlannerTheme.red, in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("alert.ok")
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
