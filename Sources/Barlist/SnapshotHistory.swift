import BarlistKit
import Foundation

/// The History pages of snapshot mode (S-020 to S-024).
extension Snapshot {
    static let historyPages = ["panel-history", "panel-history-search", "panel-history-clear"]

    /// Puts the panel in the state a History page shows.
    static func showHistory(_ page: String, tasks: TaskListController) {
        guard historyPages.contains(page) else { return }
        tasks.show(.history)
        switch page {
        case "panel-history":
            // The second line selected, so the selection shows.
            tasks.history.moveSelection(by: 1)
            tasks.history.moveSelection(by: 1)
        case "panel-history-search":
            // S-023: a search with no match says so, with the query.
            tasks.history.query = "Отпуск в Италии"
        case "panel-history-clear":
            // S-024: «Очистить Историю?» on the panel.
            tasks.confirmClearHistory()
        default: break
        }
    }

    static func hideHistory(_ page: String, tasks: TaskListController) {
        guard historyPages.contains(page) else { return }
        tasks.history.query = ""
        tasks.clearDialog?.cancelButton.performClick(nil)
        tasks.show(.tasks)
    }
}
