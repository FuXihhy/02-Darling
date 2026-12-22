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
        precondition(parsed.title == "做报告")
        precondition(parsed.date == ISO8601DateFormatter().date(from:"2027-01-02T02:00:00Z")!)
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
            _ = NSApplication.shared
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let planner = PlannerStore(directory:folder)
            defer { try? FileManager.default.removeItem(at:folder) }
            let sheet = NSHostingView(rootView:ScheduleDraftSheet(planner:planner).background(Color(nsColor:.windowBackgroundColor)))
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:490,height:420),styleMask:.borderless,backing:.buffered,defer:false)
            window.isReleasedWhenClosed = false
            window.contentView = sheet
            sheet.layoutSubtreeIfNeeded(); sheet.displayIfNeeded()
            precondition(sheet.fittingSize.width <= 490 && sheet.fittingSize.height <= 480)
            precondition(planner.notes.isEmpty && planner.entries.isEmpty)
            if let path = ProcessInfo.processInfo.environment["DARLING_TEST_EXPORT"] {
                let body = sheet.bitmapImageRepForCachingDisplay(in:sheet.bounds)!
                sheet.cacheDisplay(in:sheet.bounds,to:body)
                try body.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path).appendingPathComponent("draft.png"))
            }
            window.contentView = nil
            window.close()
        }
        print("ScheduleDraft OK • local fixtures, timezone validation, JSON, credential separation and error handling")
    }
}
