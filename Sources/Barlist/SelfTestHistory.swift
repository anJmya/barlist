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
              menu.contains("Настройки…") && menu.last == "Завершить Barlist" && menu.first?.hasPrefix("Отменить") == true, "\(menu)")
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
        history.filter = .completed
        check("S-021 «Выполненные» shows only done lines", !history.rows.isEmpty && history.rows.allSatisfy { $0.kind == .completed })
        history.filter = .deleted
        await open()
        commandKey("2", code: 19, in: panel)
        await waitUntil { filterControl() != nil }
        await waitUntil { filterControl()?.selectedSegment == 2 }
        check("S-021 the filter is remembered until the next open", history.filter == .deleted && filterControl()?.selectedSegment == 2
              && history.rows.allSatisfy(\.isDeleted))
        history.filter = .all
        controller.close()
    }

    static func allViews<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { allViews(type, in: $0) }
    }

    /// ⌘ and a key, by key position (digits and letters in any layout).
    static func commandKey(_ key: String, code: UInt16, shift: Bool = false, in window: NSWindow) {
        let flags: NSEvent.ModifierFlags = shift ? [.command, .shift] : [.command]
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
