import AppKit
import BarlistKit
import SwiftData
import SwiftUI

/// Selection, inline editing, the 2-second completion grace, expansion and
/// the keyboard for the Tasks tree (S-003 to S-014). It only calls
/// `TaskStore` for changes, so the rules stay in BarlistKit. `TaskTreeView`
/// (an NSOutlineView) draws `tree` and reports clicks back here.
@Observable
final class TaskListController {
    private(set) var store: TaskStore
    /// What the page shows: «Входящие», projects, open tasks and tasks still in their grace.
    private(set) var tree = TaskTree()
    /// The rows on screen, top to bottom.
    private(set) var visible: [TreeItem] = [.inbox]
    /// The tasks of «Входящие» on screen, in order (the M1 list).
    var rows: [TaskItem] { tree.children(of: .inbox).compactMap { $0.uid.flatMap(tree.task) } }
    /// The whole tree, whatever the search shows (S-032).
    private(set) var fullTree = TaskTree()
    /// Nothing at all yet: no tasks in «Входящие» and no projects.
    var isEmpty: Bool { fullTree.children(of: nil).count == 1 && fullTree.children(of: .inbox).isEmpty }
    /// «Поиск в задачах» is on screen instead of «Новая задача» (S-032).
    private(set) var isSearching = false
    /// What «Поиск в задачах» holds; the tree shows only what it finds.
    var searchQuery = "" {
        didSet { if searchQuery != oldValue { reload() } }
    }
    /// The search narrows the tree now (a query that is not blank).
    var isFiltering: Bool { isSearching && !Search.words(searchQuery).isEmpty }
    /// Projects closed with ← during a search. Only for the search: the
    /// projects' own open state stays as it was, so Esc puts it all back.
    @ObservationIgnored private var closedWhileSearching: Set<TreeItem> = []
    @ObservationIgnored weak var searchField: NSSearchField?
    @ObservationIgnored private var wantsSearchFocus = false
    private(set) var selection: TreeItem?
    var selectedTask: UUID? { if case .task(let uid) = selection { uid } else { nil } }
    /// The row whose title is being edited inline (S-005, S-011).
    private(set) var editing: TreeItem?
    var editingTask: UUID? { if case .task(let uid) = editing { uid } else { nil } }
    /// A project made with ⇧⌘N that has no name yet (S-011).
    private(set) var newProject: UUID?
    /// Return on an empty title keeps the field open and says so (S-005 States).
    private(set) var renameIsEmpty = false
    /// Changes on every rename, so the row focuses its field even when SwiftUI keeps it.
    private(set) var renameRequest = 0
    /// Done tasks that stay in the list until their grace period ends (S-004).
    private(set) var completing: Set<UUID> = []
    /// «Входящие» has no model of its own; its triangle is remembered here.
    var inboxExpanded: Bool = TaskListController.savedInboxExpanded {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(inboxExpanded, forKey: "tree.inboxExpanded") } }
    }
    /// Changes after every reload; the outline view compares trees then.
    private(set) var version = 0
    /// How long a done task stays in the list. Snapshots make it longer.
    @ObservationIgnored var grace: Duration = .seconds(2)
    /// Settings opens through SwiftUI's action, which the panel content hands over.
    @ObservationIgnored var openSettings: (() -> Void)?
    /// Quit. The self-test swaps it to see that ⌘Q reaches it.
    @ObservationIgnored var quit: () -> Void = { NSApp.terminate(nil) }
    /// The page on screen: «Задачи» or «История» (S-020).
    private(set) var page: PanelPage = .tasks
    /// «Сочетания клавиш» is on screen instead of the page (S-033).
    private(set) var showsShortcuts = false
    /// The History page, on the same store and undo stack.
    let history: HistoryController

    @ObservationIgnored weak var addField: NSTextField?
    @ObservationIgnored weak var renameField: NSTextField?
    /// Every rename field built for the edited row (see `renameFieldEnded`).
    @ObservationIgnored private let renameFields = NSHashTable<NSTextField>.weakObjects()
    /// Counts ended renames, so a late end-editing call skips a newer rename.
    @ObservationIgnored private var renameSession = 0
    @ObservationIgnored private var graceTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var wantsAddFocus = false

    private static var savedInboxExpanded: Bool {
        Store.isOverridden ? true : (UserDefaults.standard.object(forKey: "tree.inboxExpanded") as? Bool ?? true)
    }

    init(store: TaskStore) {
        self.store = store
        history = HistoryController(store: store)
        attach(store)
        observeDayChanges()
    }

    /// Shows another store (the empty-state snapshot), with its own undo stack.
    func use(_ store: TaskStore) {
        self.store.onChange = nil
        self.store = store
        selection = nil
        editing = nil
        newProject = nil
        history.use(store)
        attach(store)
    }

    private func attach(_ store: TaskStore) {
        today = store.calendar.startOfDay(for: store.now())
        store.onChange = { [weak self] _ in self?.reload() }
        CompletedTasks.shared.onChange = { [weak self] in self?.completedModeChanged() }
        applyCompletedMode()
        reload()
    }

    // MARK: S-043 When done tasks leave

    var completedMode: CompletedTaskMode { CompletedTasks.shared.mode }

    /// «Никогда»: done tasks stay from the saved date, or from now when it is new.
    private func applyCompletedMode() {
        let setting = CompletedTasks.shared
        if setting.mode == .never {
            if setting.keptSince == nil { setting.keptSince = store.now() }
            store.keepsDoneSince = setting.keptSince
        } else {
            setting.keptSince = nil
            store.keepsDoneSince = nil
        }
    }

    private func completedModeChanged() {
        applyCompletedMode()
        reload()
    }

    /// «Убрать выполненные» (⌘K): every done row goes to History; ⌘Z brings them back.
    func clearDone() {
        guard canClearDone else { return }
        finishRename()
        store.clearDoneFromList()
        announce("Выполненные убраны в Историю")
    }

    var canClearDone: Bool { completedMode == .never && !store.doneInList().isEmpty }

    /// A done row that stays in the list (S-043 «Никогда»).
    private var selectionIsDone: Bool {
        selectedTask.flatMap { tree.task($0) }?.completedAt != nil
    }

    var undoManager: UndoManager { store.undoManager }
    /// The panel. The add field is gone while «Поиск в задачах» is on screen (S-032).
    private var window: NSWindow? {
        addField?.window ?? searchField?.window ?? history.searchField?.window ?? NSApp.windows.first { $0 is BarlistPanel }
    }

    // MARK: Rows

    func reload() {
        // «Убрать выполненные» and its undo move the date; keep it for the next launch.
        if completedMode == .never, CompletedTasks.shared.keptSince != store.keepsDoneSince {
            CompletedTasks.shared.keptSince = store.keepsDoneSince
        }
        let previousIndex = selection.flatMap { visible.firstIndex(of: $0) }
        completing = completing.filter { uid in
            guard let task = store.task(uid) else { return false }
            return task.completedAt != nil && task.deletedAt == nil
        }
        fullTree = store.tree(holding: completing)
        tree = isFiltering ? fullTree.filtered(matching: searchQuery) : fullTree
        visible = tree.visibleRows(isExpanded: isExpanded)
        if let selected = selection, !visible.contains(selected) {
            // The selected row left: select its neighbor, so the next ⌘⌫ or Space works at once.
            selection = previousIndex.map { visible[min($0, visible.count - 1)] }
        }
        if let editing, !tree.contains(editing) {
            self.editing = nil
            if case .project(let uid) = editing, uid == newProject { newProject = nil }
        }
        version += 1
        history.reload()
    }

    func isCompleted(_ task: TaskItem) -> Bool { task.completedAt != nil }

    func isExpanded(_ item: TreeItem) -> Bool {
        if isFiltering { return item.isContainer && !closedWhileSearching.contains(item) }
        return switch item {
        case .inbox: inboxExpanded
        case .project(let uid): tree.project(uid)?.isExpanded ?? false
        case .task: false
        }
    }

    func title(of item: TreeItem) -> String {
        switch item {
        case .inbox: "Входящие"
        case .project(let uid): tree.project(uid)?.title ?? ""
        case .task(let uid): tree.task(uid)?.title ?? ""
        }
    }

    // MARK: Focus

    /// Focus in «Новая задача», nothing selected (on open, ↑ from the first row).
    func focusNewTask() {
        finishRename()
        selection = nil
        focusAddField()
    }

    /// Focus in the add field, keeping the selection as the place new tasks go (S-013).
    /// During a search the field above the tree is «Поиск в задачах».
    func focusAddField() {
        if isSearching { return focusSearchField() }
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
        if wantsAddFocus { focusAddField() }
    }

    /// The list takes the keyboard: no text field is editing.
    func focusList() {
        if let window, window.firstResponder is NSText { window.makeFirstResponder(nil) }
    }

    // MARK: S-033 Shortcuts

    /// ⌘/ or «Сочетания клавиш»: the list in place of the page; ⌘/ again goes back.
    func toggleShortcuts() {
        if showsShortcuts { hideShortcuts() } else { showShortcuts() }
    }

    func showShortcuts() {
        finishRename()
        showsShortcuts = true
        // No field keeps the keyboard, so Esc and Return reach the list keys.
        if let window, window.firstResponder is NSText { window.makeFirstResponder(nil) }
    }

    /// Esc, Return, ⌘/ or «Готово»: the page again, the cursor where it was.
    func hideShortcuts() {
        guard showsShortcuts else { return }
        showsShortcuts = false
        switch page {
        case .tasks: if selection == nil { focusAddField() }
        case .history: if history.selection == nil { history.focusSearch() }
        }
    }

    // MARK: S-032 Search

    /// ⌘F or «Найти…»: «Поиск в задачах» takes the place of «Новая задача»;
    /// on History, the cursor goes to «Поиск в Истории».
    func beginSearch() {
        if page == .history { return history.focusSearch() }
        finishRename()
        if !isSearching {
            isSearching = true
            closedWhileSearching = []
            selection = nil
        }
        focusSearchField()
    }

    /// Esc: the whole tree again, projects open and closed as before, the cursor in «Новая задача».
    func endSearch(focus: Bool = true) {
        guard isSearching else { return }
        finishRename()
        isSearching = false
        closedWhileSearching = []
        selection = nil
        if searchQuery.isEmpty { reload() } else { searchQuery = "" }
        if focus { focusAddField() }
    }

    func focusSearchField() {
        guard let searchField, let window = searchField.window else {
            wantsSearchFocus = true
            return
        }
        wantsSearchFocus = false
        // The same field can come back for the next search, with the last query in it.
        if searchField.stringValue != searchQuery { searchField.stringValue = searchQuery }
        if searchField.currentEditor() == nil {
            window.makeFirstResponder(searchField)
            searchField.currentEditor()?.selectedRange = NSRange(location: (searchField.stringValue as NSString).length, length: 0)
        }
    }

    func searchFieldAppeared(_ field: NSSearchField) {
        searchField = field
        if wantsSearchFocus { focusSearchField() }
    }

    func select(_ item: TreeItem?) {
        if let editing, editing != item { finishRename() }
        selection = item
        focusList()
    }

    func select(task uid: UUID?) { select(uid.map(TreeItem.task)) }

    func moveSelection(by step: Int) {
        guard !visible.isEmpty else { return }
        guard let current = selection, let index = visible.firstIndex(of: current) else {
            if step > 0 { select(visible[0]) }
            return
        }
        let next = index + step
        if next < 0 {
            focusNewTask()
        } else if next < visible.count {
            selection = visible[next]
        }
    }

    // MARK: S-003, S-013 Add

    /// Where a new task goes: the selected project, the project of the
    /// selected task, or «Входящие» (nil).
    var addTarget: Project? {
        switch selection {
        case .project(let uid): tree.project(uid)
        case .task(let uid): tree.task(uid)?.project
        default: nil
        }
    }

    /// «Новая задача», or «Добавить в Работа › Сайт» when a project is the target.
    var addPlaceholder: String {
        // A new project has no name yet: name the project it is in.
        guard let target = addTarget.flatMap({ $0.title.isEmpty ? $0.parent : $0 }) else { return "Новая задача" }
        return "Добавить в \(Queries.path(of: target, separator: " › "))"
    }

    /// Return in the add field. Returns true when a task was added.
    @discardableResult
    func add(_ text: String) -> Bool {
        // An empty field: Return does nothing and shows no error.
        guard TaskStore.cleanTitle(text) != nil else { return false }
        let target = addTarget
        // The new task must be on screen: open its project and the projects above it.
        if let target {
            var chain: [UUID] = []
            var node: Project? = target
            while let current = node { chain.append(current.uid); node = current.parent }
            store.setExpanded(chain, true)
        } else {
            inboxExpanded = true
        }
        guard store.add(text, to: target) != nil else { return false }
        announce("Задача добавлена")
        return true
    }

    // MARK: S-004 Complete

    /// The circle or Space: done, or back in work during the grace period.
    func toggleComplete(_ uid: UUID) {
        guard let task = store.task(uid) else { return }
        if task.completedAt == nil, completedMode == .immediately {
            // «Сразу»: the row leaves now; ⌘Z brings it back.
            store.setCompleted(uid, true)
        } else if task.completedAt == nil {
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
        // «Никогда»: the row goes down to the done ones; the selection stays
        // where it was, on the row that takes its place.
        let index = selection == .task(uid) ? visible.firstIndex(of: .task(uid)) : nil
        reload()
        if let index, store.task(uid)?.completedAt != nil, tree.contains(.task(uid)), !visible.isEmpty {
            selection = visible[min(index, visible.count - 1)]
        }
    }

    /// Done rows leave at once, as when their time is up (panel closed).
    func endGracePeriods() {
        graceTasks.values.forEach { $0.cancel() }
        graceTasks = [:]
        completing = []
        reload()
    }

    // MARK: S-005 Rename, S-011 name a new project

    /// Return or a double-click: the title of a task or project opens in a field (S-005, S-015).
    func beginRename(_ item: TreeItem? = nil) {
        guard let item = item ?? selection else { return }
        switch item {
        case .task(let uid): guard tree.task(uid) != nil else { return }
        case .project(let uid): guard tree.project(uid) != nil else { return }
        case .inbox: return
        }
        beginEditing(item)
    }

    func beginRename(task uid: UUID) { beginRename(.task(uid)) }

    private func beginEditing(_ item: TreeItem) {
        if let editing, editing != item { finishRename() }
        selection = item
        renameText = title(of: item)
        renameIsEmpty = false
        editing = item
        renameRequest += 1
        // The row shows its field on the next SwiftUI update; `renameFieldAppeared` focuses it.
    }

    /// What the rename field holds now; the row grows with it (S-053).
    @ObservationIgnored private(set) var renameText = ""
    /// The outline measures a row again when its height may have changed.
    @ObservationIgnored var onRowHeightChange: ((TreeItem) -> Void)?

    func renameTextChanged(_ text: String) {
        guard let editing, text != renameText else { return }
        renameText = text
        onRowHeightChange?(editing)
    }

    /// Called by the rename field once it is in the window.
    func renameFieldAppeared(_ field: NSTextField) {
        guard editing != nil, let window = field.window else { return }
        renameField = field
        renameFields.add(field)
        if field.currentEditor() != nil { return }
        window.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    /// The rename field lost focus. The outline can make a new cell for the
    /// edited row while the old one still shows its field, so the row's field
    /// exists twice for a moment. An older field that ends editing, or the
    /// focused field leaving the window with its cell, must not end the rename:
    /// focus moves to the field that is still in the window, or to the new
    /// cell's field when it appears (`renameFieldAppeared`). Only a field that
    /// stays in the window and loses focus (a click elsewhere) saves.
    func renameFieldEnded(_ field: NSTextField) {
        guard field === renameField else { return }
        let session = renameSession
        DispatchQueue.main.async { [weak self, weak field] in
            guard let self, self.editing != nil, self.renameSession == session else { return }
            if self.renameFields.allObjects.contains(where: { $0.window != nil && $0.currentEditor() != nil }) { return }
            if let field, field.window != nil { return self.finishRename() }
            let live = self.renameFields.allObjects.first { $0 !== field && $0.window != nil }
            guard let live, let window = live.window else { return }
            self.renameField = live
            if live.currentEditor() == nil {
                window.makeFirstResponder(live)
                live.currentEditor()?.selectAll(nil)
            }
        }
    }

    /// Return in the rename field. An empty title keeps the field open.
    @discardableResult
    func commitRename(_ text: String? = nil) -> Bool {
        guard let item = editing else { return true }
        let title = text ?? renameField?.stringValue ?? renameText
        let saved: Bool = switch item {
        case .task(let uid): store.rename(uid, to: title)
        case .project(let uid) where uid == newProject: store.finishNewProject(uid, title: title)
        case .project(let uid): store.renameProject(uid, to: title)
        case .inbox: true
        }
        guard saved else {
            renameIsEmpty = true
            return false
        }
        if case .project = item { newProject = nil }
        endRename()
        return true
    }

    /// Esc in the rename field: the old title stays; a new project goes away.
    func cancelRename() {
        guard let item = editing else { return }
        endRename()
        if case .project(let uid) = item, uid == newProject {
            newProject = nil
            selection = tree.parent(of: item) == .inbox ? nil : tree.parent(of: item)
            store.discardNewProject(uid)
        }
    }

    /// The field lost focus (a click elsewhere) or the panel closed: save,
    /// as Finder does. An empty title there keeps the old one, and an
    /// unnamed new project goes away.
    func finishRename() {
        guard editing != nil else { return }
        if !commitRename() { cancelRename() }
    }

    private func endRename() {
        editing = nil
        renameIsEmpty = false
        if let renameField, renameField.currentEditor() != nil { renameField.window?.makeFirstResponder(nil) }
        renameField = nil
        renameFields.removeAllObjects()
        renameSession += 1
    }

    // MARK: S-011, S-012 New project

    /// ⇧⌘N or «Новый проект»: inside the selected project, else at the top level.
    func newProjectCommand() {
        endSearch(focus: false)
        if case .project(let uid) = selection { newSubproject(in: uid) } else { newSubproject(in: nil) }
    }

    /// «Новый подпроект» on a project, or a top-level project for nil.
    func newSubproject(in parent: UUID?) {
        endSearch(focus: false)
        finishRename()
        let project = store.beginNewProject(in: parent)
        newProject = project.uid
        reload()
        beginEditing(.project(project.uid))
    }

    // MARK: S-006 Delete

    /// ⌘⌫ or «Удалить»: a task, or a project with everything in it (S-016). No confirmation.
    func deleteSelected() {
        switch selection {
        case .task(let uid):
            if editing == .task(uid) { cancelRename() }
            graceTasks[uid]?.cancel()
            store.delete(uid)
            announce("Задача удалена")
        case .project(let uid):
            if let editing, editing == .project(uid) || tree.isDescendant(editing, of: .project(uid)) { cancelRename() }
            // A new project with no name yet just goes away (Esc did that already).
            guard store.project(uid) != nil else { return }
            store.deleteProject(uid)
            announce("Проект удалён")
        default: return
        }
    }

    var canDeleteSelected: Bool { selection?.isTask == true || selection?.isProject == true }

    // MARK: S-060, S-061 Due date

    /// The day rows count due dates from. A new day (midnight, a wake) moves
    /// it, so «Сегодня» and the red overdue dates change without a relaunch.
    private(set) var today = Date.distantPast
    @ObservationIgnored private var dayObservers: [NSObjectProtocol] = []

    /// How a task's due date reads in its row; nil without one.
    func dueLabel(_ task: TaskItem) -> DueLabel? {
        task.dueDate.map { DueLabel(due: $0, today: today, calendar: store.calendar) }
    }

    /// The due date text a row shows (not while renaming it), for its height.
    func dueText(_ item: TreeItem) -> String? {
        guard editing != item, case .task(let uid) = item, let task = tree.task(uid) else { return nil }
        return dueLabel(task)?.text
    }

    /// Reads the date again; a new day redraws the rows.
    func dayMayHaveChanged() {
        let day = store.calendar.startOfDay(for: store.now())
        guard day != today else { return }
        today = day
        reload()
    }

    private func observeDayChanges() {
        let wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dayMayHaveChanged() }
        }
        let day = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dayMayHaveChanged() }
        }
        dayObservers = [wake, day]
    }

    /// The selected task's due date, for «Убрать срок».
    var selectedDueDate: Date? { selectedTask.flatMap { tree.task($0) }?.dueDate }

    /// «Убрать срок» (⇧⌘D): the task keeps its title and loses its due date; ⌘Z brings it back.
    func clearDueDate(_ uid: UUID? = nil) {
        guard let uid = uid ?? selectedTask, store.task(uid)?.dueDate != nil else { return }
        finishRename()
        store.clearDueDate(uid)
        announce("Срок убран")
    }

    // MARK: S-062 Copy a phone number

    /// The phone numbers in the selected task's title.
    var selectedPhones: [PhoneNumbers.Match] {
        selectedTask.flatMap { tree.task($0) }.map { PhoneNumbers.find(in: $0.title) } ?? []
    }
    /// «Номер скопирован» while it shows, under the tree.
    private(set) var notice: String?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    /// Where copies go. The self-test and snapshots use their own, so the person's clipboard stays as it was.
    @ObservationIgnored var pasteboard: NSPasteboard = .general

    /// A click on a number, «Скопировать номер» or ⇧⌘C: the number as typed
    /// goes to the clipboard. The selection and the title stay as they are.
    func copyPhone(_ number: String) {
        pasteboard.clearContents()
        pasteboard.setString(number, forType: .string)
        show(notice: "Номер скопирован")
    }

    private func show(notice text: String) {
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : Motion.notice) { notice = text }
        announce(text)
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: Motion.noticeDuration)
            guard !Task.isCancelled, let self else { return }
            withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : Motion.notice) { self.notice = nil }
        }
    }

    // MARK: S-017, S-018 Move

    /// ⌘↑ ⌘↓ ⌘] ⌘[ on the selected row. The row stays selected and on screen.
    func moveSelected(_ direction: TaskStore.MoveDirection) {
        guard let item = selection, !isFiltering, !selectionIsDone else { return }
        finishRename()
        guard store.move(item, direction) else { return }
        // A task taken out of a top-level project lands in «Входящие».
        if !visible.contains(item), tree.parent(of: item) == .inbox {
            inboxExpanded = true
            reload()
        }
        selection = item
        announce("Перемещено")
    }

    func canMoveSelected(_ direction: TaskStore.MoveDirection) -> Bool {
        !isFiltering && !selectionIsDone && (selection.map { store.canMove($0, direction) } ?? false)
    }

    // MARK: S-050 Drag and drop

    /// A row the mouse can pick up: a project or an open task, not during a search.
    func canDrag(_ item: TreeItem) -> Bool { !isFiltering && tree.canDrag(item) }

    /// Where a dragged row would land; nil when it cannot go there.
    func dropTarget(for item: TreeItem, proposed: TreeItem?, childIndex: Int) -> DropTarget? {
        guard canDrag(item) else { return nil }
        return tree.dropTarget(for: item, proposed: proposed, childIndex: childIndex)
    }

    /// The drop: the same move as ⌘] and ⌘↑, one undo step «Отменить перемещение».
    /// The row stays selected and on screen.
    @discardableResult
    func drop(_ item: TreeItem, at target: DropTarget) -> Bool {
        finishRename()
        guard store.move(item, into: target.parent, at: target.position) else { return false }
        if item.isTask, target.parent == nil, !inboxExpanded {
            inboxExpanded = true
            reload()
        }
        selection = item
        announce("Перемещено")
        return true
    }

    /// Projects opened by hovering during a drag, and «Входящие».
    func expandForDrop(_ item: TreeItem) {
        guard item.isContainer, !isExpanded(item) else { return }
        setExpanded(item, true)
    }

    // MARK: S-051 Move to

    /// A move from «Переместить в» (S-051): into a project (nil: «Входящие»
    /// for a task, the top level for a project), at the bottom of its kind.
    func move(_ item: TreeItem, into parent: UUID?) {
        guard canMoveTo(item) else { return }
        let list = fullTree.children(of: parent.map(TreeItem.project) ?? (item.isTask ? .inbox : nil))
        let position = item.isTask
            ? list.filter { $0.isTask && $0 != item && fullTree.canDrag($0) }.count
            : list.filter { $0.isProject && $0 != item }.count
        drop(item, at: DropTarget(row: nil, childIndex: nil, parent: parent, position: position))
    }

    /// «Переместить в» is there for a project or an open task, not during a search.
    func canMoveTo(_ item: TreeItem) -> Bool { canDrag(item) }

    /// Where «Переместить в» can put `item`: false for its own place now,
    /// and for a project, itself and its descendants.
    func canMove(_ item: TreeItem, into parent: UUID?) -> Bool {
        guard canMoveTo(item) else { return false }
        let target = parent.map(TreeItem.project) ?? (item.isTask ? .inbox : nil)
        if fullTree.parent(of: item) == target { return false }  // already there
        if item.isProject, let target, target == item || fullTree.isDescendant(target, of: item) { return false }
        return true
    }

    // MARK: Tooltips

    /// Rows whose title is cut, so their tooltip shows the whole title: a
    /// project cut in the middle, a task longer than 2 lines and not selected
    /// (S-053). The outline puts the tooltip on the row.
    @ObservationIgnored private(set) var truncated: Set<TreeItem> = []

    /// The outline puts the tooltip on the row (S-050: clicks pass the cells).
    @ObservationIgnored var onTruncationChange: ((TreeItem) -> Void)?

    func setTruncated(_ item: TreeItem, _ isTruncated: Bool) {
        guard truncated.contains(item) != isTruncated else { return }
        if isTruncated { truncated.insert(item) } else { truncated.remove(item) }
        onTruncationChange?(item)
    }

    // MARK: S-014 Expand and collapse

    /// Opens or closes a project or «Входящие»; `subtree` does the same to every project under it.
    func setExpanded(_ item: TreeItem, _ expanded: Bool, subtree: Bool = false) {
        guard item.isContainer else { return }
        let items = [item] + (subtree ? tree.descendantProjects(of: item) : [])
        if isFiltering {
            // Only for the search; the projects keep their own open state.
            if expanded { closedWhileSearching.subtract(items) } else { closedWhileSearching.formUnion(items) }
            if !expanded, let selection, tree.isDescendant(selection, of: item) { self.selection = item }
            reload()
            return
        }
        if items.contains(.inbox) { inboxExpanded = expanded }
        store.setExpanded(items.compactMap { $0.isProject ? $0.uid : nil }, expanded)
        if !expanded, let selection, tree.isDescendant(selection, of: item) {
            if let editing, tree.isDescendant(editing, of: item) { finishRename() }
            self.selection = item
        }
        reload()
    }

    /// → opens the selected project; ⌥→ its whole subtree.
    func expandSelected(subtree: Bool) {
        guard let item = selection, item.isContainer else { return }
        setExpanded(item, true, subtree: subtree)
    }

    /// ← closes an open project; on a task or a closed project it goes to the parent.
    /// ⌥← closes the whole subtree.
    func collapseSelected(subtree: Bool) {
        guard let item = selection else { return }
        if item.isContainer, isExpanded(item) || subtree {
            setExpanded(item, false, subtree: subtree)
        } else if let parent = tree.parent(of: item) {
            selection = parent
        }
    }

    // MARK: S-007 Undo

    func undo() {
        guard undoManager.canUndo else { return }
        let name = undoManager.undoActionName
        finishRename()
        store.undo()
        reveal(store.lastUndone)
        if page == .history { history.select(task: store.lastUndoneTask) }
        announce("\(name.prefix(1).uppercased())\(name.dropFirst()) отменено")
    }

    func redo() {
        guard undoManager.canRedo else { return }
        let name = undoManager.redoActionName
        finishRename()
        store.redo()
        reveal(store.lastUndone)
        if page == .history { history.select(task: store.lastUndoneTask) }
        announce("\(name.prefix(1).uppercased())\(name.dropFirst()) повторено")
    }

    /// Selects the row an undo touched, when it is on screen.
    private func reveal(_ item: TreeItem?) {
        guard let item, visible.contains(item) else { return }
        selection = item
        focusList()
    }

    // MARK: Panel

    func panelDidOpen() {
        showsShortcuts = false
        // The panel opens on «Задачи», ready to type (S-001, S-030); the History
        // page keeps its filter (S-021).
        page = .tasks
        history.query = ""
        endSearch(focus: false)
        today = store.calendar.startOfDay(for: store.now())
        reload()
        focusNewTask()
    }

    // MARK: S-022 Restore

    /// ⌘R or «Восстановить» on a History line: the task goes back to its
    /// project as open. The line leaves; its neighbor is selected.
    func restore(_ entry: HistoryEntry?) {
        guard let entry, store.canRestore(entry.taskUID) else { return }
        history.select(entry.id)
        guard store.restore(entry.taskUID) else { return }
        if store.task(entry.taskUID)?.project == nil, !inboxExpanded {
            inboxExpanded = true
            reload()
        }
        announce("Задача восстановлена")
    }

    func restoreSelected() { restore(history.selectedEntry) }

    var canRestoreSelected: Bool { page == .history && history.selectedEntry != nil }

    // MARK: S-024 Clear History

    /// The open «Очистить Историю?» dialog, for the self-test.
    @ObservationIgnored private(set) var clearDialog: ClearHistoryDialog?

    var canClearHistory: Bool {
        let counts = store.clearHistoryCounts()
        return counts.deleted + counts.completed > 0
    }

    /// «Очистить Историю…»: asks first, in a sheet on the panel.
    func confirmClearHistory() {
        let counts = store.clearHistoryCounts()
        guard counts.deleted + counts.completed > 0, clearDialog == nil,
              let panel = history.searchField?.window ?? NSApp.windows.first(where: { $0 is BarlistPanel }) else { return }
        let dialog = ClearHistoryDialog(deleted: counts.deleted, completed: counts.completed)
        clearDialog = dialog
        dialog.alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self else { return }
            self.clearDialog = nil
            if response == .alertFirstButtonReturn {
                self.store.clearHistory(includingCompleted: dialog.includesCompleted)
                self.announce("История очищена")
            }
            panel.makeKey()
            self.history.focusSearch()
        }
    }

    // MARK: S-020 Pages

    /// «Задачи / История», ⌘1 and ⌘2.
    func show(_ page: PanelPage) {
        if showsShortcuts { hideShortcuts() }
        guard page != self.page else { return }
        endSearch(focus: false)
        finishRename()
        self.page = page
        switch page {
        case .tasks:
            history.select(nil)
            focusNewTask()
        case .history:
            selection = nil
            reload()
            history.select(nil)
            history.focusSearch()
        }
    }

    func panelDidClose() {
        finishRename()
        endGracePeriods()
    }

    // MARK: Keyboard

    /// Keys for the list, when no text field is editing. Returns true when used.
    func handleListKey(_ event: NSEvent) -> Bool {
        if showsShortcuts {
            // Esc, Return and Enter go back; other keys do nothing behind the list.
            if [53, 36, 76].contains(event.keyCode) { hideShortcuts() }
            return event.modifierFlags.isDisjoint(with: [.command, .control])
        }
        if page == .history { return history.handleListKey(event) }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function, .capsLock])
        switch (event.keyCode, mods) {
        case (125, []): moveSelection(by: 1)                      // ↓
        case (126, []): moveSelection(by: -1)                     // ↑
        case (124, []), (124, [.option]):                         // →, ⌥→
            guard selection != nil else { return false }
            expandSelected(subtree: mods == [.option])
        case (123, []), (123, [.option]):                         // ←, ⌥←
            guard selection != nil else { return false }
            collapseSelected(subtree: mods == [.option])
        case (49, []):                                            // Space
            guard let task = selectedTask else { return false }
            toggleComplete(task)
        case (36, []), (76, []):                                  // Return, Enter
            guard selection?.isTask == true || selection?.isProject == true else { return false }
            beginRename()
        case (51, [.command]), (117, [.command]):                 // ⌘⌫, ⌘⌦
            guard canDeleteSelected else { return false }
            deleteSelected()
        case (126, [.command]), (125, [.command]),                // ⌘↑, ⌘↓
             (30, [.command]), (33, [.command]):                  // ⌘], ⌘[ (by key position, any layout)
            guard selection != nil else { return false }
            let direction: TaskStore.MoveDirection = switch event.keyCode {
            case 126: .up
            case 125: .down
            case 30: .intoProjectAbove
            default: .outOfProject
            }
            moveSelected(direction)
        case (48, []):                                            // Tab: to the add field, target kept
            focusAddField()
        case (53, []) where isSearching:                          // Esc ends the search (S-032)
            endSearch()
        default:
            return startTyping(event, mods: mods)
        }
        return true
    }

    // MARK: S-034 Type to add

    /// A key that types a character in the rows moves the cursor to the
    /// field above the tree and the character goes into it: «Новая задача»
    /// (the selection stays, so it names where the task goes, S-013) or,
    /// during ⌘F, «Поиск в задачах». Returns false when the field has the
    /// cursor now, so the panel hands it the same key press: the field
    /// editor types what the key types, in the person's layout.
    private func startTyping(_ event: NSEvent, mods: NSEvent.ModifierFlags) -> Bool {
        guard TypeToAdd.startsTyping(characters: event.characters, command: mods.contains(.command),
                                     control: mods.contains(.control)) else { return false }
        focusAddField()
        guard let window, let editor = window.firstResponder as? NSTextView else { return true }
        // After what the field already holds, not over it.
        editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0)
        return false
    }

    /// ⌘ shortcuts in the whole panel (S-007, S-008, S-011). The menus show the same keys.
    func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        // Any other ⌘ command closes «Сочетания клавиш» first, so it acts on what is shown.
        if showsShortcuts, mods.contains(.command), event.keyCode != 44 { hideShortcuts() }
        switch (event.keyCode, mods) {
        case (18, [.command]): show(.tasks); return true          // ⌘1, by key position
        case (19, [.command]): show(.history); return true        // ⌘2
        case (40, [.command]) where page == .tasks:               // ⌘K, by key position (S-043)
            clearDone()
            return true
        case (3, [.command]):                                     // ⌘F, by key position (S-032)
            if showsShortcuts { hideShortcuts() }
            beginSearch()
            return true
        case (44, [.command]): toggleShortcuts(); return true     // ⌘/, by key position (S-033)
        case (15, [.command]) where page == .history:             // ⌘R
            restoreSelected()
            return true
        case (18, [.command, .option]) where page == .history: history.filter = .all; return true          // ⌥⌘1
        case (19, [.command, .option]) where page == .history: history.filter = .completed; return true    // ⌥⌘2
        case (20, [.command, .option]) where page == .history: history.filter = .deleted; return true      // ⌥⌘3
        case (51, [.command, .shift]) where page == .history:     // ⇧⌘⌫, as «Очистить Корзину» in Finder (S-031)
            confirmClearHistory()
            return true
        case (2, [.command, .shift]) where page == .tasks && selectedDueDate != nil:   // ⇧⌘D, by key position (S-060)
            clearDueDate()
            return true
        case (8, [.command, .shift]) where page == .tasks && !selectedPhones.isEmpty:  // ⇧⌘C, by key position (S-062)
            if let first = selectedPhones.first { copyPhone(first.text) }
            return true
        default: break
        }
        switch (key, mods) {
        case ("z", [.command]) where editing == nil: undo()
        case ("z", [.command, .shift]) where editing == nil: redo()
        case ("n", [.command, .shift]) where page == .tasks: newProjectCommand()
        case ("q", [.command]): quit()
        case (",", [.command]): showSettings()
        default: return false
        }
        return true
    }

    func showSettings() {
        openSettings?()
    }

    func announce(_ text: String) {
        guard let element = window ?? NSApp.windows.first else { return }
        NSAccessibility.post(element: element, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
