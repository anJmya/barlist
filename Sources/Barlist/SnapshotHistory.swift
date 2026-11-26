import BarlistKit
import Foundation

/// The History pages of snapshot mode (S-020 to S-024).
extension Snapshot {
    static let historyPages = ["panel-history"]

    /// Puts the panel in the state a History page shows.
    static func showHistory(_ page: String, tasks: TaskListController) {
        guard historyPages.contains(page) else { return }
        tasks.show(.history)
        switch page {
        case "panel-history":
            // The second line selected, so the selection shows.
            tasks.history.moveSelection(by: 1)
            tasks.history.moveSelection(by: 1)
        default: break
        }
    }

    static func hideHistory(_ page: String, tasks: TaskListController) {
        guard historyPages.contains(page) else { return }
        tasks.show(.tasks)
    }
}
