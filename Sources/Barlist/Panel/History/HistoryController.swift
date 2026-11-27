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
    /// «Все / Выполненные / Удалённые» (S-021). Remembered for the next open
    /// and the next launch; test and snapshot runs keep it in memory only.
    var filter: HistoryFilter = HistoryController.savedFilter {
        didSet {
            guard filter != oldValue else { return }
            if !Store.isOverridden { UserDefaults.standard.set(filter.rawValue, forKey: Self.filterKey) }
            selection = nil
            reload()
        }
    }
    /// «Поиск в Истории» (S-023). Empty when the panel opens.
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            reload()
        }
    }
    @ObservationIgnored weak var searchField: NSSearchField?
    @ObservationIgnored private var wantsSearchFocus = false
    /// The clock for «Сегодня» and «Вчера»; snapshots and tests keep it.
    @ObservationIgnored var now: () -> Date = { .now }

    private static let filterKey = "history.filter"
    private static var savedFilter: HistoryFilter {
        Store.isOverridden ? .all : HistoryFilter(rawValue: UserDefaults.standard.string(forKey: filterKey) ?? "") ?? .all
    }

    init(store: TaskStore) {
        self.store = store
    }

    func use(_ store: TaskStore) {
        self.store = store
        selection = nil
        reload()
    }

    /// What the empty list says (S-020, S-021).
    var emptyState: (title: String, symbol: String, text: String?) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty, !entries.isEmpty {
            return ("Ничего не найдено", "magnifyingglass", "Нет задач по запросу «\(query)»")
        }
        return switch filter {
        case .all: ("История пуста", "clock", "Здесь появятся выполненные и удалённые задачи")
        case .completed: ("Выполненных задач нет", "checkmark.circle", nil)
        case .deleted: ("Удалённых задач нет", "trash", nil)
        }
    }

    var selectedEntry: HistoryEntry? { rows.first { $0.id == selection } }

    func reload() {
        let previousIndex = selection.flatMap { id in rows.firstIndex { $0.id == id } }
        entries = store.history()
        let shown = entries.filter { filter.includes($0) && History.matches($0, query: query) }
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

    // MARK: S-023 Search

    /// Focus in «Поиск в Истории» (on ⌘2), now or once the field is in the window.
    func focusSearch() {
        guard let searchField, let window = searchField.window else {
            wantsSearchFocus = true
            return
        }
        wantsSearchFocus = false
        if searchField.currentEditor() == nil {
            window.makeFirstResponder(searchField)
            // The cursor after the query, as after typing it.
            searchField.currentEditor()?.selectedRange = NSRange(location: (searchField.stringValue as NSString).length, length: 0)
        }
    }

    func searchFieldAppeared(_ field: NSSearchField) {
        searchField = field
        if wantsSearchFocus { focusSearch() }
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
        default:
            // Typing in the lines goes to «Поиск в Истории» (S-034), with the same
            // key press: false hands it to the field once it has the cursor.
            guard TypeToAdd.startsTyping(characters: event.characters, command: mods.contains(.command),
                                         control: mods.contains(.control)) else { return false }
            focusSearch()
            guard let editor = searchField?.window?.firstResponder as? NSTextView else { return true }
            editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0)
            return false
        }
        return true
    }
}
