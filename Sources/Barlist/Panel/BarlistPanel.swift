import AppKit
import SwiftUI

/// The window that drops down from the menu bar icon (glossary: «Barlist»).
/// A borderless, non-activating panel: it becomes key so a text field can
/// take typing, but the app the person was in stays frontmost (S-001, S-030).
/// No arrow, no title bar. Esc closes it; so does losing key status, which
/// is what a click in another app or on the desktop does.
final class BarlistPanel: NSPanel {
    static let width: CGFloat = 360
    static let height: CGFloat = 480
    static let cornerRadius: CGFloat = 12

    /// Called when the panel closes by itself (Esc, click elsewhere), so the
    /// controller can update the status item.
    var onClose: (() -> Void)?

    init<Content: View>(content: Content) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: Self.height),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .statusBar
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // Over full-screen apps and on every Space, like a menu.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        animationBehavior = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .none : .utilityWindow
        setAccessibilityLabel("Barlist")

        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Self.cornerRadius
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true

        let host = NSHostingView(rootView: content)
        host.sizingOptions = []  // fixed frame: no resize jumps while rows change
        host.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            host.topAnchor.constraint(equalTo: background.topAnchor),
            host.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        contentView = background
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        dismiss()
    }

    /// Esc, from the panel or from a text field inside it that does not use it.
    override func cancelOperation(_ sender: Any?) {
        dismiss()
    }

    func dismiss() {
        guard isVisible else { return }
        orderOut(nil)
        onClose?()
    }
}
