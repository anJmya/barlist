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
    /// The panel opened without the status item to hang from: macOS hid the
    /// icon (no room by the notch, or turned off in System Settings > Menu
    /// Bar). The panel then says so (`IconHiddenHint`, S-030).
    private(set) var iconHidden = false
    /// «Скрыть подсказку» closes the hint until Barlist quits.
    private(set) var hintDismissed = false

    var showsIconHiddenHint: Bool { iconHidden && !hintDismissed }

    fileprivate func opened(focus: PanelFocus, iconHidden: Bool) {
        isOpen = true
        self.focus = focus
        self.iconHidden = iconHidden
        focusRequest += 1
    }

    func dismissIconHiddenHint() { hintDismissed = true }

    /// For the self-test: the hint shows again on the next hidden open.
    func resetIconHiddenHint() { hintDismissed = false }

    fileprivate func closed() { isOpen = false }
}

/// Owns the panel and where it sits. Anything can open it: a click on the
/// status item, or the global shortcut (S-030, `StatusItemController.shortcutPressed`).
/// Callers pass the rect to hang the panel from, in screen coordinates, or
/// nil when the status item is hidden: the panel then opens at the top right
/// of the screen with the pointer, where menu bar extras live.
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
    private(set) var lastAutoClose: Date = .distantPast

    var isOpen: Bool { panel.isVisible }

    init<Content: View>(content: Content) {
        panel = BarlistPanel(content: content.environment(state))
        panel.onClose = { [weak self] in self?.didClose() }
    }

    /// Opens the panel under `anchor` (nil: the icon is hidden), or closes it when it is open.
    func toggle(below anchor: NSRect?, focus: PanelFocus = .newTask) {
        if isOpen {
            close()
        } else if Date.now.timeIntervalSince(lastAutoClose) > 0.3 {
            show(below: anchor, focus: focus)
        }
    }

    func show(below anchor: NSRect?, focus: PanelFocus = .newTask) {
        let size = panel.frame.size
        let frame: NSRect
        if let anchor {
            let screen = Self.screen(containing: NSPoint(x: anchor.midX, y: anchor.midY))
            frame = Self.frame(below: anchor, size: size, screen: screen?.frame, visible: screen?.visibleFrame)
        } else {
            let screen = Self.screen(containing: NSEvent.mouseLocation)
            frame = Self.fallbackFrame(size: size, screen: screen?.frame ?? .zero, visible: screen?.visibleFrame ?? .zero)
        }
        panel.setFrame(frame, display: false)
        panel.orderFrontRegardless()
        panel.makeKey()
        state.opened(focus: focus, iconHidden: anchor == nil)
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
            MainActor.assumeIsolated {
                // The self-test lives with clicks the person makes in other apps.
                if BarlistPanel.holdsForSelfTest { return }
                self?.panel.dismiss()
            }
        }
    }

    private func stopWatchingOutsideClicks() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    // MARK: Placement

    static let gap: CGFloat = 4
    static let margin: CGFloat = 8

    /// The panel's frame: its top edge just under `anchor`, its leading edge
    /// lined up with the anchor, then kept inside the screen (S-030: a
    /// hidden status item reports a frame below the screen's bottom edge).
    static func frame(below anchor: NSRect, size: NSSize, screen: NSRect?, visible: NSRect? = nil) -> NSRect {
        let frame = NSRect(origin: NSPoint(x: anchor.minX, y: anchor.minY - gap - size.height), size: size)
        guard let screen else { return frame }
        return clamp(frame, screen: screen, visible: visible ?? screen)
    }

    /// Where the panel opens when the icon is hidden: under the menu bar,
    /// at the right edge of the screen with the pointer, where menu bar extras are.
    static func fallbackFrame(size: NSSize, screen: NSRect, visible: NSRect) -> NSRect {
        let origin = NSPoint(x: visible.maxX - margin - size.width, y: visible.maxY - gap - size.height)
        return clamp(NSRect(origin: origin, size: size), screen: screen, visible: visible)
    }

    /// Inside `screen` sideways and at the top, above the Dock at the bottom.
    static func clamp(_ frame: NSRect, screen: NSRect, visible: NSRect) -> NSRect {
        var origin = frame.origin
        origin.x = min(origin.x, screen.maxX - margin - frame.width)
        origin.x = max(origin.x, screen.minX + margin)
        origin.y = min(origin.y, screen.maxY - frame.height)
        origin.y = max(origin.y, visible.minY)
        return NSRect(origin: origin, size: frame.size)
    }

    /// The screen with `point`, else the main screen.
    private static func screen(containing point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
    }
}
