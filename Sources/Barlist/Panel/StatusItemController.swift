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
            // «Открыть Barlist (⌃⌥Пробел)», with the shortcut set now (S-030).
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

    /// Whether the icon is really on a menu bar now. macOS hides a status
    /// item when the menu bar has no room for it (right of the notch) or the
    /// person turned it off in System Settings > Menu Bar; `isVisible` and
    /// the button's window stay as they were. Checked on macOS 26: a hidden
    /// item's window sits below the screen's bottom edge (y -38) or at y 0
    /// with no height, and is not visible in `occlusionState`; a shown one
    /// sits in the top 38 pt of its screen and is.
    var isOnMenuBar: Bool {
        guard item.isVisible, let window = item.button?.window else { return false }
        // With the menu bar hidden (full screen, auto-hide) the item counts as shown.
        return Self.isOnMenuBar(anchor, screens: NSScreen.screens.map(\.frame))
            && (window.occlusionState.contains(.visible) || !NSMenu.menuBarVisible())
    }

    /// `rect` lies in the menu bar strip at the top of one of `screens`.
    static func isOnMenuBar(_ rect: NSRect, screens: [NSRect]) -> Bool {
        guard rect.width > 0, rect.height > 0 else { return false }
        let middle = NSPoint(x: rect.midX, y: rect.midY)
        return screens.contains { $0.contains(middle) && rect.minY >= $0.maxY - 60 }
    }

    @objc private func clicked() {
        panel.toggle(below: anchor)
    }

    /// The global shortcut (S-030): the same toggle as a click, under the
    /// icon, with «Новая задача» focused. The panel does not activate
    /// Barlist, so the app in front keeps its place and gets the keyboard
    /// back when the panel closes. With the icon hidden it opens at the top
    /// right of the screen and says the icon is hidden.
    func shortcutPressed() {
        panel.toggle(below: isOnMenuBar ? anchor : nil, focus: .newTask)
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
