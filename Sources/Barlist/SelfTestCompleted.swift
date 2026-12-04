import AppKit
import BarlistKit

/// Self-test steps for S-043: when a done task leaves the list. They change
/// the real setting and put the person's choice back at the end.
extension SelfTest {
    static func completedModeChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        let setting = CompletedTasks.shared
        let saved = setting.mode
        defer { setting.mode = saved }

        // The Settings row itself is checked by the `settings` snapshot:
        // SwiftUI builds the Picker's accessibility only for a real client.
        setting.mode = .afterDelay
        check("S-043 the three choices are «Сразу», «Через 2 секунды», «Никогда (вниз списка)»",
              CompletedTaskMode.allCases.map(\.title) == ["Сразу", "Через 2 секунды", "Никогда (вниз списка)"])
        setting.mode = .never
        await waitUntil { setting.mode == .never }
        check("S-043 «Никогда» applies at once and is saved",
              setting.mode == .never && UserDefaults.standard.string(forKey: CompletedTasks.modeKey) == "never"
              && store.keepsDoneSince != nil)

        // «Сразу».
        setting.mode = .immediately
        let quick = store.add("Сразу уходит")
        await openPanel(delegate)
        if let quick { tasks.select(task: quick.uid) }
        press(.space, in: panel)
        check("S-043 «Сразу»: Space and the row leaves at once", quick.map { store.task($0.uid)?.completedAt != nil && !tasks.tree.contains(.task($0.uid)) } == true)
        sendKeyEquivalent("z", in: panel)
        check("S-043 «Сразу»: ⌘Z brings it back", quick.map { tasks.tree.contains(.task($0.uid)) && store.task($0.uid)?.completedAt == nil } == true)

        // «Никогда».
        setting.mode = .never
        let first = store.add("Вторая сверху")
        let top = store.add("Первая сверху")
        tasks.setExpanded(.inbox, true)
        guard let first, let top else { return check("S-043 setup", false) }
        tasks.select(task: top.uid)
        press(.space, in: panel)
        check("S-043 «Никогда»: the done row first keeps its place", tasks.tree.children(of: .inbox).first == .task(top.uid)
              && store.task(top.uid)?.completedAt != nil)
        // The app's own 2 s timer.
        await waitUntil(timeout: 4) {
            tasks.tree.children(of: .inbox).last == .task(top.uid) && tasks.selection == .task(first.uid)
        }
        let inbox = tasks.tree.children(of: .inbox)
        check("S-043 «Никогда»: after 2 s it goes to the bottom of its list and stays, the selection on the row in its place",
              inbox.last == .task(top.uid) && inbox.first == .task(first.uid) && tasks.selection == .task(first.uid),
              "\(inbox.map(tasks.title(of:)))")
        check("S-043 «Никогда»: it is not in History yet", !tasks.history.entries.contains { $0.taskUID == top.uid })
        tasks.select(task: top.uid)
        check("S-043 moves are off on a done row", !tasks.canMoveSelected(.up) && !tasks.canMoveSelected(.intoProjectAbove))
        let clear = FooterMenu.make(for: tasks).items.first { $0.title == "Убрать выполненные" }
        check("S-043 «Убрать выполненные» (⌘K) is in the «…» menu", clear?.isEnabled == true && clear?.keyEquivalent == "k")
        commandKey("k", code: 40, in: panel)
        check("S-043 ⌘K sends the done rows to History", !tasks.tree.contains(.task(top.uid))
              && tasks.history.entries.contains { $0.taskUID == top.uid } && !tasks.canClearDone)
        check("S-043 the undo menu says «Отменить уборку выполненных»", tasks.undoManager.undoMenuItemTitle == "Отменить уборку выполненных")
        sendKeyEquivalent("z", in: panel)
        check("S-043 ⌘Z brings them back to the list", tasks.tree.children(of: .inbox).last == .task(top.uid)
              && !tasks.history.entries.contains { $0.taskUID == top.uid })
        tasks.select(task: top.uid)
        press(.space, in: panel)
        check("S-043 Space on a done row puts it back in work, at its old place",
              store.task(top.uid)?.completedAt == nil && tasks.tree.children(of: .inbox).first == .task(top.uid))

        // Leaving «Никогда» sends what is left to History.
        tasks.toggleComplete(first.uid)
        tasks.endGracePeriods()
        check("S-043 setup: a done row stays in «Никогда»", tasks.tree.contains(.task(first.uid)))
        setting.mode = .afterDelay
        check("S-043 leaving «Никогда» sends the done rows to History", !tasks.tree.contains(.task(first.uid))
              && tasks.history.entries.contains { $0.taskUID == first.uid } && store.keepsDoneSince == nil
              && FooterMenu.make(for: tasks).items.allSatisfy { $0.title != "Убрать выполненные" })
        controller.close()
    }
}
