import AppKit
import SwiftUI

/// Short, opt-in diagnostic. Observe the panel independently of its frame timer,
/// alpha hit-test and gesture handlers. No screen coordinates or raw events on disk.
@MainActor final class PinchTrace: ObservableObject {
    @Published private(set) var running=false
    @Published private(set) var notice=""
    let url:URL
    private var log:FileHandle?
    private var timer:Timer?
    private var startTime=0.0
    private var lastSnapshot=""
    private var lastReport=0.0
    private var lastSample=[String:Double]()
    private var count=[String:Int]()
    private var bytes=0
    private var local:Any?
    private var external:Any?
    private var near=false
    private weak var panel:PetPanel?
    private var canMonitor=false
    private static let radius:CGFloat=24
    private var elapsed:TimeInterval {ProcessInfo.processInfo.systemUptime-startTime}

    init(folder:URL?=nil) {
        let base=folder ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/02-Darling",isDirectory:true)
        url=base.appendingPathComponent("pinch.log")
    }

    func start(_ window:PetPanel, monitor:Bool, seconds:Double=1800) {
        stop()
        do {
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),
                                                    withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try Data().write(to:url,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
            log=try FileHandle(forWritingTo:url)
        } catch {notice="无法写入手势日志";return}
        startTime=ProcessInfo.processInfo.systemUptime
        panel=window;canMonitor=monitor
        lastSnapshot="";lastReport=0;lastSample=[:];count=[:];bytes=0
        running=true;notice=""
        let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "test"
        record("start build=\(version) timeout=\(Int(seconds))s radius=24pt open=0.08 close=-0.08")
        let poll=Timer(timeInterval:0.10,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else {return}
                if self.elapsed>=seconds || self.panel==nil {self.stop();return}
                self.sample()
            }
        }
        poll.tolerance=0.02
        timer=poll;RunLoop.main.add(poll,forMode:.common)
        sample()
    }
    func stop() {
        guard running else {return}
        timer?.invalidate();timer=nil
        setNear(false)
        append("stop")
        finish()
    }
    private func finish() {
        timer?.invalidate();timer=nil
        removeMonitors()
        near=false;panel=nil
        try? log?.close();log=nil;running=false
    }

    func record(_ line:@autoclosure ()->String) {
        guard running else {return}
        if bytes>=512*1024 {append("stop limit");finish();notice="日志已达上限";return}
        append(line())
    }
    private func append(_ line:String) {
        guard let log else {return}
        let data=Data((String(format:"+%08.3f ",elapsed)+line+"\n").utf8)
        do {try log.write(contentsOf:data);bytes+=data.count}
        catch {finish();notice="手势日志写入中断"}
    }
    /// Throttle streams but retain per-stage totals at the end of a visit.
    func stream(_ name:String,_ detail:@autoclosure ()->String,force:Bool=false) {
        guard running else {return}
        count[name,default:0]+=1
        let now=elapsed
        guard force || now-(lastSample[name] ?? -1)>0.07 else {return}
        lastSample[name]=now
        record("\(name) \(detail())")
    }
    private func totals() -> String {
        count.isEmpty ? "none" : count.keys.sorted().map{"\($0)=\(count[$0]!)"}.joined(separator:" ")
    }

    func sample(at point:CGPoint=NSEvent.mouseLocation) {
        guard running,let panel else {return}
        let inRange=panel.isVisible && panel.isOnActiveSpace &&
            panel.frame.insetBy(dx:-Self.radius,dy:-Self.radius).contains(point)
        setNear(inRange)
        let state:String
        if inRange {
            let top=NSWindow.windowNumber(at:point,belowWindowWithWindowNumber:0)==panel.windowNumber
            state="pointer \(panel.surface.pinchState(at:point)) space=\(panel.isOnActiveSpace) top=\(top) active=\(NSApp.isActive)"
        } else {
            state="outside visible=\(panel.isVisible) space=\(panel.isOnActiveSpace) mode=\(panel.surface.pinchMode)"
        }
        if state != lastSnapshot || elapsed-lastReport > (near ? 2:30) {
            lastSnapshot=state;lastReport=elapsed
            record(state+(near ? " events=\(totals())":""))
        }
    }
    private func removeMonitors() {
        if let local {NSEvent.removeMonitor(local)}
        if let external {NSEvent.removeMonitor(external)}
        local=nil;external=nil
    }
    private func setNear(_ value:Bool) {
        guard value != near else {return}
        near=value
        if !near {
            removeMonitors()
            record("leave totals \(totals())")
            return
        }
        count.removeAll();lastSample.removeAll()
        guard canMonitor else {return}
        let mask:NSEvent.EventTypeMask = [.gesture,.beginGesture,.endGesture,.magnify,.smartMagnify,.rotate,.swipe,.scrollWheel]
        local=NSEvent.addLocalMonitorForEvents(matching:mask) { [weak self] event in
            self?.observe(event,source:"local")
            return event
        }
        external=NSEvent.addGlobalMonitorForEvents(matching:mask) { [weak self] event in
            self?.observe(event,source:"external")
        }
        record("near monitor.local=\(local != nil) monitor.external=\(external != nil)")
    }
    private func observe(_ event:NSEvent,source:String) {
        guard let panel,panel.isVisible,panel.isOnActiveSpace,
              panel.frame.insetBy(dx:-Self.radius,dy:-Self.radius).contains(NSEvent.mouseLocation) else {return}
        eventReceived(event,source:source)
    }
    func eventReceived(_ event:NSEvent,source:String) {
        guard running else {return}
        let kind:String
        switch event.type {
        case .magnify:kind="magnify"
        case .gesture:kind="gesture"
        case .beginGesture:kind="begin"
        case .endGesture:kind="end"
        case .smartMagnify:kind="smart"
        case .rotate:kind="rotate"
        case .swipe:kind="swipe"
        case .scrollWheel:kind="scroll"
        default:return
        }
        let mine=(source=="external" || source=="watchExternal") ? "" : " petWindow=\(event.windowNumber==panel?.windowNumber)"
        stream(source+"."+kind,mine,force:kind=="begin" || kind=="end")
    }
}

struct PinchTraceControls:View {
    let hub:CargoHub
    @ObservedObject var trace:PinchTrace
    var body:some View {
        HStack {
            Button(trace.running ? "停止手势诊断":"开始手势诊断") {
                if trace.running {trace.stop()} else {hub.tracePinch()}
            }
            if !trace.notice.isEmpty {Text(trace.notice).foregroundStyle(.secondary)}
            else if trace.running {Text("记录中 · 30 分钟后自动停止").foregroundStyle(.secondary)}
            Spacer()
            Button("查看日志") {NSWorkspace.shared.activateFileViewerSelecting([trace.url])}
                .disabled(!trace.running && !FileManager.default.fileExists(atPath:trace.url.path))
        }.font(.caption)
        .help("只在本机记录触发区域、事件类型和判定结果。重新开始时覆盖上一次日志。")
    }
}
