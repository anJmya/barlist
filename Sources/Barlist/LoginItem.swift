import Foundation
import ServiceManagement

/// «Открывать при входе» (S-042): Barlist itself as a login item, through
/// `SMAppService.mainApp`. No helper app and no entitlement; the sandbox
/// allows it. The switch shows what macOS reports, read again on every
/// `refresh()`, never a value Barlist keeps on its own.
@Observable
final class LoginItem {
    static let shared = LoginItem()

    /// Snapshots and the self-test show a status without touching the real
    /// login items; `set` then changes only this value.
    var simulated: SMAppService.Status? {
        didSet { refresh() }
    }
    private(set) var status: SMAppService.Status = .notRegistered
    /// Why the last change failed, in words for the Settings row.
    private(set) var error: String?

    private init() { refresh() }

    /// On when Barlist is registered, also while macOS waits for approval:
    /// the person asked for it, and turning it off withdraws the request.
    var isOn: Bool { status == .enabled || status == .requiresApproval }
    var needsApproval: Bool { status == .requiresApproval }

    func refresh() {
        let new = simulated ?? SMAppService.mainApp.status
        if new != status { status = new }
    }

    func set(_ on: Bool) {
        error = nil
        if simulated != nil {
            simulated = on ? .enabled : .notRegistered
            return
        }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            self.error = "Не удалось изменить запуск при входе: \(error.localizedDescription)"
        }
        refresh()
    }

    /// System Settings > General > Login Items & Extensions.
    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
