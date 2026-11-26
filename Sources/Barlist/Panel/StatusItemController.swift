import AppKit

/// The Barlist icon in the menu bar. A fixed-width template image of our own
/// glyph (`StatusIcon`), so it follows the menu bar's light and dark look and
/// never changes width (S-001). A click toggles the panel.
final class StatusItemController {
    let item: NSStatusItem
    private let panel: PanelController
    private var observers: [NSObjectProtocol] = []

    init(panel: PanelController) {
        self.panel = panel
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.isVisible = true
        if let button = item.button {
            button.image = StatusIcon.image()
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel("Barlist")
            // «Открыть Barlist (⌃⌥Space)», with the shortcut set now (S-030).
            button.toolTip = GlobalShortcut.tooltip
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        panel.onVisibilityChange = { [weak self] open in
            self?.item.button?.highlight(open)
        }
        watchSystemChanges()
    }

    /// Where the panel hangs from: the icon's frame on screen.
    var anchor: NSRect {
        guard let button = item.button, let window = button.window else { return .zero }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    @objc private func clicked() {
        panel.toggle(below: anchor)
    }

    /// The global shortcut (S-030): the same toggle as a click, under the
    /// icon, with «Новая задача» focused. The panel does not activate
    /// Barlist, so the app in front keeps its place and gets the keyboard
    /// back when the panel closes.
    func shortcutPressed() {
        panel.toggle(below: anchor, focus: .newTask)
    }

    /// The hint follows the shortcut when it changes in Settings (S-041).
    private func refreshTooltip() {
        let tooltip = GlobalShortcut.tooltip
        if item.button?.toolTip != tooltip { item.button?.toolTip = tooltip }
    }

    /// After sleep, a display change, or a Space change the panel would hang
    /// in the wrong place: close it. Keep the icon visible.
    private func watchSystemChanges() {
        let workspace = NSWorkspace.shared.notificationCenter
        let center = NotificationCenter.default
        let handler: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.systemChanged() }
        }
        observers = [
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: handler),
            workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: handler),
            center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: handler),
            // KeyboardShortcuts keeps the shortcut in UserDefaults.
            center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshTooltip() }
            },
        ]
    }

    func systemChanged() {
        if panel.isOpen { panel.close() }
        item.isVisible = true
    }
}
