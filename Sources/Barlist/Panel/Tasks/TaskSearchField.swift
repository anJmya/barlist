import AppKit
import SwiftUI

/// «Поиск в задачах» (S-032): the system search field, in the place of
/// «Новая задача» while a search is on. Every keystroke narrows the tree;
/// ↓ goes into the rows; Esc ends the search.
struct TaskSearchField: NSViewRepresentable {
    let controller: TaskListController

    func makeNSView(context: Context) -> NSSearchField {
        let field = WindowAwareSearchField()
        field.placeholderString = "Поиск в задачах"
        field.setAccessibilityLabel("Поиск в задачах")
        field.font = .preferredFont(forTextStyle: .body)
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.stringValue = controller.searchQuery
        field.onWindow = { [controller] field in
            DispatchQueue.main.async { controller.searchFieldAppeared(field) }
        }
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.controller = controller
        // SwiftUI may show the same field again for the next search.
        if controller.searchField !== field, field.window != nil {
            DispatchQueue.main.async { [controller] in controller.searchFieldAppeared(field) }
        }
        if field.stringValue != controller.searchQuery { field.stringValue = controller.searchQuery }
    }

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var controller: TaskListController
        init(controller: TaskListController) { self.controller = controller }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            controller.searchQuery = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)):
                if controller.selection == nil { controller.moveSelection(by: 1) } else { controller.focusList() }
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                controller.endSearch()
                return true
            default:
                return false
            }
        }
    }
}
