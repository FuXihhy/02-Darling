import AppKit
import SwiftUI
import Carbon.HIToolbox

/// Register just the chosen combination. No keystroke monitor or Accessibility grant.
@MainActor final class CargoShortcut {
    private var reference:EventHotKeyRef?
    private var handler:EventHandlerRef?
    private var perform:(()->Void)?
    static let letters=["V","J","D","C","S"]
    func clear() {
        if let reference {UnregisterEventHotKey(reference)}
        if let handler {RemoveEventHandler(handler)}
        handler=nil;reference=nil;perform=nil
    }
    func install(_ letter:String,action:@escaping ()->Void)->Bool {
        clear()
        if letter.isEmpty {return true}
        guard let n=Self.letters.firstIndex(of:letter) else {return false}
        let code=[kVK_ANSI_V,kVK_ANSI_J,kVK_ANSI_D,kVK_ANSI_C,kVK_ANSI_S][n]
        let hotKey=EventHotKeyID(signature:0x44303253,id:33)
        var spec=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let context=Unmanaged.passUnretained(self).toOpaque()
        let result=InstallEventHandler(GetApplicationEventTarget(),{ _,ev,ptr in
            guard let ev,let ptr else {return OSStatus(eventNotHandledErr)}
            var ref=EventHotKeyID()
            guard GetEventParameter(ev,EventParamName(kEventParamDirectObject),
                       EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&ref)==noErr,
                  ref.signature==0x44303253,ref.id==33 else {return OSStatus(eventNotHandledErr)}
            MainActor.assumeIsolated {
                Unmanaged<CargoShortcut>.fromOpaque(ptr).takeUnretainedValue().perform?()
            }
            return noErr
        },1,&spec,context,&handler)
        guard result==noErr,RegisterEventHotKey(UInt32(code),UInt32(cmdKey|optionKey|shiftKey),
                 hotKey,GetApplicationEventTarget(),0,&reference)==noErr else {clear();return false}
        perform=action
        return true
    }
}

struct CargoPreferences:View {
    @ObservedObject var hub:CargoHub
    @ObservedObject var store:CargoStore
    var body:some View {
        Section("暂存舱") {
            Toggle("在 02 上双指张开，打开暂存舱",isOn:$hub.magnifyOpens)
            Text(hub.magnifyOpens ? "指针放在桌宠或「我的 02」预览上，向外张开，向内收起。按住 ⌥ 捏合或滚动可调整大小。":"双指捏合调整 02 大小。仍可直接把资料拖给 02。")
                .font(.caption).foregroundStyle(.secondary)
            if hub.magnifyOpens {
                Toggle("跨桌面手势增强",isOn:$hub.assistPinch)
                    .help("仅当指针停在 02 或小舱上时，通过本机触控板识别两指间距。离开即停止，不保存触点位置。")
            }
            PinchTraceControls(hub:hub,trace:hub.trace)
            Toggle("拖着资料停在屏幕右侧边缘时展开",isOn:$hub.edgeEnabled)
            Picker("快捷暂存剪贴板",selection:$hub.key) {
                Text("关闭").tag("")
                ForEach(CargoShortcut.letters,id:\.self) { Text("⌥⇧⌘" + $0).tag($0) }
            }
            if hub.keyUnavailable {Text("组合键不可用，请选择另一个。").foregroundStyle(.red)}
            Text("只在按下快捷键时读取剪贴板。暂存舱内随时可用 ⌘V，也可直接拖入。")
                .font(.caption).foregroundStyle(.secondary)
            Picker("自动清理",selection:$store.retentionDays) {
                Text("关闭").tag(0)
                ForEach([1,3,7,30],id:\.self){Text("保留 \($0) 天").tag($0)}
            }
            Text("启动与唤醒时检查。已固定、已分组和待办正在使用的资料会保留。只清理舱内副本，移除后 7 天内可撤销。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
