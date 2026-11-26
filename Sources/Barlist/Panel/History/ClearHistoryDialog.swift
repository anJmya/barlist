import AppKit
import BarlistKit

/// «Очистить Историю?» (S-024), the app's only irreversible action, so the
/// only confirmation dialog. A sheet on the panel. «И выполненные (N)»
/// changes the count in the text. «Очистить» has no Return: an extra key
/// press must never erase anything. Esc and «Отменить» close it.
final class ClearHistoryDialog: NSObject {
    let alert = NSAlert()
    let deleted: Int
    let completed: Int

    init(deleted: Int, completed: Int) {
        self.deleted = deleted
        self.completed = completed
        super.init()
        alert.alertStyle = .warning
        alert.messageText = "Очистить Историю?"
        let clear = alert.addButton(withTitle: "Очистить")
        clear.hasDestructiveAction = true
        clear.keyEquivalent = ""
        let cancel = alert.addButton(withTitle: "Отменить")
        cancel.keyEquivalent = "\u{1b}"
        alert.showsSuppressionButton = completed > 0
        alert.suppressionButton?.title = "И выполненные (\(completed))"
        alert.suppressionButton?.state = .off
        alert.suppressionButton?.target = self
        alert.suppressionButton?.action = #selector(update)
        update()
    }

    var includesCompleted: Bool { alert.showsSuppressionButton && alert.suppressionButton?.state == .on }
    var count: Int { deleted + (includesCompleted ? completed : 0) }
    var clearButton: NSButton { alert.buttons[0] }
    var cancelButton: NSButton { alert.buttons[1] }

    @objc func update() {
        alert.informativeText = "\(Self.erased(count)). Это нельзя отменить."
        clearButton.isEnabled = count > 0
    }

    /// «1 задача будет стёрта навсегда», «3 задачи будут стёрты навсегда», «5 задач будут стёрты навсегда».
    static func erased(_ count: Int) -> String {
        switch RussianPlural.form(count) {
        case .one: "\(count) задача будет стёрта навсегда"
        case .few: "\(count) задачи будут стёрты навсегда"
        case .many: "\(count) задач будут стёрты навсегда"
        }
    }
}

/// Russian plural forms: 1 задача, 2 задачи, 5 задач (21 задача, 11 задач).
enum RussianPlural {
    enum Form { case one, few, many }

    static func form(_ count: Int) -> Form {
        let n = abs(count) % 100
        if (11...14).contains(n) { return .many }
        switch n % 10 {
        case 1: return .one
        case 2...4: return .few
        default: return .many
        }
    }
}
