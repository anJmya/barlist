import AppKit

/// Snapshot pages of the Settings window (S-040 and on). Kept apart from
/// Snapshot.swift, which shoots the panel.
extension Snapshot {
    /// Page names from docs/STORIES.md ("Screens: settings").
    static let settingsPages = ["settings"]

    /// Opens Settings on «Основные» the way «Настройки…» does, captures the
    /// window, and closes it again.
    static func showSettings(_ page: String, delegate: AppDelegate, to path: String) async {
        let controller = delegate.panel!
        let tasks = delegate.tasks
        delegate.model.settingsTab = .general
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
