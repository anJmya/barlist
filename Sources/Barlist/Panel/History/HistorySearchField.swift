import AppKit
import SwiftUI

/// «Поиск в Истории» (S-023): the system search field. Every keystroke
/// narrows the list; ↑ and ↓ move the selection in the list while typing
/// goes on; Esc clears the field, and on an empty field closes the panel.
struct HistorySearchField: NSViewRepresentable {
    let history: HistoryController

    func makeNSView(context: Context) -> NSSearchField {
        let field = WindowAwareSearchField()
        field.placeholderString = "Поиск в Истории"
        field.setAccessibilityLabel("Поиск в Истории")
        field.font = .preferredFont(forTextStyle: .body)
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.stringValue = history.query
        field.onWindow = { [history] field in
            DispatchQueue.main.async { history.searchFieldAppeared(field) }
        }
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.history = history
        if field.stringValue != history.query {
            field.stringValue = history.query
            // Typing goes on at the end, not over a selected query.
            if let editor = field.currentEditor() { editor.selectedRange = NSRange(location: (history.query as NSString).length, length: 0) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(history: history) }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var history: HistoryController
        init(history: HistoryController) { self.history = history }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            history.query = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)):
                history.moveSelection(by: 1)
                return true
            case #selector(NSResponder.moveUp(_:)):
                history.moveSelection(by: -1)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                // Esc clears the field; on an empty field it closes the panel.
                guard !history.query.isEmpty else { return false }
                history.query = ""
                (control as? NSSearchField)?.stringValue = ""
                return true
            default:
                return false
            }
        }
    }
}

/// Tells its owner when it joins a window, so focus can be set then.
final class WindowAwareSearchField: NSSearchField {
    var onWindow: ((NSSearchField) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { onWindow?(self) }
    }
}
