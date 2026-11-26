import AppKit
import BarlistKit

/// Self-test steps for M4 Speed on the Tasks page: arrows between the add
/// field and the tree, type-select (S-031).
extension SelfTest {
    static func openPanel(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        if panel.isVisible { controller.close() }
        try? await Task.sleep(for: .seconds(0.4))
        delegate.statusItem.item.button?.performClick(nil)
        try? await Task.sleep(for: .seconds(0.3))
        _ = await waitForKey(panel)
    }

    static func fieldEditorOwner(_ panel: NSWindow) -> NSTextField? {
        (panel.firstResponder as? NSTextView)?.delegate as? NSTextField
    }

    // MARK: S-031

    static func keyboardChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        let brush = store.add("Щётка зубная")
        let sorrel = store.add("Щавель")
        let wardrobe = store.beginNewProject(in: nil)
        _ = store.finishNewProject(wardrobe.uid, title: "Шкаф")
        tasks.setExpanded(.inbox, true)

        await openPanel(delegate)
        press(.down, in: panel)
        check("S-031 ↓ from the add field selects the first row", tasks.selection == .inbox && !(panel.firstResponder is NSText))
        press(.up, in: panel)
        check("S-031 ↑ on the first row goes back to the add field, nothing selected",
              tasks.selection == nil && fieldEditorOwner(panel) === tasks.addField)
        press(.down, in: panel)
        typeText("щ", into: panel)
        check("S-031 a letter in the tree selects the first row below that starts with it",
              sorrel.map { tasks.selection == .task($0.uid) } == true, "\(tasks.selection.map(tasks.title(of:)) ?? "nil")")
        typeText("ё", into: panel)
        check("S-031 letters typed together narrow it, «ё» as typed", brush.map { tasks.selection == .task($0.uid) } == true,
              "\(tasks.selection.map(tasks.title(of:)) ?? "nil")")
        try? await Task.sleep(for: .seconds(1.2))
        typeText("Ш", into: panel)
        check("S-031 after a pause a new letter starts again, ignoring case", tasks.selection == .project(wardrobe.uid),
              "\(tasks.selection.map(tasks.title(of:)) ?? "nil")")
        typeText("я", into: panel)
        check("S-031 no match keeps the selection; the letters never reach the add field",
              tasks.selection == .project(wardrobe.uid) && tasks.addField?.stringValue == "")
        try? await Task.sleep(for: .seconds(1.2))
        typeText("щ", into: panel)
        press(.space, in: panel)
        let completed = sorrel.map { store.task($0.uid)?.completedAt != nil } == true
        check("S-031 Space after type-select still marks the task done", completed)
        if completed, let sorrel { tasks.toggleComplete(sorrel.uid) }
        press(.tab, in: panel)
        check("S-031 Tab goes back to the add field", fieldEditorOwner(panel) === tasks.addField)
        controller.close()
    }

    // MARK: S-032

    static func taskSearchChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        // A small tree of its own: Гараж › Полки › «Купить саморезы», and «Покрасить ворота» in Гараж.
        let garage = store.beginNewProject(in: nil)
        _ = store.finishNewProject(garage.uid, title: "Гараж")
        let shelves = store.beginNewProject(in: garage.uid)
        _ = store.finishNewProject(shelves.uid, title: "Полки")
        let screws = store.add("Купить саморезы", to: shelves)
        let gate = store.add("Покрасить ворота", to: garage)
        // Before the search: Гараж open, Полки closed, «Входящие» open.
        store.setExpanded([garage.uid], true)
        store.setExpanded([shelves.uid], false)
        tasks.setExpanded(.inbox, true)
        let garageItem = TreeItem.project(garage.uid), shelvesItem = TreeItem.project(shelves.uid)
        func expansion() -> [Bool] { [tasks.isExpanded(.inbox), tasks.isExpanded(garageItem), tasks.isExpanded(shelvesItem)] }
        let before = expansion()
        let visibleBefore = tasks.visible

        await openPanel(delegate)
        commandKey("f", code: 3, in: panel)
        await waitUntil { tasks.searchField != nil && fieldEditorOwner(panel) === tasks.searchField }
        check("S-032 ⌘F puts «Поиск в задачах» in the place of «Новая задача», the cursor in it",
              tasks.isSearching && fieldEditorOwner(panel) === tasks.searchField
              && tasks.searchField?.placeholderString == "Поиск в задачах" && tasks.searchField?.accessibilityLabel() == "Поиск в задачах")
        typeText("САМОРЕЗ", into: panel)
        await waitUntil { tasks.searchQuery == "САМОРЕЗ" }
        check("S-032 typing narrows the tree to the match, its projects shown and open",
              screws.map { tasks.visible == [garageItem, shelvesItem, .task($0.uid)] } == true
              && tasks.isExpanded(shelvesItem) && store.project(shelves.uid)?.isExpanded == false,
              "\(tasks.visible.map(tasks.title(of:)))")
        press(.down, in: panel)
        check("S-032 ↓ goes from the search field into the rows", tasks.selection == garageItem && !(panel.firstResponder is NSText),
              "selection \(tasks.selection.map(tasks.title(of:)) ?? "nil"), responder \(panel.firstResponder.map { "\(type(of: $0))" } ?? "nil"), visible \(panel.isVisible) key \(panel.isKeyWindow) \(panel.lastDismissReason)")
        press(.left, in: panel)
        check("S-032 ← closes a project only for the search", !tasks.isExpanded(garageItem) && store.project(garage.uid)?.isExpanded == true
              && tasks.visible == [garageItem])
        check("S-032 moves are off while the tree is narrowed", !tasks.canMoveSelected(.down) && !tasks.canMoveSelected(.intoProjectAbove))
        press(.escape, in: panel)
        await waitUntil { !tasks.isSearching && fieldEditorOwner(panel) === tasks.addField }
        check("S-032 Esc in the rows ends the search: the whole tree, open and closed as before, the cursor in «Новая задача»",
              !tasks.isSearching && tasks.searchQuery.isEmpty && expansion() == before && tasks.visible == visibleBefore
              && fieldEditorOwner(panel) === tasks.addField && panel.isVisible,
              "\(expansion()) vs \(before)")

        tasks.beginSearch()
        await waitUntil { fieldEditorOwner(panel) === tasks.searchField }
        typeText("гараж ворота", into: panel)
        await waitUntil { tasks.searchQuery == "гараж ворота" }
        check("S-032 every word counts, in the title or the projects above it",
              gate.map { tasks.visible == [garageItem, .task($0.uid)] } == true,
              "searching \(tasks.isSearching) query «\(tasks.searchQuery)» field «\(tasks.searchField?.stringValue ?? "nil")» add «\(tasks.addField?.stringValue ?? "nil")» owner \(fieldEditorOwner(panel).map { "\(type(of: $0))" } ?? "nil") \(tasks.visible.count) rows, visible \(panel.isVisible) \(panel.lastDismissReason)")
        tasks.searchField?.stringValue = ""
        typeText("ёжик в тумане", into: panel)
        await waitUntil { tasks.searchQuery == "ёжик в тумане" }
        check("S-032 nothing found leaves no rows (the page says «Ничего не найдено»)", tasks.isFiltering && tasks.visible.isEmpty)
        press(.escape, in: panel)
        await waitUntil { fieldEditorOwner(panel) === tasks.addField }
        check("S-032 Esc in the search field ends the search and keeps the panel open",
              !tasks.isSearching && expansion() == before && panel.isVisible && fieldEditorOwner(panel) === tasks.addField)
        let find = FooterMenu.make(for: tasks).items.first { $0.title == "Найти…" }
        check("S-032 «Найти…» (⌘F) is in the «…» menu", find?.keyEquivalent == "f" && find?.keyEquivalentModifierMask == [.command])
        tasks.beginSearch()
        controller.close()
        await openPanel(delegate)
        check("S-032 the panel opens with no search", !tasks.isSearching && fieldEditorOwner(panel) === tasks.addField)
        commandKey("2", code: 19, in: panel)
        func inHistorySearch() -> Bool {
            tasks.history.searchField != nil && (panel.firstResponder as? NSTextView)?.delegate === tasks.history.searchField
        }
        await waitUntil { tasks.page == .history && inHistorySearch() }
        panel.makeFirstResponder(nil)
        commandKey("f", code: 3, in: panel)
        await waitUntil { inHistorySearch() }
        check("S-032 ⌘F on History puts the cursor in «Поиск в Истории»", inHistorySearch() && !tasks.isSearching,
              "responder \(panel.firstResponder.map { "\(type(of: $0))" } ?? "nil") page \(tasks.page)")
        controller.close()
    }

    // MARK: S-033

    static func shortcutListChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        await openPanel(delegate)
        commandKey("/", code: 44, in: panel)
        await waitUntil { tasks.showsShortcuts }
        let keys = ShortcutList.current.flatMap(\.rows).map(\.keys).joined(separator: " ")
        let wanted = ["↑", "↓", "←", "→", "⌥", "Return", "Space", "⌘⌫", "⌘]", "⌘[", "⌘↑", "⌘↓", "⌘Z", "⌘F", "⌘1", "⌘2", "Esc", "⌘/", "⌘R"]
        check("S-033 ⌘/ shows «Сочетания клавиш» in place of the page, no field keeps the keyboard",
              tasks.showsShortcuts && panel.isVisible && !(panel.firstResponder is NSText) && panel.attachedSheet == nil)
        check("S-033 the list has ↑↓ ←→, ⌥, Return, Space, ⌘⌫, ⌘] ⌘[, ⌘↑ ⌘↓, ⌘Z, ⌘F, ⌘1 ⌘2, Esc, ⌘/ and ⌘R",
              wanted.allSatisfy(keys.contains), "missing \(wanted.filter { !keys.contains($0) })")
        let global = GlobalShortcut.current.map(GlobalShortcut.text)
        let opener = ShortcutList.current.first?.rows.first
        check("S-033 the first line is the shortcut that opens Barlist, as Settings has it now",
              global != nil && opener?.keys == global && opener?.note == "Меняется в Настройках", "\(opener?.keys ?? "-") vs \(global ?? "-")")
        check("S-033 with no shortcut set it says «Не задано»",
              ShortcutList.sections(global: nil).first?.rows.first?.keys == "Не задано")
        typeText("ж", into: panel)
        check("S-033 letters do nothing behind the list", tasks.showsShortcuts && tasks.selection == nil && tasks.addField?.stringValue.contains("ж") != true,
              "shown \(tasks.showsShortcuts) selection \(tasks.selection.map(tasks.title(of:)) ?? "nil") field «\(tasks.addField?.stringValue ?? "nil")» \(panel.lastDismissReason)")
        press(.escape, in: panel)
        await waitUntil { fieldEditorOwner(panel) === tasks.addField && tasks.addField != nil }
        check("S-033 Esc goes back to «Задачи», the cursor in «Новая задача», the panel open",
              !tasks.showsShortcuts && panel.isVisible && fieldEditorOwner(panel) === tasks.addField)
        let item = FooterMenu.make(for: tasks).items.first { $0.title == "Сочетания клавиш" }
        check("S-033 «Сочетания клавиш» (⌘/) is in the «…» menu", item?.keyEquivalent == "/" && item?.keyEquivalentModifierMask == [.command])
        commandKey("2", code: 19, in: panel)
        await waitUntil { tasks.page == .history }
        let historyItem = FooterMenu.make(for: tasks).items.first { $0.title == "Сочетания клавиш" }
        if let historyItem, let action = historyItem.action { NSApp.sendAction(action, to: historyItem.target, from: historyItem) }
        check("S-033 the History «…» menu opens it too", tasks.showsShortcuts && tasks.page == .history)
        commandKey("/", code: 44, in: panel)
        await waitUntil { (panel.firstResponder as? NSTextView)?.delegate === tasks.history.searchField }
        check("S-033 ⌘/ again goes back to History, the cursor in «Поиск в Истории»", !tasks.showsShortcuts && tasks.page == .history
              && (panel.firstResponder as? NSTextView)?.delegate === tasks.history.searchField)
        tasks.showShortcuts()
        commandKey("1", code: 18, in: panel)
        check("S-033 ⌘1 closes the list and shows «Задачи»", !tasks.showsShortcuts && tasks.page == .tasks)
        tasks.showShortcuts()
        controller.close()
        await openPanel(delegate)
        check("S-033 the panel opens on the page, not the list", !tasks.showsShortcuts)
        controller.close()
    }
}
