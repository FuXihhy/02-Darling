import SwiftUI
import AppKit
import ServiceManagement

// macOS is the source of truth, including changes made outside the app.
protocol LoginRegistration {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}
extension SMAppService: LoginRegistration {}

struct LoginItemState {
    private let service: LoginRegistration?
    private(set) var status = SMAppService.Status.notRegistered
    private(set) var error: String?
    var available: Bool { service != nil }

    static var system: LoginItemState {
        #if !QA
        if Bundle.main.bundleURL.pathExtension == "app",
           ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" {
            return LoginItemState(service: SMAppService.mainApp)
        }
        #endif
        return LoginItemState(service: nil)
    }

    init(service: LoginRegistration?) {
        self.service = service
        refresh()
    }

    mutating func refresh() {
        guard let service else { return }
        let current = service.status
        if status != current { error = nil }
        status = current
    }

    mutating func setEnabled(_ enabled: Bool) {
        guard let service else { return }
        refresh()
        error = nil
        do {
            if enabled && status != .enabled && status != .requiresApproval {
                try service.register()
            } else if !enabled && (status == .enabled || status == .requiresApproval) {
                try service.unregister()
            }
        } catch {
            self.error = "无法更改登录项。\(error.localizedDescription)"
        }
        refresh()
    }
}

struct LoginItemSetting: View {
    @State private var item = LoginItemState.system

    var body: some View {
        Group {
            if item.status == .requiresApproval {
                LabeledContent("登录时启动 · 等待允许") {
                    Button("取消申请") { item.setEnabled(false) }
                    Button("打开系统设置") {
                        #if !QA
                        SMAppService.openSystemSettingsLoginItems()
                        #endif
                    }
                }
                Text("请在“登录项”中允许 02 自动启动。批准前，手动打开 02 也会补报错过的提醒。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Toggle("登录时启动", isOn: Binding(
                    get: { item.status == .enabled },
                    set: { item.setEnabled($0) }
                )).disabled(!item.available).accessibilityIdentifier("settings.login")
                Text("开启后，登录 Mac 时自动打开 02 并汇总错过的提醒。关闭时，下次手动打开 02 会补报。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message = item.error {
                Text(message).font(.caption).foregroundStyle(.red).textSelection(.enabled)
            } else if item.status == .notFound {
                Text("系统找不到登录项。请从固定位置打开 02 后重试。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { item.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            item.refresh()
        }
    }
}
