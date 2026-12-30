import AppKit

/// Compatibility path for nonactivating panels. Key status may change upon
/// opening the shelf without restoring AppKit touch delivery in that Space.
/// Only the two contact positions for this frame leave the callback, never
/// the framework buffer, device IDs, pressure, or a history of movements.
enum TrackpadPair {
    static func points(_ base:UnsafeRawPointer?, count:Int) -> [CGPoint] {
        guard let base,count>=2 else {return []}
        if count>2 {return [.zero,.zero,.zero]} // reject until lift
        var result=[CGPoint]()
        for offset in [0,96] {
            let state=base.loadUnaligned(fromByteOffset:offset+20,as:Int32.self)
            guard state==3 || state==4 else {return []}
            let x=base.loadUnaligned(fromByteOffset:offset+32,as:Float.self)
            let y=base.loadUnaligned(fromByteOffset:offset+36,as:Float.self)
            guard (0...1).contains(x),(0...1).contains(y) else {return []}
            result.append(CGPoint(x:CGFloat(x)*400,y:CGFloat(y)*250))
        }
        return result
    }
}

private typealias PadFrame = @convention(c) (UnsafeMutableRawPointer?,UnsafeRawPointer?,Int32,Double,Int32)->Void
private func padFrame(_ device:UnsafeMutableRawPointer?,_ data:UnsafeRawPointer?,_ count:Int32,
                      _ timestamp:Double,_ frame:Int32) {
    let time=ProcessInfo.processInfo.systemUptime
    let points=TrackpadPair.points(data,count:Int(count))
    DispatchQueue.main.async {
        BackgroundPinch.deliver(points,at:time)
    }
}

/// Optional and dynamically loaded. MultitouchSupport is a private macOS
/// interface. Limit use to the known arm64 layout. AppKit remains independent.
private final class PadDevice {
    typealias Handle=UnsafeMutableRawPointer
    typealias Create = @convention(c) ()->Handle?
    typealias Register = @convention(c) (Handle,PadFrame)->Void
    typealias Start = @convention(c) (Handle,Int32)->Void
    typealias Stop = @convention(c) (Handle)->Void
    typealias Running = @convention(c) (Handle)->Bool
    private static let library = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
                                        RTLD_LAZY | RTLD_LOCAL)
    private let device:Handle
    private let register:Register,unregister:Register
    private let start:Start,stop:Stop,release:Stop,running:Running
    private var listening=false

    init?() {
        #if !arch(arm64)
        return nil
        #endif
        guard [14,15,26].contains(ProcessInfo.processInfo.operatingSystemVersion.majorVersion),
              let lib=Self.library else {return nil}
        func symbol<T>(_ name:String,_ type:T.Type)->T? {
            guard let entry=dlsym(lib,name) else {return nil}
            return unsafeBitCast(entry,to:type)
        }
        guard let create=symbol("MTDeviceCreateDefault",Create.self),
              let reg=symbol("MTRegisterContactFrameCallback",Register.self),
              let unreg=symbol("MTUnregisterContactFrameCallback",Register.self),
              let begin=symbol("MTDeviceStart",Start.self),let end=symbol("MTDeviceStop",Stop.self),
              let release=symbol("MTDeviceRelease",Stop.self),let running=symbol("MTDeviceIsRunning",Running.self),
              let pad=create() else {return nil}
        device=pad;register=reg;unregister=unreg;start=begin;stop=end
        self.release=release;self.running=running
    }
    func listen()->Bool {
        if listening {return true}
        register(device,padFrame)
        start(device,0)
        listening=running(device)
        if !listening {unregister(device,padFrame)}
        return listening
    }
    func detach() {
        guard listening else {return}
        unregister(device,padFrame)
        stop(device)
        listening=false
    }
    deinit {detach();release(device)}
}

@MainActor final class BackgroundPinch {
    enum Target:String {case pet,shelf}
    private static weak var owner:BackgroundPinch?
    // A stopped handle cannot safely be restarted. Each hover owns one handle.
    private var device:PadDevice?
    private var began=0.0
    private var gesture=CargoGesture()
    private weak var hub:CargoHub?
    private var target:Target?

    func track(_ next:Target?,hub:CargoHub) {
        guard next != target else {return}
        stop()
        guard let next else {return}
        self.hub=hub;target=next
        began=ProcessInfo.processInfo.systemUptime
        device=PadDevice()
        let ready=device?.listen()==true
        if ready {Self.owner=self}
        hub.trace.record("pad target=\(next.rawValue) ready=\(ready) active=\(NSApp.isActive)")
    }
    func stop() {
        guard target != nil else {return}
        if Self.owner === self {Self.owner=nil}
        device=nil
        target=nil;gesture=CargoGesture()
        hub?.trace.record("pad off")
    }
    static func deliver(_ points:[CGPoint],at time:TimeInterval) {
        guard let owner, time>=owner.began,let hub=owner.hub,let target=owner.target else {return}
        guard hub.magnifyOpens,hub.assistPinch,
              !NSEvent.modifierFlags.contains(.option),NSEvent.pressedMouseButtons==0 else {
            owner.stop();return
        }
        let intent:CargoGesture.Result? = target == .shelf ? .close:hub.pinchIntent
        let result=owner.gesture.touching(points,enabled:true,at:time,intent:intent)
        if points.count>=2 {
            hub.trace.stream("pad.pair","target=\(target.rawValue) count=\(points.count) active=\(NSApp.isActive) state=\(owner.gesture.pairState(points)) result=\(result)",force:result != .none)
        }
        guard result != .none, ProcessInfo.processInfo.systemUptime-time < 0.25 else {return}
        // The cursor may have moved or the window may have become covered
        // while this frame was on its way to the main queue.
        guard hub.backgroundTarget(at:NSEvent.mouseLocation)==target else {owner.stop();return}
        hub.backgroundAction(result,target:target)
    }
}
