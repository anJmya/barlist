import AppKit
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// Opens and closes the panel from any app (S-030). KeyboardShortcuts
    /// keeps it in UserDefaults and registers it as a Carbon hot key, which
    /// needs no permission and works in the sandbox.
    static let togglePanel = Self("togglePanel", initial: GlobalShortcut.standard)
}

/// The global shortcut that opens the panel, and how Barlist writes it.
enum GlobalShortcut {
    /// ⌃⌥Space, until the person records another one.
    static let standard = KeyboardShortcuts.Shortcut(.space, modifiers: [.control, .option])

    static var current: KeyboardShortcuts.Shortcut? {
        KeyboardShortcuts.getShortcut(for: .togglePanel)
    }

    /// Calls `action` on every press, from any app.
    static func start(_ action: @escaping () -> Void) {
        KeyboardShortcuts.onKeyDown(for: .togglePanel, action: action)
    }

    /// «⌃⌥Space». Space is spelled out here as the stories and the glossary
    /// write it; KeyboardShortcuts would look the word up in its resource
    /// bundle, which a SwiftPM build does not put where an .app can load it.
    static func text(_ shortcut: KeyboardShortcuts.Shortcut) -> String {
        shortcut.key == .space ? shortcut.modifiers.ks_symbolicRepresentation + "Space" : shortcut.description
    }

    /// The status item's hint: «Открыть Barlist (⌃⌥Space)», or without the
    /// brackets when no shortcut is set.
    static var tooltip: String {
        current.map { "Открыть Barlist (\(text($0)))" } ?? "Открыть Barlist"
    }
}
