import AppKit
import BarlistKit

/// The two pages of the panel (S-020), switched by «Задачи / История», ⌘1 and ⌘2.
enum PanelPage: String, CaseIterable, Identifiable {
    case tasks, history
    var id: String { rawValue }

    var title: String {
        switch self {
        case .tasks: "Задачи"
        case .history: "История"
        }
    }

    var help: String {
        switch self {
        case .tasks: "Показать задачи (⌘1)"
        case .history: "Показать Историю (⌘2)"
        }
    }
}

/// The History page (S-020 to S-024): its lines by day, the selected line
/// and the keyboard. The rules live in BarlistKit (`History`, `TaskStore`).
@Observable
final class HistoryController {
    private(set) var store: TaskStore
    /// Every line, newest first.
    private(set) var entries: [HistoryEntry] = []
    /// The lines shown, by day.
    private(set) var days: [HistoryDay] = []
    /// The shown lines, top to bottom.
    private(set) var rows: [HistoryEntry] = []
    /// The selected line's event uid.
    private(set) var selection: UUID?
    /// Changes when the selection moves by keyboard, so the list scrolls to it.
    private(set) var scrollRequest = 0
    /// The clock for «Сегодня» and «Вчера»; snapshots and tests keep it.
    @ObservationIgnored var now: () -> Date = { .now }

    init(store: TaskStore) {
        self.store = store
    }

    func use(_ store: TaskStore) {
        self.store = store
        selection = nil
        reload()
    }

    var selectedEntry: HistoryEntry? { rows.first { $0.id == selection } }

    func reload() {
        let previousIndex = selection.flatMap { id in rows.firstIndex { $0.id == id } }
        entries = store.history()
        let shown = entries
        days = History.days(shown, now: now())
        rows = days.flatMap(\.entries)
        if let selected = selection, !rows.contains(where: { $0.id == selected }) {
            // The line left (restored, cleared): select its neighbor, as in the tree.
            selection = previousIndex.flatMap { rows.isEmpty ? nil : rows[min($0, rows.count - 1)].id }
        }
    }

    func select(_ id: UUID?) {
        selection = id
    }

    /// Selects the line of a task, when it has one (after undo).
    func select(task uid: UUID?) {
        guard let uid, let line = rows.first(where: { $0.taskUID == uid }) else { return }
        selection = line.id
        scrollRequest += 1
    }

    func moveSelection(by step: Int) {
        guard !rows.isEmpty else { return }
        guard let current = selection, let index = rows.firstIndex(where: { $0.id == current }) else {
            if step > 0 { selection = rows[0].id; scrollRequest += 1 }
            return
        }
        let next = index + step
        guard rows.indices.contains(next) else { return }
        selection = rows[next].id
        scrollRequest += 1
    }

    /// Keys for the list, when no text field is editing. Returns true when used.
    func handleListKey(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function, .capsLock])
        switch (event.keyCode, mods) {
        case (125, []): moveSelection(by: 1)     // ↓
        case (126, []): moveSelection(by: -1)    // ↑
        default: return false
        }
        return true
    }
}
