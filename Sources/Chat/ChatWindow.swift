import AppKit
import SwiftUI

extension DarlingApp {
    func openConversation() {
        let chat = companion.chat
        guard chat.enabled, !pet.presenting else {return}
        closeOverlay()
        let w:NSWindow
        if let conversation {
            w = conversation
        } else {
            w = NSWindow(contentRect:NSRect(x:0,y:0,width:378,height:422),
                         styleMask:[.titled,.closable,.resizable,.miniaturizable],
                         backing:.buffered,defer:false)
            w.title = "和 02 聊天"
            w.isReleasedWhenClosed = false
            w.level = .normal
            w.delegate = self
            w.isRestorable = false
            w.isExcludedFromWindowsMenu = true
            let view = NSHostingView(rootView:ChatView(chat:chat))
            view.sizingOptions = []
            w.contentView = view
            w.contentMinSize = NSSize(width:338,height:396)
            w.setContentSize(NSSize(width:378,height:422))
            if let area = (panel.screen ?? NSScreen.main)?.visibleFrame {
                let anchor = panel.frame
                let left = anchor.minX - w.frame.width - 12
                let right = anchor.maxX + 12
                let y = min(area.maxY-w.frame.height,max(area.minY,anchor.midY-w.frame.height/2))
                let candidates = [left,right].map { x in
                    CGRect(x:min(max(x,area.minX),area.maxX-w.frame.width),y:y,width:w.frame.width,height:w.frame.height)
                }
                let obstacles = jobs.overlayFrames + [anchor]
                func overlap(_ rect:CGRect) -> CGFloat {
                    obstacles.reduce(0) { n, frame in
                        let clipped = frame.intersection(rect)
                        return n + clipped.width * clipped.height
                    }
                }
                if let best = candidates.min(by:{overlap($0)<overlap($1)}) { w.setFrameOrigin(best.origin) }
            } else { w.center() }
            conversation = w
        }
        if pet.visible && !trip.active && !pet.playlist && pet.now != .lifted && pet.pace != .still &&
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {pet.play(.tilt)}
        #if QA
        if isolated {
            w.alphaValue = 0
            w.ignoresMouseEvents = true
            w.setFrameOrigin(.init(x:-6000,y:-6000))
            w.orderBack(nil)
            return
        }
        #endif
        if w.isMiniaturized {w.deminiaturize(nil)}
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak w] in
            func editor(_ view:NSView) -> NSTextView? {
                if let field = view as? NSTextView, field.isEditable {return field}
                return view.subviews.lazy.compactMap(editor).first
            }
            if let w, w.isKeyWindow,let root=w.contentView,let field=editor(root) {w.makeFirstResponder(field)}
        }
    }
}
