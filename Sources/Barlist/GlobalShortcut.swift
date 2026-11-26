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
    /// write it, whatever language KeyboardShortcuts' own strings pick.
    static func text(_ shortcut: KeyboardShortcuts.Shortcut) -> String {
        shortcut.key == .space ? shortcut.modifiers.ks_symbolicRepresentation + "Space" : shortcut.description
    }

    /// What the recorder in Settings refuses (S-041). Since macOS 15 a
    /// sandboxed app cannot hold a combination with only ⌥ and ⇧ (Apple
    /// closed it to keyloggers), so ⌘ or ⌃ must be part of it. A bare
    /// function key (F5) is fine; KeyboardShortcuts already refuses ⇧ alone.
    static func validate(_ shortcut: KeyboardShortcuts.Shortcut) -> KeyboardShortcuts.ValidationResult {
        let modifiers = shortcut.modifiers.intersection([.command, .control, .option, .shift])
        if !modifiers.isEmpty && modifiers.isDisjoint(with: [.command, .control]) {
            return .disallow(reason: rejection)
        }
        return .allow
    }

    static let rejection = "Это сочетание не подойдёт: macOS 15 и новее не даёт приложениям из песочницы сочетания только с ⌥ и ⇧. Добавьте ⌘ или ⌃."

    /// The status item's hint: «Открыть Barlist (⌃⌥Space)», or without the
    /// brackets when no shortcut is set.
    static var tooltip: String {
        current.map { "Открыть Barlist (\(text($0)))" } ?? "Открыть Barlist"
    }
}
