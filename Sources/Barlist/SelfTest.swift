import AppKit
import BarlistKit
import SwiftData

/// Self-test for agents: runs the app's real functions on a test store,
/// prints PASS or FAIL per check, and quits with exit code 0 or 1.
/// tools/selftest.sh runs it. Add a check for every story with logic.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    /// Story ids after --selftest (`tools/selftest.sh S-050 S-053`), or
    /// SELFTEST_ONLY="S-050,S-053": only those check groups run and only
    /// their checks are reported. nil runs everything.
    static let only: Set<String>? = {
        let args = CommandLine.arguments.drop { $0 != "--selftest" }.dropFirst()
        let env = ProcessInfo.processInfo.environment["SELFTEST_ONLY"]?.split(separator: ",").map(String.init) ?? []
        let ids = Set((args + env).map { $0.trimmingCharacters(in: .whitespaces).uppercased() }.filter(isStoryID))
        return ids.isEmpty ? nil : ids
    }()

    /// The story ids of the group running now, for `check`.
    private static var group: Set<String> = []

    nonisolated private static func isStoryID(_ text: String) -> Bool {
        text.count == 5 && text.hasPrefix("S-") && text.dropFirst(2).allSatisfy(\.isNumber)
    }

    /// True when the filter takes one of `ids`; the group's checks follow it.
    static func runs(_ ids: String...) -> Bool {
        group = Set(ids)
        guard let only else { return true }
        return !group.isDisjoint(with: only)
    }

    static func runIfRequested(delegate: AppDelegate) {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a test file")
            finish(code: 1)
            return
        }
        if let only { print("SELFTEST only \(only.sorted().joined(separator: " "))") }
        let started = Date.now
        Task {
            // The status item and the panel settle after launch.
            try? await Task.sleep(for: .seconds(0.5))
            // The checks expect done tasks to leave after 2 s (S-004); the
            // person's choice comes back at the end (S-043).
            let completedMode = CompletedTasks.shared.mode
            BarlistPanel.holdsForSelfTest = true
            CompletedTasks.shared.mode = .afterDelay
            if runs("S-001") { await panelChecks(delegate) }
            if runs("S-002") { storeChecks(delegate) }
            if runs("S-003", "S-004", "S-005", "S-006", "S-007", "S-008", "S-010") { await taskChecks(delegate) }
            // Tree, then S-015 to S-018 on the projects it builds (editChecks).
            if runs("S-007", "S-010", "S-011", "S-012", "S-013", "S-014", "S-015", "S-016", "S-017", "S-018") { await treeChecks(delegate) }
            if runs("S-007", "S-020", "S-021", "S-022", "S-023", "S-024", "S-031") { await historyChecks(delegate) }
            if runs("S-030") {
                await shortcutChecks(delegate)  // ShortcutSelfTest.swift
                await iconHiddenChecks(delegate)  // SelfTestIconHidden.swift
            }
            if runs("S-041") { await shortcutChangeChecks(delegate) }
            if runs("S-040", "S-052") { await settingsWindowChecks(delegate) }  // SettingsSelfTest.swift
            if runs("S-042") { await loginItemChecks(delegate) }
            if runs("S-031", "S-034") { await keyboardChecks(delegate) }  // SelfTestKeyboard.swift
            if runs("S-032") { await taskSearchChecks(delegate) }
            if runs("S-033") { await shortcutListChecks(delegate) }
            if runs("S-043") { await completedModeChecks(delegate) }  // SelfTestCompleted.swift
            if runs("S-007", "S-050") { await dragChecks(delegate) }  // SelfTestDrag.swift
            if runs("S-007", "S-051") { await rowMenuChecks(delegate) }  // SelfTestRowMenu.swift
            if runs("S-053") { await longTitleChecks(delegate) }  // SelfTestLongTitle.swift
            if runs("S-007", "S-060") { await dueDateChecks(delegate) }  // SelfTestRecognition.swift
            if runs("S-061") { await dueRowChecks(delegate) }
            if runs("S-062") { await phoneChecks(delegate) }
            CompletedTasks.shared.mode = completedMode
            let seconds = Int(Date.now.timeIntervalSince(started).rounded())
            print(failures == 0 ? "SELFTEST PASS \(count) checks in \(seconds) s" : "SELFTEST FAIL \(failures) of \(count) checks in \(seconds) s")
            quitWithCommandQ(delegate, code: failures == 0 ? 0 : 1)
        }
    }

    // MARK: S-001

    private static func panelChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let status = delegate.statusItem!
        let panel = controller.panel!

        check("S-001 Info.plist sets LSUIElement", Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)
        check("S-001 no Dock icon (accessory activation policy)", NSApp.activationPolicy() == .accessory)
        let windows = NSApp.windows.filter { $0.isVisible && !String(describing: type(of: $0)).contains("StatusBar") }
        check("S-001 no window on launch", windows.isEmpty, "\(windows.map { type(of: $0) })")

        let button = status.item.button
        check("S-001 status item is fixed width", status.item.length == NSStatusItem.squareLength)
        check("S-001 icon is the Barlist template glyph", button?.image?.isTemplate == true
              && button?.image?.size == StatusIcon.size)
        check("S-001 VoiceOver name is Barlist", button?.accessibilityLabel() == "Barlist")

        // A click on the icon, through the button's own action.
        let frontBefore = NSWorkspace.shared.frontmostApplication
        button?.performClick(nil)
        await waitUntil { panel.isVisible }
        check("S-001 click opens the panel", panel.isVisible && controller.state.isOpen)
        check("S-001 panel is 360 pt wide", panel.frame.width == 360, "\(panel.frame.width)")
        let anchor = status.anchor
        let gap = anchor.minY - panel.frame.maxY
        check("S-001 panel hangs directly under the icon", gap >= 0 && gap <= 8
              && panel.frame.minX <= anchor.maxX && panel.frame.maxX >= anchor.minX,
              "anchor \(anchor) panel \(panel.frame)")
        let key = await waitForKey(panel)
        check("S-001 panel takes key status for typing", key.ok, key.detail)
        check("S-001 opening the panel keeps the other app in front", panel.styleMask.contains(.nonactivatingPanel)
              && NSWorkspace.shared.frontmostApplication == frontBefore,
              "\(frontBefore?.localizedName ?? "-") -> \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")")
        check("S-001 panel asks its content to focus the new task field", controller.state.focus == .newTask && controller.state.focusRequest > 0)

        button?.performClick(nil)
        await waitUntil { !panel.isVisible }
        check("S-001 second click closes the panel", !panel.isVisible && !controller.state.isOpen)

        // Esc, as a real key event sent to the panel.
        await closePanel(controller)
        button?.performClick(nil)
        await waitUntil { panel.isVisible }
        _ = await waitForKey(panel)
        if let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: panel.windowNumber, context: nil, characters: "\u{1b}",
                                      charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) {
            panel.sendEvent(esc)
        }
        await waitUntil { !panel.isVisible }
        check("S-001 Esc closes the panel", !panel.isVisible)

        // Losing key status (what a click in another app does) closes it.
        await closePanel(controller)
        controller.show(below: status.anchor)
        BarlistPanel.holdsForSelfTest = false
        panel.resignKey()
        BarlistPanel.holdsForSelfTest = true
        check("S-001 losing key status closes the panel", !panel.isVisible)

        // Simulated: the notifications sleep/wake and a display change send.
        controller.show(below: status.anchor)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
        await waitUntil { !panel.isVisible }
        check("S-001 (simulated) wake and display change keep the icon and close the panel",
              status.item.isVisible && status.item.button?.window != nil && !panel.isVisible)

        // Placement math: the panel stays on screen near the right edge.
        let screen = NSRect(x: 0, y: 0, width: 1600, height: 1000)
        let frame = PanelController.frame(below: NSRect(x: 1568, y: 968, width: 32, height: 32),
                                          size: NSSize(width: 360, height: 480), screen: screen)
        check("S-001 panel near the screen edge stays on screen", frame.maxX <= screen.maxX && frame.maxY <= 968, "\(frame)")
    }

    // MARK: S-002

    private static func storeChecks(_ delegate: AppDelegate) {
        check("S-002 the database opens", delegate.model.container != nil, delegate.model.loadError ?? "")
        guard let container = delegate.model.container else { return }
        let context = container.mainContext

        // Order survives a second container on the same file (what a relaunch opens).
        let titles = ["Первая", "Вторая", "Третья"]
        for (index, title) in titles.enumerated().reversed() {
            context.insert(TaskItem(title: title, sortIndex: Double(index)))
        }
        try? context.save()
        let reopened = try? BarlistSchema.container(url: Store.url)
        let order = reopened.flatMap { try? Queries.inboxTasks(in: $0.mainContext).map(\.title) } ?? []
        check("S-002 tasks keep their order in a reopened store", order == titles, "\(order)")

        // Seed data: only what people can make.
        guard let seeded = try? BarlistSchema.container() else { return }
        SeedData.insert(into: seeded.mainContext, now: .now)
        let tasks = (try? seeded.mainContext.fetch(FetchDescriptor<TaskItem>())) ?? []
        let projects = (try? seeded.mainContext.fetch(FetchDescriptor<Project>())) ?? []
        let events = (try? seeded.mainContext.fetch(FetchDescriptor<TaskEvent>())) ?? []
        check("S-002 seed fills «Входящие» and projects", !tasks.filter(\.isInInbox).isEmpty && !projects.isEmpty)
        check("S-002 seed sets only title, project, order, completedAt, deletedAt, dueDate",
              projects.allSatisfy { !$0.isExpanded && $0.deletedAt == nil }
              && tasks.allSatisfy { !($0.completedAt != nil && $0.deletedAt != nil) })
        check("S-002 seed events are ones those actions write",
              Set(events.map(\.kind)).isSubset(of: [.created, .completed, .deleted])
              && events.filter { $0.kind == .created }.count == tasks.count)
        check("S-002 seed has distinct sortIndex per list",
              Dictionary(grouping: tasks) { $0.project?.title ?? "" }.values.allSatisfy { Set($0.map(\.sortIndex)).count == $0.count })
    }

    // MARK: S-003 to S-008

    private static func taskChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        let button = delegate.statusItem.item.button
        var titles: [String] { tasks.rows.map(\.title) }
        func open() async { await openPanel(delegate) }
        func fieldEditorOwner() -> NSTextField? {
            (panel.firstResponder as? NSTextView)?.delegate as? NSTextField
        }
        func events(_ kind: TaskEventKind, _ uid: UUID?) -> Int {
            let all = (try? store.context.fetch(FetchDescriptor<TaskEvent>())) ?? []
            return all.filter { $0.kind == kind && $0.taskUID == uid }.count
        }

        // S-003
        await open()
        check("S-003 the new task field has focus on open", fieldEditorOwner() != nil && fieldEditorOwner() === tasks.addField,
              "first responder \(panel.firstResponder.map { String(describing: type(of: $0)) } ?? "nil")")
        check("S-003 the field says «Новая задача»", placeholder(tasks.addField) == "Новая задача"
              && tasks.addField?.accessibilityLabel() == "Новая задача")
        let before = tasks.rows.count
        typeText("Купить хлеб", into: panel)
        press(.return, in: panel)
        check("S-003 Return adds the task at the top", titles.first == "Купить хлеб" && tasks.rows.count == before + 1, "\(titles)")
        check("S-003 Return clears the field and keeps focus in it", tasks.addField?.stringValue == "" && fieldEditorOwner() === tasks.addField)
        check("S-003 adding writes a created event", events(.created, tasks.rows.first?.uid) == 1)
        press(.return, in: panel)
        typeText("   ", into: panel)
        press(.return, in: panel)
        check("S-003 empty or blank Return adds nothing", tasks.rows.count == before + 1)
        tasks.addField?.stringValue = ""
        typeText("черновик", into: panel)
        press(.escape, in: panel)
        check("S-003 Esc clears the field and keeps the panel open", tasks.addField?.stringValue == "" && panel.isVisible)
        press(.escape, in: panel)
        check("S-003 second Esc closes the panel", !panel.isVisible)

        if let empty = try? BarlistSchema.container() {
            let real = tasks.store
            tasks.use(TaskStore(context: empty.mainContext))
            check("S-003 an empty list shows the empty state", tasks.rows.isEmpty)
            tasks.use(real)
        }

        // S-004
        await open()
        press(.down, in: panel)
        check("S-010 ↓ from the field selects «Входящие», the first row", tasks.selection == .inbox)
        press(.down, in: panel)
        let first = tasks.rows.first?.uid
        check("S-004 the next ↓ selects the first task", first != nil && tasks.selectedTask == first && !(panel.firstResponder is NSText))
        press(.space, in: panel)
        let firstTask = first.flatMap { store.task($0) }
        check("S-004 Space marks the selected task done and it stays for now",
              firstTask?.completedAt != nil && tasks.rows.first?.uid == first && events(.completed, first) == 1)
        try? await Task.sleep(for: .seconds(1))
        check("S-004 after 1 s the done row is still there", tasks.rows.contains { $0.uid == first })
        press(.space, in: panel)
        check("S-004 Space again in the grace period puts it back in work",
              firstTask?.completedAt == nil && events(.uncompleted, first) == 1 && tasks.rows.first?.uid == first)
        if let first { tasks.toggleComplete(first) }  // the circle's action
        // The app's own 2 s timer.
        await waitUntil(timeout: 3) {
            !tasks.rows.contains { $0.uid == first } && tasks.selectedTask != nil && tasks.selectedTask == tasks.rows.first?.uid
        }
        check("S-004 2 s after the circle the row leaves the list", !tasks.rows.contains { $0.uid == first } && firstTask?.completedAt != nil)
        check("S-004 selection moves to the next task", tasks.selectedTask != nil && tasks.selectedTask == tasks.rows.first?.uid)
        sendKeyEquivalent("z", in: panel)
        check("S-007 ⌘Z brings the done task back, selected", tasks.rows.first?.uid == first && firstTask?.completedAt == nil
              && tasks.selectedTask == first)
        sendKeyEquivalent("z", shift: true, in: panel)
        check("S-007 ⇧⌘Z completes it again", firstTask?.completedAt != nil && !tasks.rows.contains { $0.uid == first })
        sendKeyEquivalent("z", in: panel)

        // S-005
        tasks.select(task: first)
        let oldTitle = firstTask?.title ?? ""
        let beforeReturn = "selection \(tasks.selection.map { "\($0)" } ?? "nil") first \(first.map { "\($0)" } ?? "nil") responder \(panel.firstResponder.map { "\(type(of: $0))" } ?? "nil") key \(panel.isKeyWindow) inTree \(first.map { tasks.tree.task($0) != nil } ?? false)"
        press(.return, in: panel)
        await waitUntil(timeout: 2) { fieldEditorOwner() === tasks.renameField && tasks.renameField != nil }
        let editor = tasks.renameField?.currentEditor()
        check("S-005 Return opens the title in a field with the text selected", tasks.editingTask == first && fieldEditorOwner() === tasks.renameField
              && editor?.selectedRange == NSRange(location: 0, length: oldTitle.utf16.count),
              "editing \(tasks.editing != nil) selected \(editor.map { NSStringFromRange($0.selectedRange) } ?? "-"); before Return: \(beforeReturn); now responder \(panel.firstResponder.map { "\(type(of: $0))" } ?? "nil")")
        typeText("Купить батон", into: panel)
        press(.return, in: panel)
        check("S-005 Return saves the new title", firstTask?.title == "Купить батон" && tasks.editing == nil && events(.renamed, first) == 1)
        check("S-005 the row stays selected after saving", tasks.selectedTask == first && !(panel.firstResponder is NSText))
        press(.return, in: panel)
        await waitUntil(timeout: 2) { fieldEditorOwner() === tasks.renameField && tasks.renameField != nil }
        typeText("Мусор", into: panel)
        press(.escape, in: panel)
        check("S-005 Esc puts the old title back", firstTask?.title == "Купить батон" && tasks.editing == nil && panel.isVisible,
              "title \(firstTask?.title ?? "-") editing \(tasks.editing != nil) visible \(panel.isVisible) closed by \(panel.lastDismissReason)")
        press(.return, in: panel)
        await waitUntil(timeout: 2) { fieldEditorOwner() === tasks.renameField && tasks.renameField != nil }
        press(.delete, in: panel)
        press(.return, in: panel)
        check("S-005 Return on an empty title keeps the field open and says so",
              tasks.editingTask == first && tasks.renameIsEmpty && firstTask?.title == "Купить батон")
        press(.escape, in: panel)
        sendKeyEquivalent("z", in: panel)
        check("S-007 ⌘Z undoes the rename", firstTask?.title == oldTitle)
        sendKeyEquivalent("z", shift: true, in: panel)
        check("S-007 ⇧⌘Z redoes the rename", firstTask?.title == "Купить батон")
        tasks.select(task: first)
        press(.return, in: panel)
        await waitUntil(timeout: 2) { fieldEditorOwner() === tasks.renameField && tasks.renameField != nil }
        typeText("Купить хлеб и молоко", into: panel)
        button?.performClick(nil)  // the icon closes the panel mid-edit
        await waitUntil { !panel.isVisible }
        check("S-005 closing the panel while renaming saves the title", !panel.isVisible && firstTask?.title == "Купить хлеб и молоко"
              && tasks.editing == nil)

        // S-006
        await open()
        while tasks.rows.count < 3 { tasks.add("Запасная задача \(tasks.rows.count)") }
        press(.down, in: panel)
        press(.down, in: panel)
        press(.down, in: panel)
        let order = tasks.rows.map(\.uid)
        let doomed = order[1]
        let windowsBefore = NSApp.windows.filter(\.isVisible).count
        press(.delete, command: true, in: panel)
        await waitUntil { store.task(doomed)?.deletedAt != nil }
        let doomedTask = store.task(doomed)
        check("S-006 ⌘⌫ deletes the selected task softly", doomedTask?.deletedAt != nil && !tasks.rows.contains { $0.uid == doomed }
              && events(.deleted, doomed) == 1)
        check("S-006 no confirmation dialog", panel.attachedSheet == nil && NSApp.modalWindow == nil
              && NSApp.windows.filter(\.isVisible).count == windowsBefore && panel.isKeyWindow)
        check("S-006 the neighbor is selected, so the next ⌘⌫ works at once", tasks.selectedTask == order[2])
        sendKeyEquivalent("z", in: panel)
        check("S-006 ⌘Z right after deleting brings it back to its old place", tasks.rows.map(\.uid) == order && doomedTask?.deletedAt == nil
              && events(.deleted, doomed) == 0)
        sendKeyEquivalent("z", shift: true, in: panel)
        check("S-007 ⇧⌘Z deletes it again", doomedTask?.deletedAt != nil)
        sendKeyEquivalent("z", in: panel)
        press(.delete, command: true, in: panel)
        check("S-006 ⌘⌫ in the list does not reach a text field", doomedTask?.deletedAt != nil && tasks.addField?.stringValue == "")

        // S-007: add, and the stack across close and open
        tasks.focusNewTask()
        typeText("Отменяемая", into: panel)
        press(.return, in: panel)
        let added = tasks.rows.first?.uid
        check("S-007 the menu names the action", tasks.undoManager.undoMenuItemTitle == "Отменить добавление задачи")
        sendKeyEquivalent("z", in: panel)
        check("S-007 ⌘Z undoes the add", added != nil && store.task(added!) == nil && tasks.rows.first?.title != "Отменяемая")
        sendKeyEquivalent("z", shift: true, in: panel)
        check("S-007 ⇧⌘Z redoes the add", tasks.rows.first?.uid == added && events(.created, added) == 1)
        await open()
        sendKeyEquivalent("z", in: panel)
        check("S-007 the undo stack survives closing and opening the panel", added.flatMap { store.task($0) } == nil)
        check("S-007 undo works while «Новая задача» has focus", fieldEditorOwner() === tasks.addField)

        // S-008
        let menu = FooterMenu.make(for: tasks)
        let items = menu.items.filter { !$0.isSeparatorItem }
        let rowItems = ["Переименовать", "Удалить"] + FooterMenu.moves.map(\.0) + ["Переместить в", "Убрать срок"]
        check("S-008 the menu has Новый проект, Найти…, the row's actions, Отменить, Повторить, Сочетания клавиш, Настройки…, Завершить Barlist",
              items.map(\.title) == ["Новый проект", "Найти…"] + rowItems + [tasks.undoManager.undoMenuItemTitle, tasks.undoManager.redoMenuItemTitle, "Сочетания клавиш", "Настройки…", "Завершить Barlist"]
              && items[10].title.hasPrefix("Отменить") && items[11].title.hasPrefix("Повторить"), "\(items.map(\.title))")
        check("S-008 the menu shows ⇧⌘N, ⌘F, Return, ⌘⌫, ⌘↑, ⌘↓, ⌘], ⌘[, ⇧⌘D, ⌘Z, ⇧⌘Z, ⌘/, ⌘, and ⌘Q",
              items.map(\.keyEquivalent) == ["n", "f", "\r", "\u{8}"] + FooterMenu.moves.map(\.1) + ["", "d", "z", "z", "/", ",", "q"]
              && items.map(\.keyEquivalentModifierMask) == [[.command, .shift], [.command], [], [.command], [.command], [.command], [.command], [.command],
                                                            [.command], [.command, .shift], [.command], [.command, .shift], [.command], [.command], [.command]])
        check("S-008 Повторить is enabled exactly when there is something to redo",
              items[10].isEnabled == tasks.undoManager.canUndo && items[11].isEnabled == tasks.undoManager.canRedo && items[11].isEnabled)
        let menuButton = panel.contentView.flatMap { find(FooterMenuButton.MenuButton.self, in: $0) }
        check("S-008 the footer button is «Ещё действия», a menu button", menuButton?.accessibilityLabel() == "Ещё действия"
              && menuButton?.toolTip == "Ещё действия" && menuButton?.accessibilityRole() == .menuButton)
        var opened: NSMenu?
        FooterMenuButton.MenuButton.onMenuOpen = { menu in
            opened = menu
            trackedMenu = menu
            // Close the menu once it tracks; a timer in common modes runs during tracking.
            let timer = Timer(timeInterval: 0.3, repeats: false) { _ in MainActor.assumeIsolated { trackedMenu?.cancelTracking() } }
            RunLoop.main.add(timer, forMode: .common)
        }
        menuButton?.performClick(nil)
        FooterMenuButton.MenuButton.onMenuOpen = nil
        check("S-008 clicking «…» opens the menu", opened?.items.last?.title == "Завершить Barlist")
        var quitCalled = false
        let quit = tasks.quit
        tasks.quit = { quitCalled = true }
        sendKeyEquivalent("q", in: panel)
        tasks.quit = quit
        check("S-008 ⌘Q in the panel reaches Завершить Barlist", quitCalled)
        controller.close()
    }

    // MARK: S-010 to S-014

    private static func treeChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        func open() async { await openPanel(delegate) }
        func fieldEditorOwner() -> NSTextField? {
            (panel.firstResponder as? NSTextView)?.delegate as? NSTextField
        }
        func waitForRenameField() async {
            await waitUntil { tasks.renameField != nil && fieldEditorOwner() === tasks.renameField }
        }
        var editingProject: UUID? { if case .project(let uid) = tasks.editing { uid } else { nil } }
        /// The outline mirrors the controller once SwiftUI has run its update.
        func outlineRows(_ outline: NSOutlineView?) -> [TreeItem] {
            guard let outline else { return [] }
            return (0..<outline.numberOfRows).compactMap { (outline.item(atRow: $0) as? TreeNode)?.item }
        }

        await open()
        let outline = panel.contentView.flatMap { Snapshot.findOutline(in: $0) }
        check("S-010 the tree is an NSOutlineView inside the SwiftUI panel (NSViewRepresentable)",
              outline != nil && outline?.enclosingScrollView != nil && outline?.indentationPerLevel == 16,
              "indent \(outline?.indentationPerLevel ?? -1)")
        await waitUntil { outlineRows(outline) == tasks.visible }
        check("S-010 «Входящие» is the first row, its tasks inside", outlineRows(outline).first == .inbox
              && outlineRows(outline) == tasks.visible && tasks.visible.dropFirst().prefix(tasks.rows.count).allSatisfy(\.isTask),
              "outline \(outlineRows(outline).count) rows, controller \(tasks.visible.count)")

        // S-011: ⇧⌘N with nothing selected (focus in the add field).
        sendKeyEquivalent("n", shift: true, in: panel)
        await waitForRenameField()
        let workUID = editingProject
        check("S-011 ⇧⌘N with nothing selected adds a top-level project, its name ready to type",
              workUID != nil && store.project(workUID)?.parent == nil && fieldEditorOwner() === tasks.renameField
              && tasks.renameField?.accessibilityLabel() == "Название проекта")
        press(.return, in: panel)
        check("S-011 Return on an empty name keeps the field open and says so",
              editingProject == workUID && tasks.renameIsEmpty && store.project(workUID)?.title == "")
        typeText("Работа", into: panel)
        press(.return, in: panel)
        let work = workUID.map(TreeItem.project) ?? .inbox
        check("S-011 Return saves the name and keeps the project selected",
              store.project(workUID)?.title == "Работа" && tasks.editing == nil && tasks.selection == work
              && tasks.undoManager.undoMenuItemTitle == "Отменить добавление проекта")

        // S-011: inside the selected project.
        sendKeyEquivalent("n", shift: true, in: panel)
        await waitForRenameField()
        let siteUID = editingProject
        check("S-011 ⇧⌘N with a project selected adds the new one inside it, opened",
              siteUID != nil && store.project(siteUID)?.parent?.uid == workUID && tasks.isExpanded(work))
        typeText("Сайт", into: panel)
        press(.return, in: panel)
        let site = siteUID.map(TreeItem.project) ?? .inbox

        // S-011: Esc on an empty name.
        tasks.select(work)
        sendKeyEquivalent("n", shift: true, in: panel)
        await waitForRenameField()
        let draft = editingProject
        press(.escape, in: panel)
        check("S-011 Esc on an empty name cancels the new project", draft != nil && store.project(draft) == nil
              && tasks.editing == nil && panel.isVisible && !tasks.tree.contains(.project(draft!)))

        // S-011: the footer menu item does the same.
        tasks.select(work)
        let newItem = FooterMenu.make(for: tasks).items.first { $0.title == "Новый проект" }
        if let newItem, let action = newItem.action { NSApp.sendAction(action, to: newItem.target, from: newItem) }
        await waitForRenameField()
        let fromMenu = editingProject
        check("S-011 «Новый проект» in the «…» menu starts a project, ⇧⌘N shown",
              fromMenu != nil && store.project(fromMenu)?.parent?.uid == workUID
              && newItem?.keyEquivalent == "n" && newItem?.keyEquivalentModifierMask == [.command, .shift])
        press(.escape, in: panel)

        // S-012: right-click a closed project, «Новый подпроект».
        tasks.setExpanded(site, false)
        await waitUntil { outlineRows(outline) == tasks.visible }
        func rowMenu(_ item: TreeItem) -> NSMenu? {
            guard let outline, let row = outlineRows(outline).firstIndex(of: item) else { return nil }
            return outline.menuProvider?(row)
        }
        func newSubproject(in item: TreeItem, named title: String) async -> UUID? {
            await waitUntil { outlineRows(outline) == tasks.visible }
            guard let menuItem = rowMenu(item)?.items.first, let action = menuItem.action else {
                print("NOTE no row menu for \(item): outline \(outlineRows(outline)) visible \(tasks.visible)")
                return nil
            }
            NSApp.sendAction(action, to: menuItem.target, from: menuItem)
            await waitForRenameField()
            let uid = editingProject
            typeText(title, into: panel)
            press(.return, in: panel)
            await waitUntil { outlineRows(outline) == tasks.visible }
            return uid
        }
        let siteMenu = rowMenu(site)
        check("S-012 right-click on a project selects it and offers «Новый подпроект» (⇧⌘N)",
              siteMenu?.items.filter { !$0.isSeparatorItem }.map(\.title) == ["Новый подпроект", "Переименовать", "Переместить в", "Удалить"] && tasks.selection == site
              && siteMenu?.items.first?.keyEquivalentModifierMask == [.command, .shift])
        if let menuItem = siteMenu?.items.first, let action = menuItem.action { NSApp.sendAction(action, to: menuItem.target, from: menuItem) }
        await waitForRenameField()
        let designUID = editingProject
        check("S-012 the parent opens and the new subproject's name is ready to type",
              designUID != nil && store.project(designUID)?.parent?.uid == siteUID && tasks.isExpanded(site)
              && fieldEditorOwner() === tasks.renameField)
        typeText("Дизайн", into: panel)
        press(.return, in: panel)
        let design = designUID.map(TreeItem.project) ?? .inbox
        let iconsUID = await newSubproject(in: design, named: "Иконки")
        let icons = iconsUID.map(TreeItem.project) ?? .inbox
        let variantsUID = await newSubproject(in: icons, named: "Варианты")
        let variants = variantsUID.map(TreeItem.project) ?? .inbox
        let variantsRow = outline.map { outline in outlineRows(outline).firstIndex(of: variants) ?? -1 } ?? -1
        check("S-012 five levels: Работа › Сайт › Дизайн › Иконки › Варианты, indented 16 pt each",
              tasks.tree.level(of: variants) == 4 && variantsRow >= 0 && outline?.level(forRow: variantsRow) == 4
              && Queries.path(of: store.project(variantsUID)) == "Работа / Сайт / Дизайн / Иконки / Варианты")

        // S-013
        tasks.select(variants)
        await waitUntil { placeholder(tasks.addField) == "Добавить в Работа › Сайт › Дизайн › Иконки › Варианты" }
        check("S-013 the add field names the selected project", placeholder(tasks.addField) == "Добавить в Работа › Сайт › Дизайн › Иконки › Варианты",
              placeholder(tasks.addField) ?? "-")
        press(.tab, in: panel)
        check("S-013 Tab moves to the add field and keeps the project as the target",
              fieldEditorOwner() === tasks.addField && tasks.selection == variants)
        typeText("Нарисовать вариант", into: panel)
        press(.return, in: panel)
        let drawn = store.openTasks(in: store.project(variantsUID)).first
        check("S-013 Return adds the task into that project, on screen", drawn?.title == "Нарисовать вариант"
              && tasks.visible.contains(.task(drawn?.uid ?? UUID())) && fieldEditorOwner() === tasks.addField)
        if let drawn { tasks.select(task: drawn.uid) }
        check("S-013 a selected task in a project targets its project", tasks.addTarget?.uid == variantsUID)
        tasks.focusNewTask()
        await waitUntil { placeholder(tasks.addField) == "Новая задача" }
        check("S-013 with nothing selected the field says «Новая задача»", placeholder(tasks.addField) == "Новая задача")
        typeText("Во входящие", into: panel)
        press(.return, in: panel)
        check("S-013 with nothing selected the task goes to «Входящие»", tasks.rows.first?.title == "Во входящие"
              && tasks.rows.first?.project == nil)

        // S-014
        func expanded(_ items: [TreeItem]) -> [Bool] { items.map(tasks.isExpanded) }
        let chain = [work, site, design, icons, variants]
        tasks.select(work)
        press(.left, in: panel)
        await waitUntil { outlineRows(outline) == tasks.visible }
        check("S-014 ← closes the selected project", !tasks.isExpanded(work) && outline?.isItemExpanded(outline?.item(atRow: outlineRows(outline).firstIndex(of: work) ?? 0)) == false
              && outlineRows(outline) == tasks.visible)
        press(.right, in: panel)
        await waitUntil { outlineRows(outline) == tasks.visible }
        check("S-014 → opens it", tasks.isExpanded(work) && outlineRows(outline).contains(site))
        press(.left, option: true, in: panel)
        check("S-014 ⌥← closes the whole subtree", expanded(chain) == [false, false, false, false, false])
        press(.right, option: true, in: panel)
        await waitUntil { outlineRows(outline) == tasks.visible }
        check("S-014 ⌥→ opens the whole subtree", expanded(chain) == [true, true, true, true, true]
              && outlineRows(outline) == tasks.visible && outlineRows(outline).contains(.task(drawn?.uid ?? UUID())))
        if let drawn { tasks.select(task: drawn.uid) }
        press(.left, in: panel)
        check("S-014 ← on a task goes to its project", tasks.selection == variants)
        press(.left, in: panel)
        press(.left, in: panel)
        check("S-014 ← on a closed project goes to its parent", !tasks.isExpanded(variants) && tasks.selection == icons)
        let reopened = try? BarlistSchema.container(url: Store.url)
        let saved = chain.map { item in
            reopened.flatMap { container in
                (try? container.mainContext.fetch(FetchDescriptor<Project>()))?.first { $0.uid == item.uid }?.isExpanded
            }
        }
        check("S-014 isExpanded is saved to the store", saved == [true, true, true, true, false], "\(saved)")

        // S-014: Option-click on the triangle, as a real mouse click.
        tasks.select(work)
        press(.left, option: true, in: panel)
        await waitUntil { outlineRows(outline) == tasks.visible }
        optionClickTriangle(of: work, in: outline, rows: outlineRows(outline), window: panel)
        await waitUntil { outlineRows(outline) == tasks.visible }
        check("S-014 ⌥-click on a triangle opens the whole subtree", expanded(chain) == [true, true, true, true, true],
              "\(expanded(chain))")
        optionClickTriangle(of: work, in: outline, rows: outlineRows(outline), window: panel)
        await waitUntil { outlineRows(outline) == tasks.visible }
        check("S-014 ⌥-click again closes it all", expanded(chain) == [false, false, false, false, false],
              "\(expanded(chain))")

        await editChecks(delegate, work: work, chain: chain, outline: outline)
        controller.close()
    }

    // MARK: S-015 to S-018, S-007 for them, tooltips

    private static func editChecks(_ delegate: AppDelegate, work: TreeItem, chain: [TreeItem], outline: TreeOutlineView?) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        let button = delegate.statusItem.item.button
        let workUID = work.uid
        func open() async { await openPanel(delegate) }
        func fieldEditorOwner() -> NSTextField? { (panel.firstResponder as? NSTextView)?.delegate as? NSTextField }
        func waitForRenameField() async {
            await waitUntil { tasks.renameField != nil && fieldEditorOwner() === tasks.renameField }
        }
        func outlineRows() -> [TreeItem] {
            guard let outline else { return [] }
            return (0..<outline.numberOfRows).compactMap { (outline.item(atRow: $0) as? TreeNode)?.item }
        }
        func synced() async { await waitUntil { outlineRows() == tasks.visible } }
        func selectedInOutline(_ item: TreeItem) -> Bool {
            guard let outline else { return false }
            return outline.selectedRow >= 0 && (outline.item(atRow: outline.selectedRow) as? TreeNode)?.item == item
        }
        func rowMenu(_ item: TreeItem) -> NSMenu? {
            guard let outline, let row = outlineRows().firstIndex(of: item) else { return nil }
            return outline.menuProvider?(row)
        }
        func run(_ item: NSMenuItem?) {
            if let item, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        }
        func events(_ kind: TaskEventKind, _ uid: UUID?) -> Int {
            ((try? store.context.fetch(FetchDescriptor<TaskEvent>())) ?? []).filter { $0.kind == kind && $0.taskUID == uid }.count
        }
        var workProject: Project? { store.project(workUID) }
        var undoTitle: String { tasks.undoManager.undoMenuItemTitle }

        // S-015
        await open()
        tasks.select(work)
        press(.return, in: panel)
        await waitForRenameField()
        let editor = tasks.renameField?.currentEditor()
        check("S-015 Return on a project opens its name in a field with the text selected",
              tasks.editing == work && tasks.renameField?.accessibilityLabel() == "Название проекта"
              && editor?.selectedRange == NSRange(location: 0, length: "Работа".utf16.count))
        typeText("Офис", into: panel)
        press(.return, in: panel)
        check("S-015 Return saves the new name and keeps the project selected",
              workProject?.title == "Офис" && tasks.editing == nil && tasks.selection == work && undoTitle == "Отменить переименование")
        press(.return, in: panel)
        await waitForRenameField()
        typeText("Мусор", into: panel)
        press(.escape, in: panel)
        check("S-015 Esc puts the old name back", workProject?.title == "Офис" && tasks.editing == nil && panel.isVisible)
        press(.return, in: panel)
        await waitForRenameField()
        press(.delete, in: panel)
        press(.return, in: panel)
        check("S-015 Return on an empty name keeps the field open and says so",
              tasks.editing == work && tasks.renameIsEmpty && workProject?.title == "Офис")
        press(.escape, in: panel)
        sendKeyEquivalent("z", in: panel)
        check("S-007 ⌘Z undoes the project rename", workProject?.title == "Работа" && tasks.selection == work)
        sendKeyEquivalent("z", shift: true, in: panel)
        check("S-007 ⇧⌘Z redoes the project rename", workProject?.title == "Офис")
        press(.return, in: panel)
        await waitForRenameField()
        typeText("Работа", into: panel)
        button?.performClick(nil)  // the icon closes the panel mid-edit
        await waitUntil { !panel.isVisible }
        check("S-015 closing the panel while renaming a project saves the name",
              !panel.isVisible && workProject?.title == "Работа" && tasks.editing == nil)

        // S-015: the row menu has «Переименовать» for projects and tasks.
        await open()
        tasks.setExpanded(work, true)
        tasks.select(work)
        await synced()
        let projectMenu = rowMenu(work)
        let rename = projectMenu?.items.first { $0.title == "Переименовать" }
        let delete = projectMenu?.items.first { $0.title == "Удалить" }
        check("S-015 S-016 a project's row menu: Новый подпроект, Переименовать (Return), Переместить в, Удалить (⌘⌫)",
              projectMenu?.items.filter { !$0.isSeparatorItem }.map(\.title) == ["Новый подпроект", "Переименовать", "Переместить в", "Удалить"]
              && rename?.keyEquivalent == "\r" && rename?.keyEquivalentModifierMask == []
              && delete?.keyEquivalent == "\u{8}" && delete?.keyEquivalentModifierMask == [.command])
        run(rename)
        await waitForRenameField()
        check("S-015 «Переименовать» in the row menu opens the project's name", tasks.editing == work)
        press(.escape, in: panel)
        // A double-click, sent to the outline as a mouse down and up with clickCount 2.
        if let outline, let row = outlineRows().firstIndex(of: work) {
            let rect = outline.rect(ofRow: row)
            let point = outline.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
            func event(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1)
            }
            if let down = event(.leftMouseDown), let up = event(.leftMouseUp) {
                NSApp.postEvent(up, atStart: false)
                outline.mouseDown(with: down)
            }
        }
        await waitForRenameField()
        check("S-015 a double-click on a project opens its name", tasks.editing == work && fieldEditorOwner() === tasks.renameField)
        press(.escape, in: panel)
        tasks.focusNewTask()
        tasks.select(work)
        tasks.focusAddField()
        typeText("Задача А", into: panel)
        press(.return, in: panel)
        typeText("Задача Б", into: panel)
        press(.return, in: panel)
        let inWork = store.openTasks(in: workProject).map(\.uid)
        guard inWork.count == 2 else {
            check("S-017 setup: two tasks in Работа", false, "\(inWork.count)")
            return
        }
        let (b, a) = (TreeItem.task(inWork[0]), TreeItem.task(inWork[1]))
        tasks.select(b)
        await synced()
        let taskMenu = rowMenu(b)
        check("S-015 a task's row menu: Переименовать, Выполнить, Переместить в, Удалить, Новый проект",
              taskMenu?.items.filter { !$0.isSeparatorItem }.map(\.title) == ["Переименовать", "Выполнить", "Переместить в", "Удалить", "Новый проект"])
        run(taskMenu?.items.first)
        await waitForRenameField()
        check("S-015 «Переименовать» in a task's row menu opens its title", tasks.editing == b)
        press(.escape, in: panel)

        // S-018
        func order() -> [TreeItem] { tasks.tree.children(of: work) }
        let site = chain[1]
        tasks.select(b)
        check("S-018 setup: Сайт, then Задача Б, Задача А", order() == [site, b, a], "\(order())")
        press(.down, command: true, in: panel)
        await synced()
        check("S-018 ⌘↓ moves the task below its neighbor; selection follows",
              order() == [site, a, b] && tasks.selection == b && selectedInOutline(b) && undoTitle == "Отменить перемещение")
        sendKeyEquivalent("z", in: panel)
        await synced()
        check("S-007 ⌘Z undoes the move, the row selected", order() == [site, b, a] && tasks.selection == b)
        sendKeyEquivalent("z", shift: true, in: panel)
        check("S-007 ⇧⌘Z redoes the move", order() == [site, a, b])
        press(.up, command: true, in: panel)
        await synced()
        check("S-018 ⌘↑ moves it back up; selection follows", order() == [site, b, a] && tasks.selection == b && selectedInOutline(b))
        press(.up, command: true, in: panel)
        check("S-018 ⌘↑ never takes a task above the subprojects", order() == [site, b, a] && tasks.selection == b)
        let saved = (try? BarlistSchema.container(url: Store.url)).map { container in
            Ordering.sorted(((try? container.mainContext.fetch(FetchDescriptor<TaskItem>())) ?? []).filter { $0.project?.uid == workUID && $0.isOpen }).map(\.uid)
        }
        check("S-018 the order is saved to the store", saved == [inWork[0], inWork[1]], "\(saved ?? [])")

        // S-017
        let siteUID = site.uid
        tasks.setExpanded(site, false)
        press(.rightBracket, command: true, in: panel)
        await synced()
        check("S-017 ⌘] moves the task into the project above it, which opens; selection follows",
              store.task(inWork[0])?.project?.uid == siteUID && tasks.isExpanded(site) && tasks.selection == b
              && tasks.visible.contains(b) && selectedInOutline(b) && tasks.tree.children(of: site).last == b)
        sendKeyEquivalent("z", in: panel)
        check("S-007 ⌘Z undoes ⌘]", store.task(inWork[0])?.project?.uid == workUID && tasks.selection == b)
        sendKeyEquivalent("z", shift: true, in: panel)
        check("S-007 ⇧⌘Z redoes ⌘]", store.task(inWork[0])?.project?.uid == siteUID)
        press(.leftBracket, command: true, in: panel)
        await synced()
        check("S-017 ⌘[ takes the task out to Работа, first after the subprojects",
              store.task(inWork[0])?.project?.uid == workUID && order() == [site, b, a] && selectedInOutline(b))
        tasks.setExpanded(.inbox, false)
        press(.leftBracket, command: true, in: panel)
        await synced()
        check("S-017 ⌘[ on a task in a top-level project puts it at the top of «Входящие», on screen",
              store.task(inWork[0])?.project == nil && tasks.tree.children(of: .inbox).first == b && tasks.isExpanded(.inbox)
              && tasks.visible.contains(b) && selectedInOutline(b))
        press(.leftBracket, command: true, in: panel)
        press(.rightBracket, command: true, in: panel)
        check("S-017 ⌘[ and ⌘] in «Входящие» do nothing", store.task(inWork[0])?.project == nil && tasks.selection == b)

        // S-017 for projects: Дом on top, Работа goes into it and back out.
        tasks.focusNewTask()
        let home = store.beginNewProject(in: nil)
        store.finishNewProject(home.uid, title: "Дом")
        let homeItem = TreeItem.project(home.uid)
        tasks.select(work)
        await synced()
        press(.rightBracket, command: true, in: panel)
        await synced()
        check("S-017 ⌘] on a project makes it a subproject of the project above; selection follows",
              workProject?.parent?.uid == home.uid && tasks.isExpanded(homeItem) && tasks.selection == work && selectedInOutline(work))
        press(.rightBracket, command: true, in: panel)
        check("S-017 ⌘] on the first project inside does nothing", workProject?.parent?.uid == home.uid)
        press(.leftBracket, command: true, in: panel)
        await synced()
        check("S-017 ⌘[ takes the project out, right after its old parent",
              workProject?.parent == nil && tasks.tree.children(of: nil) == [.inbox, homeItem, work] && selectedInOutline(work))
        let siteProject = store.project(siteUID)
        check("S-017 a project never moves into its own descendant", !store.move(work, into: chain[2].uid, at: 0)
              && siteProject?.parent?.uid == workUID)

        // S-016
        tasks.setExpanded(work, true, subtree: true)
        tasks.select(work)
        await synced()
        func subtreeProjects() -> [Project] {
            ((try? store.context.fetch(FetchDescriptor<Project>())) ?? []).filter { project in
                var node: Project? = project
                while let current = node { if current.uid == workUID { return true }; node = current.parent }
                return false
            }
        }
        let projects = subtreeProjects()
        let openInside = ((try? store.context.fetch(FetchDescriptor<TaskItem>())) ?? []).filter { task in
            task.isOpen && projects.contains { $0.uid == task.project?.uid }
        }.map(\.uid)
        let visibleBefore = tasks.visible
        let windowsBefore = NSApp.windows.filter(\.isVisible).count
        press(.delete, command: true, in: panel)
        await waitUntil { projects.allSatisfy { $0.deletedAt != nil } }
        check("S-016 ⌘⌫ on a project deletes it, its subprojects and its open tasks softly, a deleted event per task",
              projects.count == 5 && !openInside.isEmpty && projects.allSatisfy { $0.deletedAt != nil }
              && openInside.allSatisfy { store.task($0)?.deletedAt != nil && events(.deleted, $0) == 1 }
              && !tasks.tree.contains(work), "\(projects.count) projects, \(openInside.count) tasks")
        check("S-016 no confirmation dialog", panel.attachedSheet == nil && NSApp.modalWindow == nil
              && NSApp.windows.filter(\.isVisible).count == windowsBefore && panel.isKeyWindow)
        check("S-016 the neighbor is selected", tasks.selection != nil && tasks.selection != work)
        check("S-007 the menu says «Отменить удаление проекта»", undoTitle == "Отменить удаление проекта")
        sendKeyEquivalent("z", in: panel)
        await synced()
        check("S-016 ⌘Z brings the whole subtree back in place", projects.allSatisfy { $0.deletedAt == nil }
              && openInside.allSatisfy { store.task($0)?.deletedAt == nil && events(.deleted, $0) == 0 }
              && tasks.visible == visibleBefore && tasks.selection == work)
        sendKeyEquivalent("z", shift: true, in: panel)
        check("S-007 ⇧⌘Z deletes the project again", projects.allSatisfy { $0.deletedAt != nil })
        sendKeyEquivalent("z", in: panel)
        await synced()

        // S-016 from the row menu.
        run(rowMenu(homeItem)?.items.first { $0.title == "Удалить" })
        check("S-016 «Удалить» in the row menu deletes the project", home.deletedAt != nil && !tasks.tree.contains(homeItem))
        sendKeyEquivalent("z", in: panel)

        // Tooltips on cut titles.
        let long = "Проверить контраст иконок на тёмном фоне в режиме повышенной контрастности"
        let deep = store.add(long, to: store.project(chain[4].uid))
        let short = store.add("Кнопка", to: store.project(chain[4].uid))
        func rowTip(_ task: TaskItem?) -> String? {
            guard let outline, let task, let row = outlineRows().firstIndex(of: .task(task.uid)) else { return nil }
            return (outline.rowView(atRow: row, makeIfNecessary: false) as? TreeRowView)?.titleTip
        }
        // The short one is selected: a selected task shows its whole title (S-053), so it is never cut.
        if let short { tasks.select(task: short.uid) }
        await synced()
        // The row view must exist to carry the tooltip: bring the cut row on screen.
        if let outline, let deep, let row = outlineRows().firstIndex(of: .task(deep.uid)) { outline.scrollRowToVisible(row) }
        await waitUntil(timeout: 2) { deep.map { tasks.truncated.contains(.task($0.uid)) } == true && rowTip(deep) == long }
        check("Tooltips: a title cut at level 5 shows the whole title on hover; a short one has none",
              panel.allowsToolTipsWhenApplicationIsInactive && deep.map { tasks.truncated.contains(.task($0.uid)) } == true
              && short.map { !tasks.truncated.contains(.task($0.uid)) } == true
              && rowTip(deep) == long && rowTip(short) == nil,
              "truncated \(tasks.truncated), tip \(rowTip(deep) ?? "nil")")
        controller.close()
    }

    /// A mouse down and up with Option held on a row's disclosure triangle.
    private static func optionClickTriangle(of item: TreeItem, in outline: NSOutlineView?, rows: [TreeItem], window: NSWindow) {
        guard let outline, let row = rows.firstIndex(of: item) else { return }
        let frame = outline.frameOfOutlineCell(atRow: row)
        let point = outline.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: .option, timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { return }
        // The view under the point (the outline's disclosure button) tracks the
        // click itself and reads the Option key from the events. Sent to the
        // view, not through NSApp: a synthetic click in a background app's
        // panel counts as a first click and is dropped before the button.
        guard let hit = window.contentView?.superview?.hitTest(point) else { return }
        NSApp.postEvent(up, atStart: false)
        hit.mouseDown(with: down)
    }

    /// The last step: ⌘Q with the panel open quits for real (S-008).
    private static func quitWithCommandQ(_ delegate: AppDelegate, code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        delegate.panel.show(below: delegate.statusItem.anchor)
        print("SELFTEST quitting with ⌘Q")
        sendKeyEquivalent("q", in: delegate.panel.panel)
        // Still running: ⌘Q did not quit.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            print("FAIL S-008 ⌘Q did not quit")
            finish(code: 1)
        }
    }

    private static var trackedMenu: NSMenu?

    // MARK: Keys

    enum Key {
        case `return`, escape, down, up, space, delete, left, right, tab, leftBracket, rightBracket

        var code: UInt16 {
            switch self {
            case .return: 36
            case .escape: 53
            case .down: 125
            case .up: 126
            case .space: 49
            case .delete: 51
            case .left: 123
            case .right: 124
            case .tab: 48
            case .leftBracket: 33
            case .rightBracket: 30
            }
        }

        var characters: String {
            switch self {
            case .return: "\r"
            case .escape: "\u{1b}"
            case .down: String(UnicodeScalar(NSDownArrowFunctionKey)!)
            case .up: String(UnicodeScalar(NSUpArrowFunctionKey)!)
            case .space: " "
            case .delete: "\u{7f}"
            case .left: String(UnicodeScalar(NSLeftArrowFunctionKey)!)
            case .right: String(UnicodeScalar(NSRightArrowFunctionKey)!)
            case .tab: "\t"
            case .leftBracket: "["
            case .rightBracket: "]"
            }
        }
    }

    /// A real key press, through NSApp like one from the keyboard.
    static func press(_ key: Key, command: Bool = false, option: Bool = false, in window: NSWindow) {
        var flags: NSEvent.ModifierFlags = command ? [.command] : []
        if option { flags.insert(.option) }
        if [.down, .up, .left, .right].contains(key) { flags.insert([.numericPad, .function]) }
        post(characters: key.characters, code: key.code, flags: flags, to: window)
    }

    static func typeText(_ text: String, into window: NSWindow) {
        for character in text {
            post(characters: String(character), code: 0, flags: [], to: window)
        }
    }

    static func sendKeyEquivalent(_ key: String, shift: Bool = false, in window: NSWindow) {
        let code: UInt16 = switch key { case "z": 6; case "q": 12; case "n": 45; case "d": 2; case "c": 8; default: 0 }
        post(characters: shift ? key.uppercased() : key, ignoring: key, code: code,
             flags: shift ? [.command, .shift] : [.command], to: window)
    }

    private static func post(characters: String, ignoring: String? = nil, code: UInt16, flags: NSEvent.ModifierFlags, to window: NSWindow) {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, characters: characters,
                                           charactersIgnoringModifiers: ignoring ?? characters, isARepeat: false, keyCode: code) else { return }
        // NSApp routes ⌘ keys through performKeyEquivalent first, as for a real key.
        if window.isKeyWindow { NSApp.sendEvent(event) } else if !flags.contains(.command) || !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
    }

    /// What the add field shows when empty (an attributed placeholder, cut in the middle).
    static func placeholder(_ field: NSTextField?) -> String? {
        (field as? FittingTitleField)?.fullPlaceholder ?? field?.placeholderString
    }

    private static func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for subview in view.subviews { if let match = find(type, in: subview) { return match } }
        return nil
    }

    // MARK: Helpers

    /// Waits up to `timeout` seconds (a second by default) for SwiftUI to show what an action asked for.
    static func waitUntil(timeout: Double = 1, _ condition: () -> Bool) async {
        for _ in 0..<Int(timeout / 0.05) where !condition() {
            try? await Task.sleep(for: .seconds(0.05))
        }
    }

    /// Waits up to a second for the panel to be key, asking again each 0.1 s.
    /// A real click on the icon gives Barlist the right to take key status;
    /// performClick does not, and macOS can refuse a background app for a
    /// moment (one earlier run failed the key and Esc checks together, which
    /// this explains). The detail names the app that held key focus then.
    static func waitForKey(_ panel: NSPanel) async -> (ok: Bool, detail: String) {
        for attempt in 0..<10 {
            if panel.isKeyWindow {
                if attempt > 0 { print("NOTE panel became key after \(attempt) retries") }
                return (true, "")
            }
            panel.makeKey()
            try? await Task.sleep(for: .seconds(0.1))
        }
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "-"
        return (panel.isKeyWindow, "not key after 1 s; frontmost app \(front), visible \(panel.isVisible)")
    }

    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        if let only {
            let id = String(name.prefix(5))
            // Undo (S-007) and unnamed checks belong to the story of their group.
            let reported = isStoryID(id) && id != "S-007" ? only.contains(id) : !group.isDisjoint(with: only)
            if !reported { return }
        }
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
