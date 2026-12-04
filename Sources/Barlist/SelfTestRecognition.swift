import AppKit
import BarlistKit

/// Self-test steps for M7 Recognition: the due date from the text (S-060),
/// the due date in the row (S-061), the phone number to copy (S-062).
extension SelfTest {
    // MARK: S-060

    static func dueDateChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        await openPanel(delegate)
        guard let outline = panel.contentView.flatMap({ Snapshot.findOutline(in: $0) }) else {
            check("S-060 setup: the outline", false)
            return
        }
        func rows() -> [TreeItem] { (0..<outline.numberOfRows).compactMap { (outline.item(atRow: $0) as? TreeNode)?.item } }
        func synced() async { await waitUntil { rows() == tasks.visible } }
        func rowMenu(_ item: TreeItem) -> NSMenu? {
            guard let row = rows().firstIndex(of: item) else { return nil }
            return outline.menuProvider?(row)
        }
        func run(_ item: NSMenuItem?) {
            if let item, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        }
        let today = store.now()
        let december20 = DueDateParser.date(day: 20, month: 12, year: nil, today: today)
        let december25 = DueDateParser.date(day: 25, month: 12, year: nil, today: today)

        // Typed into «Новая задача», as a person types it.
        tasks.focusNewTask()
        tasks.setExpanded(.inbox, true)
        await waitUntil { fieldEditorOwner(panel) === tasks.addField }
        typeText("20 декабря созвониться с директором Симплекс +79264265555", into: panel)
        press(.return, in: panel)
        await waitUntil { tasks.rows.first?.title.hasPrefix("Созвониться") == true }
        let task = tasks.rows.first
        check("S-060 «20 декабря созвониться…» adds «Созвониться с директором Симплекс +79264265555» due 20 December",
              task?.title == "Созвониться с директором Симплекс +79264265555" && task?.dueDate == december20 && december20 != nil,
              "«\(task?.title ?? "nil")» due \(task?.dueDate.map { "\($0)" } ?? "nil")")
        guard let task else { return }
        let item = TreeItem.task(task.uid)
        let plain = store.add("Позвонить завтра в понедельник")
        check("S-060 a task without an explicit date is plain text", plain?.title == "Позвонить завтра в понедельник" && plain?.dueDate == nil)

        // Rename with a new date: new due date, the date leaves the title.
        await synced()
        tasks.select(item)
        press(.return, in: panel)
        await waitUntil(timeout: 2) { tasks.renameField != nil && fieldEditorOwner(panel) === tasks.renameField }
        let shown = tasks.renameField?.stringValue
        tasks.renameField?.currentEditor()?.selectAll(nil)
        typeText("Созвониться с директором 25.12", into: panel)
        press(.return, in: panel)
        await waitUntil { tasks.editing == nil }
        check("S-060 the rename field shows the title without the date; renaming with «25.12» moves the due date and drops the date from the title",
              shown == "Созвониться с директором Симплекс +79264265555" && task.title == "Созвониться с директором" && task.dueDate == december25,
              "field «\(shown ?? "nil")», «\(task.title)» due \(task.dueDate.map { "\($0)" } ?? "nil")")
        sendKeyEquivalent("z", in: panel)
        check("S-007 ⌘Z after the rename brings back the title and the due date together",
              task.title == "Созвониться с директором Симплекс +79264265555" && task.dueDate == december20)

        // «Убрать срок» in the row menu and the «…» menu, ⇧⌘D, then ⌘Z.
        await synced()
        let clear = rowMenu(item)?.items.first { $0.title == "Убрать срок" }
        check("S-060 the row menu offers «Убрать срок» with ⇧⌘D for a task with a due date, not for one without",
              clear?.keyEquivalent == "d" && clear?.keyEquivalentModifierMask == [.command, .shift] && clear?.isEnabled == true
              && plain.flatMap { rowMenu(.task($0.uid)) }?.items.contains { $0.title == "Убрать срок" } == false)
        run(clear)
        check("S-060 «Убрать срок» removes the due date, keeps the title; «Отменить изменение срока»",
              task.dueDate == nil && task.title == "Созвониться с директором Симплекс +79264265555"
              && tasks.undoManager.undoMenuItemTitle == "Отменить изменение срока")
        sendKeyEquivalent("z", in: panel)
        check("S-007 ⌘Z brings the due date back", task.dueDate == december20)
        tasks.select(item)
        let footer = FooterMenu.make(for: tasks).items.first { $0.title == "Убрать срок" }
        sendKeyEquivalent("d", shift: true, in: panel)
        check("S-060 «…» has «Убрать срок» for the selected task; ⇧⌘D does it",
              footer?.isEnabled == true && footer?.keyEquivalent == "d" && task.dueDate == nil, "due \(task.dueDate.map { "\($0)" } ?? "nil")")
        sendKeyEquivalent("z", in: panel)
        check("S-060 the order stays as people set it: the new task is still on top",
              task.dueDate == december20 && tasks.rows.first?.uid == plain?.uid && tasks.rows.dropFirst().first?.uid == task.uid)

        store.delete(task.uid)
        if let plain { store.delete(plain.uid) }
        controller.close()
    }

    // MARK: S-061

    static func dueRowChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        let clock = store.now
        await openPanel(delegate)
        guard let outline = panel.contentView.flatMap({ Snapshot.findOutline(in: $0) }) else {
            check("S-061 setup: the outline", false)
            return
        }
        func rows() -> [TreeItem] { (0..<outline.numberOfRows).compactMap { (outline.item(atRow: $0) as? TreeNode)?.item } }
        func synced() async { await waitUntil { rows() == tasks.visible } }
        func rowView(_ item: TreeItem) -> TreeRowView? {
            rows().firstIndex(of: item).flatMap { outline.rowView(atRow: $0, makeIfNecessary: false) as? TreeRowView }
        }
        func height(_ item: TreeItem) -> CGFloat { rows().firstIndex(of: item).map { outline.rect(ofRow: $0).height } ?? -1 }
        let calendar = store.calendar
        let now = clock()
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return }
        let parts = calendar.dateComponents([.day, .month], from: tomorrow)
        let typed = "Сдать отчёт \(parts.day ?? 1).\(String(format: "%02d", parts.month ?? 1))"

        tasks.focusNewTask()
        tasks.setExpanded(.inbox, true)
        guard let task = store.add(typed), let long = store.add(SeedData.longExample + " 20.12") else {
            check("S-061 setup: two tasks with due dates", false)
            return
        }
        let item = TreeItem.task(task.uid), longItem = TreeItem.task(long.uid)
        await synced()
        let label = tasks.dueLabel(task)
        check("S-061 a task due tomorrow shows its short date in grey, with «Срок: …» as hover help",
              task.dueDate == tomorrow && label?.state == .future && label?.text == DueLabel(due: tomorrow, today: now, calendar: calendar).text
              && rowView(item)?.dueTip?.text == label?.help && label?.help.hasPrefix("Срок: ") == true,
              "\(label.map { "\($0.state) «\($0.text)»" } ?? "nil"), tip «\(rowView(item)?.dueTip?.text ?? "nil")»")

        // The long task wraps beside the date, not under it (S-053 rows).
        if let row = rows().firstIndex(of: longItem), let due = tasks.dueText(longItem) {
            let cell = outline.frameOfCell(atColumn: 0, row: row).width
            let beside = TitleMetrics.rowHeight(long.title, width: TitleMetrics.titleWidth(cellWidth: cell, due: due), maxLines: 2)
            check("S-061 a long title wraps beside the due date, which keeps its width",
                  height(longItem) == beside && TitleMetrics.titleWidth(cellWidth: cell, due: due) < TitleMetrics.titleWidth(cellWidth: cell),
                  "height \(height(longItem)), wanted \(beside)")
        }

        // Midnight: «Сегодня», without a relaunch.
        let version = tasks.version
        store.now = { now.addingTimeInterval(86_400) }
        NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil)
        await waitUntil { tasks.dueLabel(task)?.state == .today }
        await synced()
        check("S-061 at midnight the row says «Сегодня» (accent), without a relaunch",
              tasks.dueLabel(task)?.state == .today && tasks.dueLabel(task)?.text == "Сегодня" && tasks.version > version
              && rowView(item)?.dueTip?.text == tasks.dueLabel(task)?.help)

        // The Mac wakes a day later: overdue, red.
        store.now = { now.addingTimeInterval(2 * 86_400) }
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
        await waitUntil { tasks.dueLabel(task)?.state == .overdue }
        check("S-061 after a wake on a later day the date is overdue (red), VoiceOver says «просрочено»",
              tasks.dueLabel(task)?.state == .overdue && tasks.dueLabel(task)?.accessibility.hasPrefix("просрочено, срок ") == true)

        store.now = clock
        NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil)
        await waitUntil { tasks.dueLabel(task)?.state == .future }
        check("S-061 back on today the date is in the future again", tasks.dueLabel(task)?.state == .future)

        store.delete(task.uid)
        store.delete(long.uid)
        controller.close()
    }

    // MARK: S-062

    static func phoneChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        await openPanel(delegate)
        guard let outline = panel.contentView.flatMap({ Snapshot.findOutline(in: $0) }) else {
            check("S-062 setup: the outline", false)
            return
        }
        // A scratch pasteboard: the person's clipboard stays as it was.
        let board = NSPasteboard(name: NSPasteboard.Name("com.anton.barlist.selftest"))
        board.clearContents()
        tasks.pasteboard = board
        defer {
            tasks.pasteboard = .general
            board.releaseGlobally()
        }
        func rows() -> [TreeItem] { (0..<outline.numberOfRows).compactMap { (outline.item(atRow: $0) as? TreeNode)?.item } }
        func synced() async { await waitUntil { rows() == tasks.visible } }
        func rowMenu(_ item: TreeItem) -> NSMenu? {
            guard let row = rows().firstIndex(of: item) else { return nil }
            return outline.menuProvider?(row)
        }
        func run(_ item: NSMenuItem?) {
            if let item, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        }
        func label(_ item: TreeItem) -> TitleLabelField? {
            guard let row = rows().firstIndex(of: item), let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: false) else { return nil }
            func find(_ view: NSView) -> TitleLabelField? {
                if let label = view as? TitleLabelField { return label }
                return view.subviews.lazy.compactMap(find).first
            }
            return find(cell)
        }
        /// A real click: the view the window finds under the point gets it.
        func click(at point: NSPoint) -> NSView? {
            func event(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            }
            guard let down = event(.leftMouseDown), let up = event(.leftMouseUp),
                  let hit = panel.contentView?.superview?.hitTest(point) else { return nil }
            NSApp.postEvent(up, atStart: false)
            hit.mouseDown(with: down)
            return hit
        }

        tasks.focusNewTask()
        tasks.setExpanded(.inbox, true)
        guard let task = store.add("Курьер 8 (926) 426-55-55"), let two = store.add("Позвонить +79264265555 или +7 916 123 45 67"),
              let none = store.add("Купить хлеб") else {
            check("S-062 setup: tasks with and without numbers", false)
            return
        }
        let item = TreeItem.task(task.uid)
        await synced()
        tasks.select(.inbox)
        await waitUntil { label(item)?.phones.isEmpty == false }
        guard let field = label(item), let phone = field.phones.first, let rect = field.rects(of: phone).first else {
            check("S-062 the number in the title is found and drawn", false, "phones \(label(item)?.phones.map(\.text) ?? [])")
            return
        }
        let color = field.accentRun?.attributedStringValue.attribute(.foregroundColor, at: phone.range.location, effectiveRange: nil) as? NSColor
        check("S-062 the number is found as typed and drawn in the accent color",
              phone.text == "8 (926) 426-55-55" && color == NSColor(Palette.accentText), "\(phone.text), color \(color.map { "\($0)" } ?? "nil")")

        let hit = click(at: field.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil))
        await waitUntil { board.string(forType: .string) != nil }
        check("S-062 a click on the number copies it as typed; the selection stays and no rename starts; «Номер скопирован»",
              hit === field && board.string(forType: .string) == "8 (926) 426-55-55" && tasks.selection == .inbox && tasks.editing == nil
              && tasks.notice == "Номер скопирован",
              "hit \(hit.map { "\(type(of: $0))" } ?? "nil"), board «\(board.string(forType: .string) ?? "nil")», selection \(tasks.selection.map { "\($0)" } ?? "nil")")

        // The rest of the title still selects the row (S-050).
        let start = field.convert(NSPoint(x: field.bounds.minX + 8, y: rect.midY), to: nil)
        let other = click(at: start)
        await waitUntil { tasks.selection == item }
        check("S-062 a click on the rest of the title selects the row as before", !(other is TitleLabelField) && tasks.selection == item,
              "hit \(other.map { "\(type(of: $0))" } ?? "nil")")
        await waitUntil(timeout: 3) { tasks.notice == nil }
        check("S-062 «Номер скопирован» goes away by itself", tasks.notice == nil)

        board.clearContents()
        let copy = rowMenu(item)?.items.first { $0.title == "Скопировать номер" }
        check("S-062 the row menu has «Скопировать номер» with ⇧⌘C only for a task with a number",
              copy?.keyEquivalent == "c" && copy?.keyEquivalentModifierMask == [.command, .shift] && !(copy?.hasSubmenu ?? true)
              && rowMenu(.task(none.uid))?.items.contains { $0.title == "Скопировать номер" } == false)
        run(copy)
        check("S-062 «Скопировать номер» copies it", board.string(forType: .string) == "8 (926) 426-55-55")

        let several = rowMenu(.task(two.uid))?.items.first { $0.title == "Скопировать номер" }?.submenu?.items ?? []
        check("S-062 two numbers: a submenu with each, the first with ⇧⌘C",
              several.map(\.title) == ["+79264265555", "+7 916 123 45 67"] && several.first?.keyEquivalent == "c")
        run(several.last)
        check("S-062 picking the second copies the second", board.string(forType: .string) == "+7 916 123 45 67")

        board.clearContents()
        tasks.select(item)
        let footer = FooterMenu.make(for: tasks).items.first { $0.title == "Скопировать номер" }
        sendKeyEquivalent("c", shift: true, in: panel)
        await waitUntil { board.string(forType: .string) != nil }
        tasks.select(.task(none.uid))
        let footerNone = FooterMenu.make(for: tasks).items.contains { $0.title == "Скопировать номер" }
        check("S-062 «…» offers «Скопировать номер» only when the selected task has a number; ⇧⌘C copies it",
              footer != nil && !footerNone && board.string(forType: .string) == "8 (926) 426-55-55",
              "board «\(board.string(forType: .string) ?? "nil")»")

        tasks.beginRename(item)
        await waitUntil(timeout: 2) { tasks.renameField != nil }
        check("S-062 in the rename field the number is plain text, still in the title",
              tasks.renameField?.stringValue == "Курьер 8 (926) 426-55-55"
              && (tasks.renameField?.attributedStringValue.attribute(.foregroundColor, at: 10, effectiveRange: nil) as? NSColor) != NSColor(Palette.accentText))
        tasks.cancelRename()

        for uid in [task.uid, two.uid, none.uid] { store.delete(uid) }
        controller.close()
    }
}
