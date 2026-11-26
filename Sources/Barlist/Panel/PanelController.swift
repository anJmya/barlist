import AppKit
import SwiftUI

/// What should have focus when the panel opens. The status item opens with
/// `.newTask` (S-001 UX), and so does the global shortcut (S-030).
enum PanelFocus: Equatable {
    case newTask
}

/// Shared with the panel's SwiftUI content: whether it is open, and a
/// counter that changes every time the panel asks its content to focus.
/// S-003's field watches `focusRequest` and focuses itself on each change.
@Observable
final class PanelState {
    private(set) var isOpen = false
    private(set) var focusRequest = 0
    private(set) var focus: PanelFocus = .newTask

    fileprivate func opened(focus: PanelFocus) {
        isOpen = true
        self.focus = focus
        focusRequest += 1
    }

    fileprivate func closed() { isOpen = false }
}

/// Owns the panel and where it sits. Anything can open it: a click on the
/// status item, or the global shortcut (S-030, `StatusItemController.shortcutPressed`).
/// Callers pass the rect to hang the panel from, in screen coordinates.
final class PanelController {
    let state = PanelState()
    private(set) var panel: BarlistPanel!
    /// Called on open and close, so the status item can show its highlight.
    var onVisibilityChange: ((Bool) -> Void)?
    /// Called on open and close, for the panel's content (focus, saving an edit).
    var onContentVisibilityChange: ((Bool) -> Void)?
    private var outsideClickMonitor: Any?
    /// When the panel last closed because it lost key status. A click on the
    /// status item first takes key status away and then toggles; without this
    /// the same click would close and reopen the panel.
    private var lastAutoClose: Date = .distantPast

    var isOpen: Bool { panel.isVisible }

    init<Content: View>(content: Content) {
        panel = BarlistPanel(content: content.environment(state))
        panel.onClose = { [weak self] in self?.didClose() }
    }

    /// Opens the panel under `anchor`, or closes it when it is open.
    func toggle(below anchor: NSRect, focus: PanelFocus = .newTask) {
        if isOpen {
            close()
        } else if Date.now.timeIntervalSince(lastAutoClose) > 0.3 {
            show(below: anchor, focus: focus)
        }
    }

    func show(below anchor: NSRect, focus: PanelFocus = .newTask) {
        panel.setFrame(Self.frame(below: anchor, size: panel.frame.size, screen: Self.screen(for: anchor)), display: false)
        panel.orderFrontRegardless()
        panel.makeKey()
        state.opened(focus: focus)
        onContentVisibilityChange?(true)
        startWatchingOutsideClicks()
        onVisibilityChange?(true)
    }

    func close() {
        panel.orderOut(nil)
        didClose(auto: false)
    }

    private func didClose(auto: Bool = true) {
        if auto { lastAutoClose = .now }
        stopWatchingOutsideClicks()
        state.closed()
        onContentVisibilityChange?(false)
        onVisibilityChange?(false)
    }

    /// A click in another app that does not take key status (the desktop,
    /// another app's menu bar item) still closes the panel. Mouse monitors
    /// need no permission.
    private func startWatchingOutsideClicks() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.panel.dismiss() }
        }
    }

    private func stopWatchingOutsideClicks() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    // MARK: Placement

    /// The panel's frame: its top edge just under `anchor`, its leading edge
    /// lined up with the anchor, pushed left when it would leave the screen.
    static func frame(below anchor: NSRect, size: NSSize, screen: NSRect?) -> NSRect {
        let gap: CGFloat = 4
        var origin = NSPoint(x: anchor.minX, y: anchor.minY - gap - size.height)
        if let screen {
            let margin: CGFloat = 8
            origin.x = min(origin.x, screen.maxX - margin - size.width)
            origin.x = max(origin.x, screen.minX + margin)
        }
        return NSRect(origin: origin, size: size)
    }

    private static func screen(for anchor: NSRect) -> NSRect? {
        let point = NSPoint(x: anchor.midX, y: anchor.midY)
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
        return screen?.frame
    }
}
