import AppKit
import BarlistKit
import Carbon

/// Self-test steps for M4 Speed on the Tasks page: arrows between the add
/// field and the tree (S-031), typing in the tree goes to the field (S-034).
extension SelfTest {
    static func openPanel(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        await closePanel(controller)
        delegate.statusItem.item.button?.performClick(nil)
        await waitUntil { panel.isVisible }
        _ = await waitForKey(panel)
        // Open is ready when «Новая задача» has the cursor: after a search the
        // field comes back on SwiftUI's next update, and focus follows it.
        await waitUntil { fieldEditorOwner(panel) === delegate.tasks.addField }
    }

    /// Closes the panel and waits out the status item's guard against a
    /// reopen right after the panel closed by itself (PanelController).
    static func closePanel(_ controller: PanelController) async {
        if controller.panel.isVisible { controller.close() }
        await waitUntil { !controller.panel.isVisible }
        let left = 0.35 - Date.now.timeIntervalSince(controller.lastAutoClose)
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
    }

    static func fieldEditorOwner(_ panel: NSWindow) -> NSTextField? {
        (panel.firstResponder as? NSTextView)?.delegate as? NSTextField
    }

    // MARK: S-031, S-034

    static func keyboardChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        let workProject = store.beginNewProject(in: nil)
        _ = store.finishNewProject(workProject.uid, title: "Работа")
        let report = store.add("Отчёт за квартал", to: store.project(workProject.uid))
        store.setExpanded([workProject.uid], true)
        let work = TreeItem.project(workProject.uid)
        tasks.setExpanded(.inbox, false)
        func selected() -> String { tasks.selection.map(tasks.title(of:)) ?? "nil" }
        func titles(in uid: UUID) -> [String] { (store.project(uid)?.tasks ?? []).filter(\.isOpen).map(\.title) }

        await openPanel(delegate)
        press(.down, in: panel)
        check("S-031 ↓ from the add field selects the first row", tasks.selection == .inbox && !(panel.firstResponder is NSText))
        press(.up, in: panel)
        check("S-031 ↑ on the first row goes back to the add field, nothing selected",
              tasks.selection == nil && fieldEditorOwner(panel) === tasks.addField)

        // S-034: ↓ to «Работа», then type «Позвонить», the first letter as a real key on the Russian layout.
        var downs = 0
        while tasks.selection != work && downs < 40 { press(.down, in: panel); downs += 1 }
        check("S-034 ↓ walks the tree to «Работа»", tasks.selection == work && !(panel.firstResponder is NSText), "\(downs) presses, at \(selected())")
        let firstRu = typeKey(code: 5, layout: "com.apple.keylayout.Russian", shift: true, into: panel)
        typeText("озвонить", into: panel)
        await waitUntil { placeholder(tasks.addField) == "Добавить в Работа" }
        check("S-034 typing in the tree moves the cursor to «Новая задача» with every letter, the first one too",
              fieldEditorOwner(panel) === tasks.addField && tasks.addField?.stringValue == "Позвонить",
              "first key «\(firstRu ?? "no Russian layout")», field «\(tasks.addField?.stringValue ?? "nil")»")
        check("S-034 the selection stays on «Работа» and the field names it (letters no longer jump between rows, S-031 type-select is off)",
              tasks.selection == work && placeholder(tasks.addField) == "Добавить в Работа", "at \(selected()), «\(placeholder(tasks.addField) ?? "nil")»")
        press(.return, in: panel)
        await waitUntil { placeholder(tasks.addField) == "Добавить в Работа" && fieldEditorOwner(panel) === tasks.addField }
        check("S-034 Return adds it into «Работа», the cursor stays in the field, the target too",
              titles(in: workProject.uid).contains("Позвонить") && tasks.addField?.stringValue == ""
              && fieldEditorOwner(panel) === tasks.addField && tasks.selection == work && placeholder(tasks.addField) == "Добавить в Работа",
              "\(titles(in: workProject.uid)), at \(selected())")

        // The key the layout puts there, with and without Shift.
        tasks.select(work)
        let lowerRu = typeKey(code: 5, layout: "com.apple.keylayout.Russian", shift: false, into: panel)
        tasks.addField?.stringValue = ""
        tasks.select(work)
        let upperUS = typeKey(code: 5, layout: "com.apple.keylayout.US", shift: true, into: panel)
        let afterUpper = tasks.addField?.stringValue
        tasks.addField?.stringValue = ""
        tasks.select(work)
        let lowerUS = typeKey(code: 5, layout: "com.apple.keylayout.US", shift: false, into: panel)
        let afterLower = tasks.addField?.stringValue
        check("S-034 the first letter is the one on the key in the layout, with Shift: Russian «П» «п», English «G» «g»",
              firstRu == "П" && lowerRu == "п" && upperUS == "G" && lowerUS == "g" && afterUpper == "G" && afterLower == "g",
              "\([firstRu, lowerRu, upperUS, lowerUS, afterUpper, afterLower].map { $0 ?? "nil" })")
        tasks.addField?.stringValue = ""

        // A selected task: typing goes to the field, the task to that task's project (S-013).
        if let report {
            tasks.select(task: report.uid)
            typeText("Купить", into: panel)
            check("S-034 with a task selected typing goes to the field, its project is the target",
                  fieldEditorOwner(panel) === tasks.addField && tasks.addField?.stringValue == "Купить"
                  && tasks.selection == .task(report.uid) && tasks.addTarget?.uid == workProject.uid, "at \(selected())")
            press(.return, in: panel)
            check("S-034 and Return adds it into that project", titles(in: workProject.uid).contains("Купить"))
            tasks.select(task: report.uid)
            press(.space, in: panel)
            let completed = store.task(report.uid)?.completedAt != nil
            check("S-034 Space on a task still marks it done, nothing reaches the field", completed && tasks.addField?.stringValue == "")
            if completed { tasks.toggleComplete(report.uid) }
        }

        // Renaming: letters go to the rename field, as before.
        tasks.select(work)
        press(.return, in: panel)
        await waitUntil { tasks.editing == work && fieldEditorOwner(panel) != nil && fieldEditorOwner(panel) !== tasks.addField }
        typeText("Р", into: panel)
        check("S-034 while a project is renamed, letters go to its rename field",
              tasks.editing == work && fieldEditorOwner(panel) !== tasks.addField && fieldEditorOwner(panel)?.stringValue == "Р"
              && tasks.addField?.stringValue == "", "editing \(tasks.editing.map(tasks.title(of:)) ?? "nil")")
        press(.escape, in: panel)
        await waitUntil { tasks.editing == nil }
        check("S-034 Esc ends the rename, the name kept", tasks.editing == nil && store.project(workProject.uid)?.title == "Работа")

        tasks.select(work)
        press(.tab, in: panel)
        check("S-031 Tab goes back to the add field", fieldEditorOwner(panel) === tasks.addField)

        // During ⌘F typing in the rows goes to «Поиск в задачах».
        commandKey("f", code: 3, in: panel)
        await waitUntil { fieldEditorOwner(panel) === tasks.searchField && tasks.searchField != nil }
        typeText("раб", into: panel)
        await waitUntil { tasks.searchQuery == "раб" }
        press(.down, in: panel)
        let inRows = tasks.selection != nil && !(panel.firstResponder is NSText)
        typeText("о", into: panel)
        await waitUntil { tasks.searchQuery == "рабо" }
        check("S-034 during ⌘F typing in the rows goes to «Поиск в задачах», not «Новая задача»",
              inRows && tasks.isSearching && tasks.searchQuery == "рабо" && fieldEditorOwner(panel) === tasks.searchField,
              "rows \(inRows), query «\(tasks.searchQuery)»")
        press(.escape, in: panel)
        await waitUntil { !tasks.isSearching }

        // On History typing in the lines goes to «Поиск в Истории».
        commandKey("2", code: 19, in: panel)
        func inHistorySearch() -> Bool {
            tasks.history.searchField != nil && (panel.firstResponder as? NSTextView)?.delegate === tasks.history.searchField
        }
        await waitUntil { tasks.page == .history && inHistorySearch() }
        panel.makeFirstResponder(nil)
        press(.down, in: panel)
        let lineSelected = tasks.history.selection != nil
        typeText("ю", into: panel)
        await waitUntil { tasks.history.query == "ю" }
        check("S-034 on History typing in the lines goes to «Поиск в Истории»",
              inHistorySearch() && tasks.history.query == "ю", "line selected \(lineSelected), query «\(tasks.history.query)»")
        tasks.history.query = ""
        tasks.history.searchField?.stringValue = ""
        controller.close()
    }

    /// A key press as the keyboard sends it with `layout` (a TIS input source
    /// id) selected: the characters come from that layout's key map. Returns
    /// them, or nil when the layout is not on this Mac.
    @discardableResult
    static func typeKey(code: UInt16, layout: String, shift: Bool, into window: NSWindow) -> String? {
        guard let characters = layoutCharacters(code: code, layout: layout, shift: shift),
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? [.shift] : [],
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                           context: nil, characters: characters,
                                           charactersIgnoringModifiers: layoutCharacters(code: code, layout: layout, shift: false) ?? characters,
                                           isARepeat: false, keyCode: code) else { return nil }
        if window.isKeyWindow { NSApp.sendEvent(event) } else { window.sendEvent(event) }
        return characters
    }

    private static func layoutCharacters(code: UInt16, layout: String, shift: Bool) -> String? {
        let filter = [kTISPropertyInputSourceID as String: layout] as CFDictionary
        guard let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
              let source = sources.first, let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { buffer -> String? in
            guard let layoutData = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeys: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            let modifiers: UInt32 = shift ? UInt32(shiftKey >> 8) & 0xFF : 0
            let status = UCKeyTranslate(layoutData, code, UInt16(kUCKeyActionDown), modifiers, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, characters.count, &length, &characters)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: characters, count: length)
        }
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
        let wanted = ["↑", "↓", "←", "→", "⌥", "Return", "Пробел", "⌘⌫", "⌘]", "⌘[", "⌘↑", "⌘↓", "⌘Z", "⌘F", "⌘1", "⌘2", "Esc", "⌘/", "⌘R"]
        check("S-033 ⌘/ shows «Сочетания клавиш» in place of the page, no field keeps the keyboard",
              tasks.showsShortcuts && panel.isVisible && !(panel.firstResponder is NSText) && panel.attachedSheet == nil)
        check("S-033 the list has ↑↓ ←→, ⌥, Return, Пробел, ⌘⌫, ⌘] ⌘[, ⌘↑ ⌘↓, ⌘Z, ⌘F, ⌘1 ⌘2, Esc, ⌘/ and ⌘R",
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
