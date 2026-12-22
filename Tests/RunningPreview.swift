import AppKit
import CoreGraphics

let preview = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
    .appendingPathComponent("build/02 · Darling.app")
let expectedID="local.darling02.preview"
let instances=NSRunningApplication.runningApplications(withBundleIdentifier: expectedID)
guard let app=instances.first(where:{$0.bundleURL?.standardizedFileURL.path==preview.standardizedFileURL.path}),
      app.isFinishedLaunching, !app.isTerminated else {
    print("Project preview is not running from the expected path")
    exit(1)
}
let b=Bundle(url:preview)!
print("Preview",b.object(forInfoDictionaryKey:"CFBundleShortVersionString")!,"build",b.object(forInfoDictionaryKey:"CFBundleVersion")!,"PID",app.processIdentifier)
print(expectedID,preview.path)
print("Launch finished",app.isFinishedLaunching,"accessory app",app.activationPolicy == .accessory)
let pid=app.processIdentifier
// Only check window metadata of this process. No screen content or titles.
let own=(CGWindowListCopyWindowInfo([.optionAll,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? [])
    .filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid }
var found=false, onScreen=false
for w in own {
    if let dims=w[kCGWindowBounds as String] as? [String:Any],
       let frame=CGRect(dictionaryRepresentation:dims as CFDictionary) {
        let layer=(w[kCGWindowLayer as String] as? Int) ?? -1
        let alpha=(w[kCGWindowAlpha as String] as? Double) ?? 0
        print("Window",Int(frame.width), "×", Int(frame.height), "layer",layer,"opacity",alpha)
        let whole=abs(frame.width*1710/1220-frame.height)<=2 && frame.height>130
        let side=abs(frame.width*1030/700-frame.height)<=2 && frame.height>78
        let horizontal=abs(frame.height*1030/700-frame.width)<=2 && frame.width>78
        if (whole || side || horizontal) && alpha>0.95 && [0,3].contains(layer) {
            print("Panel mode",whole ? "full":side ? "side peek":"top or bottom peek")
            found=true
            onScreen = (w[kCGWindowIsOnscreen as String] as? Bool) ?? false
        }
    }
}
print("Pet window registered",found,"on current screen",onScreen)
exit(found ? 0:1)
