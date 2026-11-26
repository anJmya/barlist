import AppKit

/// Snapshot pages of the Settings window (S-040 and on). Kept apart from
/// Snapshot.swift, which shoots the panel.
extension Snapshot {
    /// Page names from docs/STORIES.md ("Screens: settings").
    /// settings-login-approval: «Открывать при входе» waiting for approval (S-042).
    /// settings-done-never: «Выполненные задачи» on «Никогда», with its note (S-043).
    static let settingsPages = ["settings", "settings-login-approval", "settings-done-never"]

    /// Opens Settings on «Основные» the way «Настройки…» does, captures the
    /// window, and closes it again.
    static func showSettings(_ page: String, delegate: AppDelegate, to path: String) async {
        let controller = delegate.panel!
        let tasks = delegate.tasks
        delegate.model.settingsTab = .general
        // The same picture on every Mac, whatever its real login items say.
        LoginItem.shared.simulated = page == "settings-login-approval" ? .requiresApproval : .notRegistered
        CompletedTasks.shared.mode = page == "settings-done-never" ? .never : .afterDelay
        defer {
            LoginItem.shared.simulated = nil
            CompletedTasks.shared.mode = .afterDelay
        }
        // «Настройки…» needs the panel's content to have appeared once.
        if tasks.openSettings == nil {
            controller.show(below: delegate.statusItem.anchor)
            try? await Task.sleep(for: .seconds(0.3))
        }
        tasks.showSettings()
        try? await Task.sleep(for: .seconds(1))
        let window = SettingsWindow.current
        if let window { SettingsWindow.bringForward(window) }
        try? await Task.sleep(for: .seconds(0.3))
        capture(to: path, window: window)
        window?.close()
        try? await Task.sleep(for: .seconds(0.3))
    }
}
