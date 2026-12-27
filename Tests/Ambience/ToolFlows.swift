import AppKit
import SwiftUI

/// Screen coordinates are never sent to the system. These events go only to our
/// own nonactivating test process and its invisible, offscreen hosting window.
@main
struct ToolFlows {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("02-ToolFlows-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let frame = NSRect(x: -5000, y: -5000, width: 350, height: 400)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        defer { window.close() }

        func settle(_ delay: Double = 0.08) { RunLoop.main.run(until: Date().addingTimeInterval(delay)) }
        func host<V: View>(_ view: V) {
            let content = NSHostingView(rootView: view)
            window.contentView = content
            window.setContentSize(content.fittingSize)
            window.setFrameOrigin(frame.origin)
            window.orderFrontRegardless()
            settle()
        }

        func press(_ name: String, x: CGFloat, y: CGFloat) {
            let content = window.contentView!
            window.setContentSize(content.fittingSize)
            settle()
            let point = content.convert(.init(x: x, y: content.isFlipped ? y : content.bounds.height - y), to: nil)
            let time = ProcessInfo.processInfo.systemUptime
            func event(_ type: NSEvent.EventType) -> NSEvent {
                localClickEvent(type, in: window, at: point, time: time, queued: type == .leftMouseUp)
            }
            app.postEvent(event(.leftMouseUp), atStart: true)
            window.sendEvent(event(.leftMouseDown))
            while let up = app.nextEvent(matching: .leftMouseUp, until: Date(timeIntervalSinceNow: 0.03),
                                         inMode: .default, dequeue: true) {
                if up.windowNumber == window.windowNumber { window.sendEvent(up) }
            }
            settle(0.2)
            print("点击", name)
        }

        let ambient = AmbientStore(directory: root)
        ambient.setFocusMinutes(32)
        host(FocusPopover(store: ambient))
        press("开始专注", x: 175, y: 275)
        precondition(ambient.focusing)
        press("暂停", x: 174, y: 227)
        precondition(ambient.paused)
        press("继续专注", x: 201, y: 227)
        precondition(ambient.focusing && !ambient.paused)
        ambient.tick(now: Date().addingTimeInterval(1980))
        settle()
        precondition(ambient.focusComplete && ambient.timeLabel == "00:00")
        press("再来 32 分钟", x: 215, y: 153)
        precondition(ambient.focusing && !ambient.focusComplete)
        press("结束", x: 58, y: 227)
        precondition(!ambient.focusing && !ambient.paused && ambient.timeLabel == "32:00")

        // All tracks are nonexistent files in this temporary directory. Do not request playback.
        let names = ["第一首", "第二首", "第三首用于测试切换长短曲名时控制按钮不会移动"]
        ambient.setTrackList(names.map { root.appendingPathComponent($0 + ".mp3") })
        host(SoundPopover(store: ambient))
        press("上一首", x: 265, y: 210)
        precondition(ambient.preferences.track == 2)
        press("下一首", x: 320, y: 210)
        precondition(ambient.preferences.track == 0)
        press("改为单曲循环", x: 238, y: 210)
        precondition(ambient.preferences.repeatOne && !ambient.soundActive)

        let job = DarlingJob(id: "thr_test_002", turn: "3", project: "开发 02", status: .ended,
                             updated: .now, start: nil, end: .now, duration: 45)
        let jobs = JobStore(directory: root, index: DarlingJobIndex(home: root))
        var written = [(Date, URL?, Set<Int>)]()
        jobs.onReminder = { _, date, url, offsets in written.append((date, url, offsets)) }
        jobs.enabled = true
        defer { jobs.stop() }
        host(JobReminderEditor(store: jobs, job: job))
        let expected = DarlingJobDelay.tomorrow.date(now: Date())
        press("明早 09:00", x: 255, y: 330)
        let bottom = window.contentView!.fittingSize.height
        press("提前 15 分钟", x: 262, y: bottom - 91)
        press("提前 1 小时", x: 120, y: bottom - 59)
        press("添加提醒", x: 251, y: bottom - 26)
        guard written.count == 1 && written[0].0 == expected && written[0].1 == job.link &&
              written[0].2 == [0,15,60] else {
            print("unexpected reminder",written,expected as Any)
            exit(1)
        }
        print("PASS · focus, audio controls, multi-select project reminder in offscreen SwiftUI windows")
    }
}
