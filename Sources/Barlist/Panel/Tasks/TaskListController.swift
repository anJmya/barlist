import AppKit
import BarlistKit
import SwiftData

/// Selection, inline rename, the 2-second completion grace and the keyboard
/// for one list of tasks. It only calls `TaskStore` for changes, so the
/// rules stay in BarlistKit. The SwiftUI «Входящие» list draws `rows`;
/// the NSOutlineView tree (M2) can drive the same controller.
@Observable
final class TaskListController {
    private(set) var store: TaskStore
    /// What the list shows: open tasks plus tasks still in their grace period.
    private(set) var rows: [TaskItem] = []
    private(set) var selection: UUID?
    /// The task whose title is being edited inline (S-005).
    private(set) var editing: UUID?
    /// Return on an empty title keeps the field open and says so (S-005 States).
    private(set) var renameIsEmpty = false
    /// Changes on every rename, so the row focuses its field even when SwiftUI keeps it.
    private(set) var renameRequest = 0
    /// Done tasks that stay in the list until their grace period ends (S-004).
    private(set) var completing: Set<UUID> = []
    /// How long a done task stays in the list. Snapshots make it longer.
    @ObservationIgnored var grace: Duration = .seconds(2)
    /// Settings opens through SwiftUI's action, which the panel content hands over.
    @ObservationIgnored var openSettings: (() -> Void)?
    /// Quit. The self-test swaps it to see that ⌘Q reaches it.
    @ObservationIgnored var quit: () -> Void = { NSApp.terminate(nil) }

    @ObservationIgnored weak var addField: NSTextField?
    @ObservationIgnored weak var renameField: NSTextField?
    @ObservationIgnored private var graceTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var wantsAddFocus = false

    init(store: TaskStore) {
        self.store = store
        attach(store)
    }

    /// Shows another store (the empty-state snapshot), with its own undo stack.
    func use(_ store: TaskStore) {
        self.store.onChange = nil
        self.store = store
        selection = nil
        editing = nil
        attach(store)
    }

    private func attach(_ store: TaskStore) {
        store.onChange = { [weak self] _ in self?.reload() }
        reload()
    }

    var undoManager: UndoManager { store.undoManager }
    private var window: NSWindow? { addField?.window }

    // MARK: Rows

    func reload() {
        let previousIndex = selection.flatMap { uid in rows.firstIndex { $0.uid == uid } }
        completing = completing.filter { uid in
            guard let task = store.task(uid) else { return false }
            return task.completedAt != nil && task.deletedAt == nil
        }
        let held = completing.compactMap { store.task($0) }
        rows = Ordering.sorted(store.openTasks() + held)
        if let selected = selection, !rows.contains(where: { $0.uid == selected }) {
            // The selected row left: select its neighbor, so the next ⌘⌫ or Space works at once.
            selection = previousIndex.flatMap { rows.isEmpty ? nil : rows[min($0, rows.count - 1)].uid }
        }
        if let editing, !rows.contains(where: { $0.uid == editing }) { self.editing = nil }
    }

    func isCompleted(_ task: TaskItem) -> Bool { task.completedAt != nil }

    // MARK: Focus

    /// Focus in «Новая задача», nothing selected (on open, ↑ from the first row).
    func focusNewTask() {
        finishRename()
        selection = nil
        guard let addField, let window = addField.window else {
            wantsAddFocus = true
            return
        }
        wantsAddFocus = false
        if !(window.firstResponder is NSText && (window.firstResponder as? NSText)?.delegate === addField) {
            window.makeFirstResponder(addField)
        }
    }

    /// Called when the add field joins a window, for a focus asked before it existed.
    func addFieldAppeared() {
        if wantsAddFocus { focusNewTask() }
    }

    /// The list takes the keyboard: no text field is editing.
    func focusList() {
        if let window, window.firstResponder is NSText { window.makeFirstResponder(nil) }
    }

    func select(_ uid: UUID?) {
        if let editing, editing != uid { commitRename() }
        selection = uid
        focusList()
    }

    func moveSelection(by step: Int) {
        guard !rows.isEmpty else { return }
        guard let current = selection, let index = rows.firstIndex(where: { $0.uid == current }) else {
            if step > 0 { select(rows[0].uid) }
            return
        }
        let next = index + step
        if next < 0 {
            focusNewTask()
        } else if next < rows.count {
            selection = rows[next].uid
        }
    }

    // MARK: S-003 Add

    /// Return in «Новая задача». Returns true when a task was added.
    @discardableResult
    func add(_ text: String) -> Bool {
        guard store.add(text) != nil else { return false }
        announce("Задача добавлена")
        return true
    }

    // MARK: S-004 Complete

    /// The circle or Space: done, or back in work during the grace period.
    func toggleComplete(_ uid: UUID) {
        guard let task = store.task(uid) else { return }
        if task.completedAt == nil {
            completing.insert(uid)
            store.setCompleted(uid, true)
            graceTasks[uid]?.cancel()
            graceTasks[uid] = Task { [weak self, grace] in
                try? await Task.sleep(for: grace)
                guard !Task.isCancelled else { return }
                self?.graceEnded(uid)
            }
        } else {
            graceTasks[uid]?.cancel()
            graceTasks[uid] = nil
            completing.remove(uid)
            store.setCompleted(uid, false)
        }
    }

    private func graceEnded(_ uid: UUID) {
        graceTasks[uid] = nil
        completing.remove(uid)
        reload()
    }

    /// Done rows leave at once, as when their time is up (panel closed).
    func endGracePeriods() {
        graceTasks.values.forEach { $0.cancel() }
        graceTasks = [:]
        completing = []
        reload()
    }

    // MARK: S-005 Rename

    func beginRename(_ uid: UUID? = nil) {
        guard let uid = uid ?? selection, rows.contains(where: { $0.uid == uid }) else { return }
        if let editing, editing != uid { commitRename() }
        selection = uid
        renameIsEmpty = false
        editing = uid
        renameRequest += 1
        // The row shows its field on the next SwiftUI update; `renameFieldAppeared` focuses it.
    }

    /// Called by the rename field once it is in the window.
    func renameFieldAppeared(_ field: NSTextField) {
        guard editing != nil, let window = field.window else { return }
        renameField = field
        if field.currentEditor() != nil { return }
        window.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    /// Return in the rename field. An empty title keeps the field open.
    @discardableResult
    func commitRename(_ text: String? = nil) -> Bool {
        guard let uid = editing else { return true }
        let title = text ?? renameField?.stringValue ?? ""
        guard store.rename(uid, to: title) else {
            renameIsEmpty = true
            return false
        }
        endRename()
        return true
    }

    /// Esc in the rename field: the old title stays.
    func cancelRename() {
        guard editing != nil else { return }
        endRename()
    }

    /// The field lost focus (a click elsewhere) or the panel closed: save,
    /// as Finder does. An empty title there keeps the old one.
    func finishRename() {
        guard editing != nil else { return }
        if !commitRename() { endRename() }
    }

    private func endRename() {
        editing = nil
        renameIsEmpty = false
        if let renameField, renameField.currentEditor() != nil { renameField.window?.makeFirstResponder(nil) }
        renameField = nil
    }

    // MARK: S-006 Delete

    func deleteSelected() {
        guard let uid = selection else { return }
        if editing == uid { cancelRename() }
        graceTasks[uid]?.cancel()
        store.delete(uid)
        announce("Задача удалена")
    }

    // MARK: S-007 Undo

    func undo() {
        guard undoManager.canUndo else { return }
        let name = undoManager.undoActionName
        finishRename()
        store.undo()
        reveal(store.lastUndoneTask)
        announce("\(name.prefix(1).uppercased())\(name.dropFirst()) отменено")
    }

    func redo() {
        guard undoManager.canRedo else { return }
        let name = undoManager.redoActionName
        finishRename()
        store.redo()
        reveal(store.lastUndoneTask)
        announce("\(name.prefix(1).uppercased())\(name.dropFirst()) повторено")
    }

    /// Selects the row an undo touched, when it is in the list.
    private func reveal(_ uid: UUID?) {
        guard let uid, rows.contains(where: { $0.uid == uid }) else { return }
        selection = uid
        focusList()
    }

    // MARK: Panel

    func panelDidOpen() {
        reload()
        focusNewTask()
    }

    func panelDidClose() {
        finishRename()
        endGracePeriods()
    }

    // MARK: Keyboard

    /// Keys for the list, when no text field is editing. Returns true when used.
    func handleListKey(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function, .capsLock])
        switch (event.keyCode, mods) {
        case (125, []): moveSelection(by: 1)                      // ↓
        case (126, []): moveSelection(by: -1)                     // ↑
        case (49, []):                                            // Space
            guard let selection else { return false }
            toggleComplete(selection)
        case (36, []), (76, []):                                  // Return, Enter
            guard selection != nil else { return false }
            beginRename()
        case (51, [.command]), (117, [.command]):                 // ⌘⌫, ⌘⌦
            guard selection != nil else { return false }
            deleteSelected()
        default: return false
        }
        return true
    }

    /// ⌘ shortcuts in the whole panel (S-007, S-008). The menu shows the same keys.
    func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch (key, mods) {
        case ("z", [.command]) where editing == nil: undo()
        case ("z", [.command, .shift]) where editing == nil: redo()
        case ("q", [.command]): quit()
        case (",", [.command]): showSettings()
        default: return false
        }
        return true
    }

    func showSettings() {
        openSettings?()
    }

    private func announce(_ text: String) {
        guard let element = window ?? NSApp.windows.first else { return }
        NSAccessibility.post(element: element, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
