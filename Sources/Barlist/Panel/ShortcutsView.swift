import SwiftUI

/// What «Сочетания клавиш» lists (S-033): every key Barlist reads, by
/// section, named as in the menus. The self-test reads the same list.
enum ShortcutList {
    struct Row: Identifiable, Hashable {
        let action: String
        let keys: String
        var note: String? = nil
        var id: String { action }
    }

    struct Section: Identifiable, Hashable {
        let title: String
        let rows: [Row]
        var id: String { title }
    }

    /// `global` is the shortcut that opens Barlist from any app, as Settings has it now.
    static func sections(global: String?) -> [Section] {
        [
            Section(title: "Barlist", rows: [
                Row(action: "Открыть Barlist из любого приложения", keys: global ?? "Не задано", note: "Меняется в Настройках"),
                Row(action: "Задачи", keys: "⌘1"),
                Row(action: "История", keys: "⌘2"),
                Row(action: "Найти…", keys: "⌘F"),
                Row(action: "Отменить", keys: "⌘Z"),
                Row(action: "Повторить", keys: "⇧⌘Z"),
                Row(action: "Сочетания клавиш", keys: "⌘/"),
                Row(action: "Настройки…", keys: "⌘,"),
                Row(action: "Закрыть Barlist", keys: "Esc"),
                Row(action: "Завершить Barlist", keys: "⌘Q"),
            ]),
            Section(title: "Задачи", rows: [
                Row(action: "Добавить задачу из поля", keys: "Return"),
                Row(action: "Из поля к строкам и обратно", keys: "↓ ↑"),
                Row(action: "Перейти к строке выше или ниже", keys: "↑ ↓"),
                Row(action: "Начать новую задачу в выделенном проекте", keys: "печатать"),
                Row(action: "Открыть или закрыть проект", keys: "→ ←"),
                Row(action: "Открыть или закрыть проект вместе с подпроектами", keys: "⌥→ ⌥←"),
                Row(action: "Выполнить или вернуть в работу", keys: "Пробел"),
                Row(action: "Переименовать", keys: "Return"),
                Row(action: "Удалить", keys: "⌘⌫"),
                Row(action: "Новый проект", keys: "⇧⌘N"),
                Row(action: "Переместить вверх или вниз", keys: "⌘↑ ⌘↓"),
                Row(action: "Переместить в проект выше", keys: "⌘]"),
                Row(action: "Вынести из проекта", keys: "⌘["),
                Row(action: "Убрать срок", keys: "⇧⌘D"),
                Row(action: "Скопировать номер", keys: "⇧⌘C", note: "Когда в задаче есть номер телефона"),
                Row(action: "Убрать выполненные", keys: "⌘K", note: "Когда выполненные не уходят из списка"),
                Row(action: "Вернуться в поле «Новая задача»", keys: "Tab"),
                Row(action: "Закончить поиск", keys: "Esc"),
            ]),
            Section(title: "История", rows: [
                Row(action: "Восстановить", keys: "⌘R"),
                Row(action: "Все, Выполненные, Удалённые", keys: "⌥⌘1 ⌥⌘2 ⌥⌘3"),
                Row(action: "Очистить Историю…", keys: "⇧⌘⌫"),
            ]),
        ]
    }

    static var current: [Section] {
        sections(global: GlobalShortcut.current.map(GlobalShortcut.text))
    }
}

/// «Сочетания клавиш» (S-033): a read-only page inside Barlist, in place of
/// the switcher and the page; Esc, Return, ⌘/ or «Готово» go back.
struct ShortcutsView: View {
    let controller: TaskListController

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Сочетания клавиш")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Готово") { controller.hideShortcuts() }
                    .controlSize(.small)
                    .help("Вернуться к списку (Esc)")
            }
            .gridProbe("shortcuts-title", area: "panel", edge: nil)
            .padding(.horizontal, Space.lg)
            .padding(.top, Space.md)
            .padding(.bottom, Space.sm)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(ShortcutList.current) { section in
                        Text(section.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, Space.sm)
                            .padding(.bottom, Space.xs)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(section.rows) { row in
                            ShortcutRow(row: row)
                        }
                    }
                }
                .padding(.horizontal, Space.lg)
                .padding(.bottom, Space.sm)
            }
            .accessibilityLabel("Сочетания клавиш")
        }
    }
}

/// One line: what it does on the left, the keys on the right.
private struct ShortcutRow: View {
    let row: ShortcutList.Row

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 0) {
                Text(row.action)
                if let note = row.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.keys)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.action), \(row.keys)")
    }
}
