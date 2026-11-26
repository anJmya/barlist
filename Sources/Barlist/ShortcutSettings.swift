import KeyboardShortcuts
import SwiftUI

/// Settings > Основные > «Сочетание клавиш»: record the global shortcut (S-041).
/// KeyboardShortcuts stores it and registers it again at once; the status
/// item's hint follows through UserDefaults.
struct ShortcutSettings: View {
    var body: some View {
        Section {
            KeyboardShortcuts.Recorder("Открыть Barlist", name: .togglePanel)
                .shortcutValidation(GlobalShortcut.validate)
        } header: {
            Text("Сочетание клавиш")
        } footer: {
            Text("Работает в любом приложении. Нужна клавиша ⌘ или ⌃: сочетания только с ⌥ и ⇧ macOS не пропускает.")
                .foregroundStyle(.secondary)
        }
    }
}
