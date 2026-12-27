import AppKit

/// Private bookmark recognized only by Darling. Never pass a made-up
/// conversation route or a user-controlled command to the other app.
enum AntigravityApp {
    static let link = URL(string: "darling-job://antigravity")!
    static let bundleID = "com.google.antigravity"
    @MainActor static func open(onFailure: @escaping @MainActor () -> Void) {
        let workspace = NSWorkspace.shared
        guard let app = workspace.urlForApplication(withBundleIdentifier: bundleID) else {
            onFailure()
            return
        }
        workspace.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) { instance, error in
            if instance == nil || error != nil { Task { @MainActor in onFailure() } }
        }
    }
}
