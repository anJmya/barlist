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
    /// Keys for the task list while no text field is editing (S-004, S-005, S-006).
    var listKeyHandler: ((NSEvent) -> Bool)?
    /// ⌘ shortcuts anywhere in the panel (⌘Z, ⇧⌘Z, ⌘Q, ⌘,). The app has no menu bar to catch them.
    var keyEquivalentHandler: ((NSEvent) -> Bool)?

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
        // The panel never makes Barlist the active app, and AppKit shows
        // tooltips only in the active app unless told otherwise.
        allowsToolTipsWhenApplicationIsInactive = true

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

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !(firstResponder is NSText), listKeyHandler?(event) == true { return }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if keyEquivalentHandler?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Set by the self-test only: another app taking key status does not close the panel.
    static var holdsForSelfTest = false

    /// True while a row of the tree is dragged (S-050). Set by the outline.
    var isDraggingRow = false

    /// Why the panel last closed by itself, for the self-test's failure details.
    private(set) var lastDismissReason = ""

    override func resignKey() {
        super.resignKey()
        // A sheet on the panel («Очистить Историю?», S-024) takes key status; the panel stays.
        if attachedSheet != nil { return }
        // A row being dragged (S-050): the panel stays until the drop.
        if isDraggingRow { return }
        // The self-test runs while the person works on this Mac: when another
        // app takes key status (a click, a notification), the panel stays and
        // takes it back, so the next step still finds it open.
        if Self.holdsForSelfTest, NSWorkspace.shared.frontmostApplication != NSRunningApplication.current {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isVisible, !self.isKeyWindow else { return }
                // Barlist's own window took key (Settings, S-040) while macOS was still
                // activating Barlist: close as without the self-test.
                if let key = NSApp.keyWindow, key !== self {
                    self.dismiss(reason: "lost key status to \(type(of: key))")
                    return
                }
                print("NOTE panel lost key status to \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-"); kept open and made key again")
                self.makeKey()
            }
            return
        }
        let key = NSApp.keyWindow.map { "\(type(of: $0))" } ?? NSWorkspace.shared.frontmostApplication?.localizedName ?? "-"
        dismiss(reason: "lost key status to \(key)")
    }

    /// Esc, from the panel or from a text field inside it that does not use it.
    override func cancelOperation(_ sender: Any?) {
        dismiss(reason: "Esc")
    }

    func dismiss(reason: String = "click outside") {
        guard isVisible else { return }
        lastDismissReason = reason
        orderOut(nil)
        onClose?()
    }
}
