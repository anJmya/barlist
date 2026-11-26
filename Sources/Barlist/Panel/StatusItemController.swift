import AppKit

/// The Barlist icon in the menu bar. A fixed-width template SF Symbol, so it
/// follows the menu bar's light and dark look and never changes width
/// (S-001). A click toggles the panel.
final class StatusItemController {
    static let symbolName = "checklist"

    let item: NSStatusItem
    private let panel: PanelController
    private var observers: [NSObjectProtocol] = []

    init(panel: PanelController) {
        self.panel = panel
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.isVisible = true
        if let button = item.button {
            let image = NSImage(systemSymbolName: Self.symbolName, accessibilityDescription: "Barlist")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel("Barlist")
            // The shortcut joins the hint when it exists (S-030): «Открыть Barlist (⌃⌥Space)».
            button.toolTip = "Открыть Barlist"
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
        ]
    }

    func systemChanged() {
        if panel.isOpen { panel.close() }
        item.isVisible = true
    }
}
