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

    static func runIfRequested(delegate: AppDelegate) {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a test file")
            finish(code: 1)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            await panelChecks(delegate)
            storeChecks(delegate)
            await taskChecks(delegate)
            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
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
        try? await Task.sleep(for: .seconds(0.3))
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
        try? await Task.sleep(for: .seconds(0.3))
        check("S-001 second click closes the panel", !panel.isVisible && !controller.state.isOpen)

        // Esc, as a real key event sent to the panel.
        try? await Task.sleep(for: .seconds(0.4))
        button?.performClick(nil)
        try? await Task.sleep(for: .seconds(0.3))
        _ = await waitForKey(panel)
        if let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: panel.windowNumber, context: nil, characters: "\u{1b}",
                                      charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) {
            panel.sendEvent(esc)
        }
        try? await Task.sleep(for: .seconds(0.3))
        check("S-001 Esc closes the panel", !panel.isVisible)

        // Losing key status (what a click in another app does) closes it.
        try? await Task.sleep(for: .seconds(0.4))
        controller.show(below: status.anchor)
        panel.resignKey()
        check("S-001 losing key status closes the panel", !panel.isVisible)

        // Simulated: the notifications sleep/wake and a display change send.
        controller.show(below: status.anchor)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
        try? await Task.sleep(for: .seconds(0.3))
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
        check("S-002 seed sets only title, project, order, completedAt, deletedAt",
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
        func open() async {
            if panel.isVisible { controller.close() }
            try? await Task.sleep(for: .seconds(0.4))
            button?.performClick(nil)
            try? await Task.sleep(for: .seconds(0.3))
            _ = await waitForKey(panel)
        }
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
        check("S-003 the field says «Новая задача»", tasks.addField?.placeholderString == "Новая задача"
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
        let first = tasks.rows.first?.uid
        check("S-004 ↓ from the field selects the first task", first != nil && tasks.selection == first && !(panel.firstResponder is NSText))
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
        try? await Task.sleep(for: .seconds(2.3))
        check("S-004 2 s after the circle the row leaves the list", !tasks.rows.contains { $0.uid == first } && firstTask?.completedAt != nil)
        check("S-004 selection moves to the next task", tasks.selection != nil && tasks.selection == tasks.rows.first?.uid)
        sendKeyEquivalent("z", in: panel)
        check("S-007 ⌘Z brings the done task back, selected", tasks.rows.first?.uid == first && firstTask?.completedAt == nil
              && tasks.selection == first)
        sendKeyEquivalent("z", shift: true, in: panel)
        check("S-007 ⇧⌘Z completes it again", firstTask?.completedAt != nil && !tasks.rows.contains { $0.uid == first })
        sendKeyEquivalent("z", in: panel)

        // S-005
        tasks.select(first)
        let oldTitle = firstTask?.title ?? ""
        press(.return, in: panel)
        await waitUntil { fieldEditorOwner() === tasks.renameField && tasks.renameField != nil }
        let editor = tasks.renameField?.currentEditor()
        check("S-005 Return opens the title in a field with the text selected", tasks.editing == first && fieldEditorOwner() === tasks.renameField
              && editor?.selectedRange == NSRange(location: 0, length: oldTitle.utf16.count),
              "editing \(tasks.editing != nil) selected \(editor.map { NSStringFromRange($0.selectedRange) } ?? "-")")
        typeText("Купить батон", into: panel)
        press(.return, in: panel)
        check("S-005 Return saves the new title", firstTask?.title == "Купить батон" && tasks.editing == nil && events(.renamed, first) == 1)
        check("S-005 the row stays selected after saving", tasks.selection == first && !(panel.firstResponder is NSText))
        press(.return, in: panel)
        await waitUntil { fieldEditorOwner() === tasks.renameField && tasks.renameField != nil }
        typeText("Мусор", into: panel)
        press(.escape, in: panel)
        check("S-005 Esc puts the old title back", firstTask?.title == "Купить батон" && tasks.editing == nil && panel.isVisible,
              "title \(firstTask?.title ?? "-") editing \(tasks.editing != nil) visible \(panel.isVisible) closed by \(panel.lastDismissReason)")
        press(.return, in: panel)
        await waitUntil { fieldEditorOwner() === tasks.renameField && tasks.renameField != nil }
        press(.delete, in: panel)
        press(.return, in: panel)
        check("S-005 Return on an empty title keeps the field open and says so",
              tasks.editing == first && tasks.renameIsEmpty && firstTask?.title == "Купить батон")
        press(.escape, in: panel)
        sendKeyEquivalent("z", in: panel)
        check("S-007 ⌘Z undoes the rename", firstTask?.title == oldTitle)
        sendKeyEquivalent("z", shift: true, in: panel)
        check("S-007 ⇧⌘Z redoes the rename", firstTask?.title == "Купить батон")
        tasks.select(first)
        press(.return, in: panel)
        await waitUntil { fieldEditorOwner() === tasks.renameField && tasks.renameField != nil }
        typeText("Купить хлеб и молоко", into: panel)
        button?.performClick(nil)  // the icon closes the panel mid-edit
        try? await Task.sleep(for: .seconds(0.3))
        check("S-005 closing the panel while renaming saves the title", !panel.isVisible && firstTask?.title == "Купить хлеб и молоко"
              && tasks.editing == nil)

        // S-006
        await open()
        while tasks.rows.count < 3 { tasks.add("Запасная задача \(tasks.rows.count)") }
        press(.down, in: panel)
        press(.down, in: panel)
        let order = tasks.rows.map(\.uid)
        let doomed = order[1]
        let windowsBefore = NSApp.windows.filter(\.isVisible).count
        press(.delete, command: true, in: panel)
        try? await Task.sleep(for: .seconds(0.3))
        let doomedTask = store.task(doomed)
        check("S-006 ⌘⌫ deletes the selected task softly", doomedTask?.deletedAt != nil && !tasks.rows.contains { $0.uid == doomed }
              && events(.deleted, doomed) == 1)
        check("S-006 no confirmation dialog", panel.attachedSheet == nil && NSApp.modalWindow == nil
              && NSApp.windows.filter(\.isVisible).count == windowsBefore && panel.isKeyWindow)
        check("S-006 the neighbor is selected, so the next ⌘⌫ works at once", tasks.selection == order[2])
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
        controller.close()
        try? await Task.sleep(for: .seconds(0.4))
        await open()
        sendKeyEquivalent("z", in: panel)
        check("S-007 the undo stack survives closing and opening the panel", added.flatMap { store.task($0) } == nil)
        check("S-007 undo works while «Новая задача» has focus", fieldEditorOwner() === tasks.addField)

        // S-008
        let menu = FooterMenu.make(for: tasks)
        let items = menu.items.filter { !$0.isSeparatorItem }
        check("S-008 the menu has Отменить, Повторить, Настройки…, Завершить Barlist",
              items.map(\.title) == [tasks.undoManager.undoMenuItemTitle, tasks.undoManager.redoMenuItemTitle, "Настройки…", "Завершить Barlist"]
              && items[0].title.hasPrefix("Отменить") && items[1].title.hasPrefix("Повторить"), "\(items.map(\.title))")
        check("S-008 the menu shows ⌘Z, ⇧⌘Z, ⌘, and ⌘Q",
              items.map(\.keyEquivalent) == ["z", "z", ",", "q"]
              && items.map(\.keyEquivalentModifierMask) == [[.command], [.command, .shift], [.command], [.command]])
        check("S-008 Повторить is enabled exactly when there is something to redo",
              items[0].isEnabled == tasks.undoManager.canUndo && items[1].isEnabled == tasks.undoManager.canRedo && items[1].isEnabled)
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
        case `return`, escape, down, up, space, delete

        var code: UInt16 {
            switch self {
            case .return: 36
            case .escape: 53
            case .down: 125
            case .up: 126
            case .space: 49
            case .delete: 51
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
            }
        }
    }

    /// A real key press, through NSApp like one from the keyboard.
    static func press(_ key: Key, command: Bool = false, in window: NSWindow) {
        var flags: NSEvent.ModifierFlags = command ? [.command] : []
        if key == .down || key == .up { flags.insert([.numericPad, .function]) }
        post(characters: key.characters, code: key.code, flags: flags, to: window)
    }

    static func typeText(_ text: String, into window: NSWindow) {
        for character in text {
            post(characters: String(character), code: 0, flags: [], to: window)
        }
    }

    static func sendKeyEquivalent(_ key: String, shift: Bool = false, in window: NSWindow) {
        let code: UInt16 = switch key { case "z": 6; case "q": 12; default: 0 }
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

    private static func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for subview in view.subviews { if let match = find(type, in: subview) { return match } }
        return nil
    }

    // MARK: Helpers

    /// Waits up to a second for SwiftUI to show what an action asked for.
    static func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<20 where !condition() {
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
