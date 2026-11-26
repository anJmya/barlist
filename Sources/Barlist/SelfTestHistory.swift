import AppKit
import BarlistKit
import SwiftData

/// Self-test steps for M3, History (S-020 to S-024).
extension SelfTest {
    static func historyChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let history = tasks.history
        let store = tasks.store
        let button = delegate.statusItem.item.button
        func open() async {
            if panel.isVisible { controller.close() }
            try? await Task.sleep(for: .seconds(0.4))
            button?.performClick(nil)
            try? await Task.sleep(for: .seconds(0.3))
            _ = await waitForKey(panel)
        }

        // S-020
        await open()
        check("S-020 the panel opens on «Задачи»", tasks.page == .tasks)
        let switcher = panel.contentView.flatMap { findView(NSSegmentedControl.self, in: $0) }
        check("S-020 a «Задачи / История» switcher sits at the top of the panel",
              switcher.map { control in (0..<control.segmentCount).map { control.label(forSegment: $0) ?? "" } } == ["Задачи", "История"]
              && switcher.map { $0.convert($0.bounds, to: nil).maxY > panel.frame.height - 60 } == true)
        let done = store.add("История: выполненная")
        let gone = store.add("История: удалённая")
        if let done { store.setCompleted(done.uid, true) }
        if let gone { store.delete(gone.uid) }
        tasks.endGracePeriods()
        commandKey("2", code: 19, in: panel)
        await waitUntil { switcher?.selectedSegment == 1 }
        check("S-020 ⌘2 shows the History page", tasks.page == .history && switcher?.selectedSegment == 1
              && panel.contentView.flatMap { findView(TreeOutlineView.self, in: $0) } == nil)
        check("S-020 newest first: the deleted task, then the done one, under «Сегодня»",
              history.rows.prefix(2).map(\.taskUID) == [gone?.uid, done?.uid].compactMap { $0 }
              && history.rows.prefix(2).map(\.kind) == [.deleted, .completed] && history.days.first?.title == "Сегодня",
              "\(history.rows.prefix(2).map(\.title))")
        check("S-020 a line keeps the project path as text («Входящие» for none)",
              history.rows.first.map { History.shownPath($0.projectPath) } == "Входящие")
        press(.down, in: panel)
        check("S-020 ↓ selects the first line", history.selection == history.rows.first?.id)
        press(.down, in: panel)
        check("S-020 the next ↓ selects the second line", history.selection == history.rows.dropFirst().first?.id)
        let menu = FooterMenu.make(for: tasks).items.filter { !$0.isSeparatorItem }.map(\.title)
        check("S-020 the «…» menu on History keeps Отменить, Повторить, Настройки…, Завершить Barlist",
              menu.contains("Настройки…") && menu.last == "Завершить Barlist" && menu.contains { $0.hasPrefix("Отменить") }, "\(menu)")
        commandKey("1", code: 18, in: panel)
        await waitUntil { panel.contentView.flatMap { findView(TreeOutlineView.self, in: $0) } != nil }
        check("S-020 ⌘1 goes back to «Задачи», the tree on screen", tasks.page == .tasks && switcher?.selectedSegment == 0
              && panel.contentView.flatMap { findView(TreeOutlineView.self, in: $0) } != nil)
        tasks.show(.history)
        await open()
        check("S-020 the panel opens on «Задачи» again after closing on History", tasks.page == .tasks)

        controller.close()
        await filterChecks(delegate)
    }

    // MARK: S-021

    private static func filterChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let history = tasks.history
        func open() async {
            if panel.isVisible { controller.close() }
            try? await Task.sleep(for: .seconds(0.4))
            delegate.statusItem.item.button?.performClick(nil)
            try? await Task.sleep(for: .seconds(0.3))
            _ = await waitForKey(panel)
        }
        func filterControl() -> NSSegmentedControl? {
            guard let content = panel.contentView else { return nil }
            return allViews(NSSegmentedControl.self, in: content).first { $0.segmentCount == 3 }
        }

        await open()
        commandKey("2", code: 19, in: panel)
        await waitUntil { filterControl() != nil }
        let control = filterControl()
        check("S-021 «Все / Выполненные / Удалённые» above the History list",
              control.map { c in (0..<c.segmentCount).map { c.label(forSegment: $0) ?? "" } } == ["Все", "Выполненные", "Удалённые"]
              && control?.selectedSegment == 0)
        // A click on «Удалённые», through the control's own action.
        control?.selectedSegment = 2
        if let control, let action = control.action { NSApp.sendAction(action, to: control.target, from: control) }
        await waitUntil { history.filter == .deleted }
        check("S-021 «Удалённые» shows only deleted lines", history.filter == .deleted && !history.rows.isEmpty
              && history.rows.allSatisfy(\.isDeleted) && history.rows.count == history.entries.filter(\.isDeleted).count)
        // S-031: the filter from the keyboard, ⌥⌘2 and ⌥⌘3, also in the «…» menu.
        commandKey("2", code: 19, option: true, in: panel)
        check("S-021 «Выполненные» shows only done lines", !history.rows.isEmpty && history.rows.allSatisfy { $0.kind == .completed })
        await waitUntil { filterControl()?.selectedSegment == 1 }
        check("S-031 ⌥⌘2 picks «Выполненные», and the control follows", history.filter == .completed && filterControl()?.selectedSegment == 1)
        let filterItems = FooterMenu.make(for: tasks).items.filter { $0.keyEquivalentModifierMask == [.command, .option] }
        check("S-031 the History «…» menu has «Все» ⌥⌘1, «Выполненные» ⌥⌘2, «Удалённые» ⌥⌘3, the current one ticked",
              filterItems.map(\.title) == ["Все", "Выполненные", "Удалённые"] && filterItems.map(\.keyEquivalent) == ["1", "2", "3"]
              && filterItems.map(\.state) == [.off, .on, .off])
        commandKey("3", code: 20, option: true, in: panel)
        check("S-031 ⌥⌘3 picks «Удалённые»", history.filter == .deleted)
        await open()
        commandKey("2", code: 19, in: panel)
        await waitUntil { filterControl() != nil }
        await waitUntil { filterControl()?.selectedSegment == 2 }
        check("S-021 the filter is remembered until the next open", history.filter == .deleted && filterControl()?.selectedSegment == 2
              && history.rows.allSatisfy(\.isDeleted))
        history.filter = .all
        controller.close()
        await restoreChecks(delegate)
    }

    // MARK: S-022

    private static func restoreChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let history = tasks.history
        let store = tasks.store
        func open() async {
            if panel.isVisible { controller.close() }
            try? await Task.sleep(for: .seconds(0.4))
            delegate.statusItem.item.button?.performClick(nil)
            try? await Task.sleep(for: .seconds(0.3))
            _ = await waitForKey(panel)
        }
        func restoredEvents(_ uid: UUID) -> Int {
            ((try? store.context.fetch(FetchDescriptor<TaskEvent>())) ?? []).filter { $0.kind == .restored && $0.taskUID == uid }.count
        }
        // ↓ and ↑ are checked in S-020 and S-023; here the line is picked directly.
        func selectLine(of uid: UUID) { history.select(task: uid) }

        // A task three levels down, in a project that is then deleted.
        let trip = store.beginNewProject(in: nil)
        store.finishNewProject(trip.uid, title: "Поездка")
        let city = store.beginNewProject(in: trip.uid)
        store.finishNewProject(city.uid, title: "Тбилиси")
        guard let tickets = store.add("Купить билеты", to: city), let hotel = store.add("Найти жильё", to: city),
              let first = store.add("Узнать про визу", to: city) else {
            check("S-022 setup: three tasks in Поездка › Тбилиси", false)
            return
        }
        let before = tasks.tree.children(of: .project(city.uid))
        store.deleteProject(trip.uid)
        await open()
        commandKey("2", code: 19, in: panel)
        await waitUntil { tasks.page == .history }
        selectLine(of: hotel.uid)
        let neighbor = history.rows.firstIndex { $0.taskUID == hotel.uid }.flatMap { history.rows.indices.contains($0 + 1) ? history.rows[$0 + 1].id : nil }
        let item = FooterMenu.make(for: tasks).items.first { $0.title == "Восстановить" }
        check("S-022 «Восстановить» (⌘R) is in the «…» menu, on for the selected line",
              history.selectedEntry?.taskUID == hotel.uid && item?.isEnabled == true && item?.keyEquivalent == "r"
              && item?.keyEquivalentModifierMask == [.command],
              "page \(tasks.page) selected \(history.selectedEntry?.title ?? "-") rows \(history.rows.map(\.title)) responder \(panel.firstResponder.map { String(describing: type(of: $0)) } ?? "-")")
        commandKey("r", code: 15, in: panel)
        await waitUntil { !history.rows.contains { $0.taskUID == hotel.uid } }
        check("S-022 ⌘R restores the task: open again, a restored event, its line leaves History",
              hotel.isOpen && restoredEvents(hotel.uid) == 1 && !history.rows.contains { $0.taskUID == hotel.uid }
              && tickets.deletedAt != nil && first.deletedAt != nil)
        check("S-022 the deleted project comes back with its parent", trip.deletedAt == nil && city.deletedAt == nil)
        check("S-022 the neighbor line is selected", neighbor == nil || history.selection == neighbor)
        check("S-007 the menu says «Отменить восстановление»", tasks.undoManager.undoMenuItemTitle == "Отменить восстановление")
        commandKey("z", code: 6, in: panel)
        await waitUntil { history.rows.contains { $0.taskUID == hotel.uid } }
        check("S-022 ⌘Z puts the task and its projects back in History, its line selected",
              hotel.deletedAt != nil && trip.deletedAt != nil && city.deletedAt != nil && restoredEvents(hotel.uid) == 0
              && history.selectedEntry?.taskUID == hotel.uid)
        commandKey("z", code: 6, shift: true, in: panel)
        check("S-007 ⇧⌘Z restores it again", hotel.isOpen && trip.deletedAt == nil)
        // The other two from the footer menu, one at a time.
        for uid in [tickets.uid, first.uid] {
            selectLine(of: uid)
            let restore = FooterMenu.make(for: tasks).items.first { $0.title == "Восстановить" }
            if let restore, let action = restore.action { NSApp.sendAction(action, to: restore.target, from: restore) }
        }
        check("S-022 «Восстановить» in the «…» menu restores the selected line", tickets.isOpen && first.isOpen)
        commandKey("1", code: 18, in: panel)
        await waitUntil { panel.contentView.flatMap { findView(TreeOutlineView.self, in: $0) } != nil }
        check("S-022 the restored tasks are in the tree at their old places, on screen",
              tasks.tree.children(of: .project(city.uid)) == before
              && before.allSatisfy { tasks.visible.contains($0) }, "\(tasks.tree.children(of: .project(city.uid))) vs \(before)")

        // A done task in «Входящие» comes back too.
        if let done = store.add("Выполненная для восстановления") {
            store.setCompleted(done.uid, true)
            tasks.endGracePeriods()
            commandKey("2", code: 19, in: panel)
            selectLine(of: done.uid)
            commandKey("r", code: 15, in: panel)
            check("S-022 a done task restores as open, back in «Входящие»", done.isOpen && done.project == nil
                  && tasks.tree.children(of: .inbox).contains(.task(done.uid)))
        }
        commandKey("1", code: 18, in: panel)
        controller.close()
        await searchChecks(delegate)
    }

    // MARK: S-023

    private static func searchChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let history = tasks.history
        let store = tasks.store
        func open() async {
            if panel.isVisible { controller.close() }
            try? await Task.sleep(for: .seconds(0.4))
            delegate.statusItem.item.button?.performClick(nil)
            try? await Task.sleep(for: .seconds(0.3))
            _ = await waitForKey(panel)
        }
        func editingSearch() -> Bool {
            guard let field = history.searchField else { return false }
            return ((panel.firstResponder as? NSTextView)?.delegate as? NSSearchField) === field
        }
        func clear() {
            history.searchField?.stringValue = ""
            history.query = ""
        }

        let kitchen = store.beginNewProject(in: nil)
        store.finishNewProject(kitchen.uid, title: "Кухня")
        let coffee = store.add("Сварить КОФЕ", to: kitchen)
        let tree = store.add("Ёлочные игрушки")
        for task in [coffee, tree].compactMap({ $0 }) { store.setCompleted(task.uid, true) }
        tasks.endGracePeriods()

        await open()
        commandKey("2", code: 19, in: panel)
        await waitUntil { editingSearch() }
        check("S-023 ⌘2 puts focus in «Поиск в Истории»", editingSearch()
              && history.searchField?.placeholderString == "Поиск в Истории")
        typeText("кофе", into: panel)
        await waitUntil { history.query == "кофе" }
        check("S-023 typing narrows the list, any case", history.query == "кофе" && history.rows.map(\.taskUID) == [coffee?.uid])
        press(.down, in: panel)
        check("S-023 ↓ in the field selects the first line, focus stays in the field",
              history.selection == history.rows.first?.id && editingSearch())
        clear()
        typeText("елочные", into: panel)
        await waitUntil { history.query == "елочные" }
        check("S-023 «е» finds «ё»", history.rows.map(\.taskUID) == [tree?.uid])
        clear()
        typeText("кухня", into: panel)
        await waitUntil { history.query == "кухня" }
        check("S-023 the project path is searched too", history.rows.map(\.taskUID) == [coffee?.uid])
        clear()
        typeText("Отпуск", into: panel)
        await waitUntil { history.query == "Отпуск" }
        let empty = history.emptyState
        check("S-023 no match says «Ничего не найдено» with the query", history.rows.isEmpty
              && empty.title == "Ничего не найдено" && empty.text == "Нет задач по запросу «Отпуск»")
        press(.escape, in: panel)
        await waitUntil { history.query.isEmpty }
        check("S-023 Esc clears the search and keeps the panel open", history.query.isEmpty && panel.isVisible
              && history.searchField?.stringValue == "" && history.rows.count == history.entries.count)
        press(.escape, in: panel)
        check("S-023 the second Esc closes the panel", !panel.isVisible)
        await open()
        typeText("x", into: panel)
        commandKey("2", code: 19, in: panel)
        await waitUntil { editingSearch() }
        check("S-023 the search starts empty on the next open", history.query.isEmpty && history.searchField?.stringValue == "")
        commandKey("1", code: 18, in: panel)
        tasks.addField?.stringValue = ""
        controller.close()
        await clearChecks(delegate)
    }

    // MARK: S-024

    private static func clearChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let history = tasks.history
        let store = tasks.store
        func open() async {
            if panel.isVisible { controller.close() }
            try? await Task.sleep(for: .seconds(0.4))
            delegate.statusItem.item.button?.performClick(nil)
            try? await Task.sleep(for: .seconds(0.3))
            _ = await waitForKey(panel)
        }
        func clearItem() -> NSMenuItem? { FooterMenu.make(for: tasks).items.first { $0.title == "Очистить Историю…" } }
        func run(_ item: NSMenuItem?) {
            if let item, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        }
        func allTasks() -> [TaskItem] { (try? store.context.fetch(FetchDescriptor<TaskItem>())) ?? [] }
        func events(of uids: Set<UUID>) -> Int {
            ((try? store.context.fetch(FetchDescriptor<TaskEvent>())) ?? []).filter { $0.taskUID.map(uids.contains) == true }.count
        }

        await open()
        check("S-024 «Очистить Историю…» is not in the «…» menu on «Задачи»", clearItem() == nil)
        commandKey("2", code: 19, in: panel)
        await waitUntil { tasks.page == .history }
        let counts = store.clearHistoryCounts()
        let deletedUIDs = Set(allTasks().filter { $0.deletedAt != nil }.map(\.uid))
        let doneUIDs = Set(allTasks().filter { $0.deletedAt == nil && $0.completedAt != nil }.map(\.uid))
        check("S-024 S-031 «Очистить Историю…» is in the «…» menu on History, with ⇧⌘⌫",
              clearItem()?.isEnabled == true && clearItem()?.keyEquivalent == "\u{8}"
              && clearItem()?.keyEquivalentModifierMask == [.command, .shift] && counts.deleted > 1 && counts.completed > 1,
              "\(counts)")
        run(clearItem())
        await waitUntil { panel.attachedSheet != nil }
        let dialog = tasks.clearDialog
        check("S-024 a confirmation dialog opens on the panel, which stays open", panel.attachedSheet != nil && panel.isVisible
              && dialog != nil, "sheet \(panel.attachedSheet != nil) visible \(panel.isVisible) closed by \(panel.lastDismissReason)")
        check("S-024 it names the count and says it cannot be undone",
              dialog?.alert.messageText == "Очистить Историю?"
              && dialog?.alert.informativeText == "\(ClearHistoryDialog.erased(counts.deleted)). Это нельзя отменить."
              && dialog?.alert.informativeText.contains("\(counts.deleted) задач") == true,
              dialog?.alert.informativeText ?? "-")
        check("S-024 «Очистить» is destructive and has no Return; «Отменить» has Esc",
              dialog?.clearButton.title == "Очистить" && dialog?.clearButton.hasDestructiveAction == true
              && dialog?.clearButton.keyEquivalent == "" && dialog?.cancelButton.title == "Отменить"
              && dialog?.cancelButton.keyEquivalent == "\u{1b}")
        dialog?.alert.suppressionButton?.performClick(nil)
        check("S-024 «И выполненные (N)» adds the done tasks to the count",
              dialog?.alert.suppressionButton?.title == "И выполненные (\(counts.completed))"
              && dialog?.alert.informativeText == "\(ClearHistoryDialog.erased(counts.deleted + counts.completed)). Это нельзя отменить.")
        dialog?.alert.suppressionButton?.performClick(nil)
        dialog?.cancelButton.performClick(nil)
        await waitUntil { panel.attachedSheet == nil }
        check("S-024 «Отменить» closes the dialog and erases nothing", panel.attachedSheet == nil && panel.isVisible
              && store.clearHistoryCounts() == counts && tasks.clearDialog == nil)
        check("S-024 plural forms: 1 задача, 3 задачи, 5 задач, 21 задача, 12 задач",
              [1, 3, 5, 21, 12].map(ClearHistoryDialog.erased) == ["1 задача будет стёрта навсегда", "3 задачи будут стёрты навсегда",
                                                                    "5 задач будут стёрты навсегда", "21 задача будет стёрта навсегда",
                                                                    "12 задач будут стёрты навсегда"])

        // S-031: the same dialog from the keyboard.
        commandKey("\u{7f}", code: 51, shift: true, in: panel)
        await waitUntil { panel.attachedSheet != nil }
        check("S-031 ⇧⌘⌫ on History opens «Очистить Историю?»", tasks.clearDialog != nil && panel.attachedSheet != nil)
        tasks.clearDialog?.clearButton.performClick(nil)
        await waitUntil { panel.attachedSheet == nil }
        check("S-024 «Очистить» erases deleted tasks and their events; done ones stay",
              store.clearHistoryCounts() == (deleted: 0, completed: counts.completed)
              && deletedUIDs.allSatisfy { store.task($0) == nil } && events(of: deletedUIDs) == 0
              && doneUIDs.allSatisfy { store.task($0) != nil } && !history.rows.isEmpty && history.rows.allSatisfy { $0.kind == .completed })
        check("S-024 it cannot be undone", !tasks.undoManager.canUndo && !tasks.undoManager.canRedo)
        check("S-024 the panel stays open, on History", panel.isVisible && tasks.page == .history,
              "closed by \(panel.lastDismissReason)")
        controller.close()
    }

    static func allViews<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { allViews(type, in: $0) }
    }

    /// ⌘ and a key, by key position (digits and letters in any layout).
    static func commandKey(_ key: String, code: UInt16, shift: Bool = false, option: Bool = false, in window: NSWindow) {
        var flags: NSEvent.ModifierFlags = shift ? [.command, .shift] : [.command]
        if option { flags.insert(.option) }
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, characters: key,
                                           charactersIgnoringModifiers: key, isARepeat: false, keyCode: code) else { return }
        if window.isKeyWindow { NSApp.sendEvent(event) } else { _ = window.performKeyEquivalent(with: event) }
    }

    static func findView<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for subview in view.subviews { if let match = findView(type, in: subview) { return match } }
        return nil
    }
}
