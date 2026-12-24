import Foundation
import ServiceManagement
private final class Mock: LoginRegistration {
    var status = SMAppService.Status.notRegistered
    var registrations = 0, removals = 0, needsApproval = false, failed = false
    func register() throws {
        registrations += 1
        if failed {throw CocoaError(.fileNoSuchFile)}
        status = needsApproval ? .requiresApproval : .enabled
    }
    func unregister() throws {
        removals += 1
        if failed {throw CocoaError(.fileWriteNoPermission)}
        status = .notRegistered
    }
}
struct LoginTests {
    static func main() {
        var test = LoginItemState.system
        precondition(!test.available && test.status == .notRegistered)
        test.setEnabled(true)
        precondition(test.status == .notRegistered)
        let mock = Mock()
        var item = LoginItemState(service:mock)
        item.refresh()
        precondition(item.status == .notRegistered && mock.registrations == 0 && mock.removals == 0)
        item.setEnabled(true)
        item.setEnabled(true)
        precondition(mock.registrations == 1 && item.status == .enabled && item.error == nil)
        mock.failed = true
        item.setEnabled(false)
        precondition(mock.removals == 1 && item.status == .enabled && item.error != nil)
        mock.failed = false
        item.setEnabled(false)
        precondition(mock.removals == 2 && item.status == .notRegistered && item.error == nil)
        mock.needsApproval = true
        item.setEnabled(true)
        item.setEnabled(true)
        precondition(mock.registrations == 2 && item.status == .requiresApproval)
        item.setEnabled(false)
        precondition(mock.removals == 3 && item.status == .notRegistered)
        mock.failed = true
        item.setEnabled(true)
        precondition(mock.registrations == 3 && item.status == .notRegistered && item.error != nil)
        mock.status = .enabled
        item.refresh()
        precondition(item.status == .enabled && item.error == nil)
        mock.status = .requiresApproval
        item.refresh()
        precondition(item.status == .requiresApproval && item.error == nil)
        print("PASS system unavailable in CLI, mock no auto-registration, enable/disable, idempotence, approval, cancellation, two error paths and Settings refresh")
    }
}
