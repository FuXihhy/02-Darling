import Foundation
import SwiftUI
import AppKit

/// Pure fixtures. No network session or keychain operation is invoked.
@main
struct ScheduleTests {
    static func rejected<T>(_ action: () throws -> T) {
        do { _ = try action(); fatalError("expected validation failure") }
        catch { precondition(error is ScheduleDraftFailure) }
    }
    static func response(_ content: String, finish: String = "stop") throws -> Data {
        try JSONSerialization.data(withJSONObject:["choices":[["message":["content":content],"finish_reason":finish]]])
    }
    @MainActor static func main() throws {
        let utc = TimeZone(secondsFromGMT:0)!
        let hkt = TimeZone(secondsFromGMT:8*3600)!
        let now = ISO8601DateFormatter().date(from:"2026-12-31T20:00:39Z")!
        let text = "明天上午十点做报告"
        let draft = try ScheduleDraftRequest(text:text, now:now, zone:hkt)
        let credential = "dummy-test-string"
        let req = try draft.request(key:credential)
        precondition(req.url?.absoluteString == "https://api.deepseek.com/chat/completions")
        precondition(req.httpMethod == "POST")
        precondition(req.value(forHTTPHeaderField:"Authorization") == "Bearer "+credential)
        let body = req.httpBody!
        precondition(!String(decoding:body,as:UTF8.self).contains(credential))
        let packet = try JSONSerialization.jsonObject(with:body) as! [String:Any]
        let messages = packet["messages"] as! [[String:String]]
        precondition(messages.count == 2 && messages[0]["content"] == ScheduleDraftRequest.guidance)
        precondition(messages[1]["content"] == "当前本地时间 2027-01-01 04:00\n安排 明天上午十点做报告")
        precondition(packet["model"] as? String == "deepseek-flash")
        precondition((packet["response_format"] as? [String:String])?["type"] == "json_object")
        precondition((packet["thinking"] as? [String:String])?["type"] == "disabled")
        precondition(packet["tools"] == nil)
        let good = #"{"title":"做报告","local":"2027-01-02 10:00"}"#
        let parsed = try draft.parse(status:200,data:response(good))
        precondition(parsed.title == "做报告" && parsed.offsets == [0])
        precondition(parsed.date == ISO8601DateFormatter().date(from:"2027-01-02T02:00:00Z")!)
        let multiple = #"{"title":"做报告","local":"2027-01-02 10:00","offsets":[0,20,1440,20]}"#
        let leads = try draft.parse(status:200,data:response(multiple))
        precondition(leads.date == parsed.date && leads.offsets == [0, 20, 1440])
        precondition(leads.upcoming(at: parsed.date.addingTimeInterval(-1201)) == [0, 20])
        precondition(leads.upcoming(at: parsed.date.addingTimeInterval(-1200)) == [0])
        precondition(leads.upcoming(at: parsed.date).isEmpty)
        let earlyOnly = try draft.parse(status:200,data:response(#"{"title":"做报告","local":"2027-01-02 10:00","offsets":[525600]}"#))
        precondition(earlyOnly.date == parsed.date && earlyOnly.offsets == [525600])
        for invalid in ["[]", "[1.5]", "[-1]", "[525601]", "[true]", "[0,\"45\"]", "5"] {
            rejected { try draft.parse(status:200,data:response(#"{"title":"做报告","local":"2027-01-02 10:00","offsets":\#(invalid)}"#)) }
        }
        print("PASS legacy format, actual start, multiple reminders, 365-day bound, expired offsets and malformed values")
        let utcDraft = try ScheduleDraftRequest(text:text, now:now, zone:utc)
        let other = try utcDraft.parse(status:200,data:response(good))
        precondition(other.date.timeIntervalSince(parsed.date) == 28800)
        for text in ["","\t",String(repeating:"a",count:501)] {
            rejected { try ScheduleDraftRequest(text:text) }
        }
        for key in ["","fake\r\nHeader:evil","fake key"] {
            rejected { try draft.request(key:key) }
        }
        for value in ["","{}","[12]","not valid",#"{"title":"A","local":"2027-02-29 10:30"}"#,
                      #"{"title":"","local":"2027-01-02 09:30"}"#,
                      #"{"title":"A","local":"2027-01-02"}"#,
                      #"{"title":"A","local":"2027-01-02 12:61"}"#] {
            rejected { try draft.parse(status:200,data:response(value)) }
        }
        let ny = try ScheduleDraftRequest(text:text,now:now,zone:TimeZone(identifier:"America/New_York")!)
        rejected { try ny.parse(status:200,data:response(#"{"title":"A","local":"2027-03-14 02:30"}"#)) }
        rejected { try draft.parse(status:200,data:response(good,finish:"length")) }
        for status in [301,401,402,403,429,500] {
            rejected { try draft.parse(status:status,data:response(good)) }
        }
        if CommandLine.arguments.contains("--ui-test") {
            NSApplication.shared.setActivationPolicy(.prohibited)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let planner = PlannerStore(directory:folder)
            planner.testingPanel = true
            defer { try? FileManager.default.removeItem(at:folder) }
            var sheet = NSHostingView(rootView:ScheduleDraftSheet(planner:planner).background(Color(nsColor:.windowBackgroundColor)))
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:490,height:420),styleMask:.borderless,backing:.buffered,defer:false)
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.contentView = sheet
            sheet.layoutSubtreeIfNeeded(); sheet.displayIfNeeded()
            precondition(sheet.fittingSize.width <= 490 && sheet.fittingSize.height <= 480)
            precondition(planner.notes.isEmpty && planner.entries.isEmpty)
            func capture(_ name: String) throws {
                guard let path = ProcessInfo.processInfo.environment["DARLING_TEST_EXPORT"] else { return }
                let body = sheet.bitmapImageRepForCachingDisplay(in:sheet.bounds)!
                sheet.cacheDisplay(in:sheet.bounds,to:body)
                try body.representation(using:.png,properties:[:])!.write(to: URL(fileURLWithPath:path).appendingPathComponent(name + ".png"))
            }
            try capture("draft")
            let local = try ScheduleDraftRequest(text:"读书会提前 20 分钟和前一天提醒")
            let sample = try local.parse(status:200,data:response(#"{"title":"读书会","local":"2055-10-18 14:00","offsets":[20,1440]}"#))
            sheet = NSHostingView(rootView: ScheduleDraftSheet(planner:planner, draft:sample).background(Color(nsColor:.windowBackgroundColor)))
            window.contentView = sheet
            window.orderBack(nil)
            func settle() {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
                window.layoutIfNeeded()
                sheet.layoutSubtreeIfNeeded()
            }
            settle()
            window.setContentSize(sheet.fittingSize)
            settle()
            precondition(sheet.fittingSize.width <= 490 && sheet.fittingSize.height <= 480)
            precondition(planner.entries.isEmpty)
            try capture("draft-review")
            func click(_ x: CGFloat, _ y: CGFloat) {
                let point = CGPoint(x: x, y: window.frame.height - y)
                let time = ProcessInfo.processInfo.systemUptime
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    NSApp.postEvent(localClickEvent(type, in: window, at: point, time: time), atStart: false)
                }
                while let event = NSApp.nextEvent(matching: [.leftMouseDown,.leftMouseUp],
                                                 until: Date(timeIntervalSinceNow: 0.1), inMode: .default, dequeue: true) {
                    precondition(event.windowNumber == window.windowNumber)
                    window.sendEvent(event)
                }
                settle()
            }
            click(78, 212) // Add on-time without losing the custom 20-minute alert.
            click(414, 244) // Remove the previous-day alert.
            try capture("draft-local-edits")
            precondition(planner.entries.isEmpty)
            click(415, window.frame.height - 35)
            let reopened = PlannerStore(directory: folder)
            precondition(reopened.entries.count == 1)
            let stored = reopened.entries[0]
            precondition(stored.title == sample.title && stored.date == sample.date && stored.offsets == [0, 20])
            precondition(stored.trigger(for: stored.date, offset: 20, calendar: .current) == sample.date.addingTimeInterval(-1200))
            print("PASS local review clicks, save only on confirmation, original time and custom reminder on reload")
            window.contentView = nil
            window.close()
        }
        print("ScheduleDraft OK • local fixtures, timezone validation, JSON, credential separation and error handling")
    }
}
