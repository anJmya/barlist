import AppKit
import SwiftUI

/// A one-line AppKit text field for a task title: «Новая задача» at the top
/// of the panel and the inline rename field in a row. AppKit, so Return,
/// Esc and the arrows behave as in Finder and focus can be set exactly;
/// the outline view in M2 can use the same field in its cells.
struct TitleField: NSViewRepresentable {
    enum Command { case submit, cancel, up, down }

    var text: String = ""
    var placeholder: String = ""
    var accessibilityLabel: String
    var bordered = true
    /// The rename field of a task (S-053): the title wraps and the field grows; Return still saves.
    var wraps = false
    /// Return true when the command was used.
    var onCommand: (Command, NSTextField) -> Bool
    /// Editing ended some other way (focus left the field).
    var onEndEditing: ((NSTextField) -> Void)? = nil
    /// The field is in its window, or `focusRequest` changed: the owner focuses it.
    var onAppear: ((NSTextField) -> Void)? = nil
    /// Every change of the text, as it is typed.
    var onTextChange: ((String) -> Void)? = nil
    /// Change it to have `onAppear` called again (SwiftUI may keep the same field).
    var focusRequest = 0

    func makeNSView(context: Context) -> NSTextField {
        let field = FittingTitleField(string: text)
        field.setAccessibilityLabel(accessibilityLabel)
        field.isBordered = bordered
        field.isBezeled = bordered
        field.bezelStyle = .roundedBezel
        // The rename field keeps the title where it was, as in Finder: no bezel,
        // a text background and the focus ring around it.
        field.drawsBackground = true
        if !bordered { field.backgroundColor = .textBackgroundColor }
        field.focusRingType = .exterior
        field.font = .preferredFont(forTextStyle: .body)
        Self.setPlaceholder(placeholder, on: field)
        if wraps {
            field.usesSingleLineMode = false
            field.lineBreakMode = .byWordWrapping
            field.font = TitleMetrics.font
            field.cell?.isScrollable = false
            field.cell?.wraps = true
        } else {
            field.usesSingleLineMode = true
            field.lineBreakMode = .byTruncatingTail
            field.cell?.isScrollable = true
            field.cell?.wraps = false
        }
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.onWindow = { [onAppear] field in
            // After SwiftUI finishes this update.
            DispatchQueue.main.async { onAppear?(field) }
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if (field as? FittingTitleField)?.fullPlaceholder != placeholder { Self.setPlaceholder(placeholder, on: field) }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            if field.window != nil {
                DispatchQueue.main.async { [onAppear] in onAppear?(field) }
            }
        }
    }

    /// A long placeholder («Добавить в Работа › Сайт › …») is cut in the middle,
    /// so both ends of the path stay readable.
    private static func setPlaceholder(_ text: String, on field: NSTextField) {
        (field as? FittingTitleField)?.fullPlaceholder = text
    }

    /// A wrapping field is as tall as its whole text at the offered width.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSTextField, context: Context) -> CGSize? {
        guard wraps, let width = proposal.width else { return nil }
        let text = field.currentEditor()?.string ?? field.stringValue
        return CGSize(width: width, height: TitleMetrics.textHeight(text, width: width, maxLines: nil))
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: TitleField
        var focusRequest: Int

        init(parent: TitleField) {
            self.parent = parent
            focusRequest = parent.focusRequest
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard let field = control as? NSTextField else { return false }
            let command: Command? = switch selector {
            case #selector(NSResponder.insertNewline(_:)): .submit
            case #selector(NSResponder.cancelOperation(_:)): .cancel
            case #selector(NSResponder.moveUp(_:)): .up
            case #selector(NSResponder.moveDown(_:)): .down
            default: nil
            }
            // ⌥Return and ⌃Return would put a line break into a wrapping field; a title has none.
            if command == nil, [#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), #selector(NSResponder.insertLineBreak(_:))].contains(selector) {
                return true
            }
            guard let command else { return false }
            return parent.onCommand(command, field)
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            // A pasted line break becomes a space: a title is one paragraph.
            if let editor = field.currentEditor() as? NSTextView, editor.string.contains(where: \.isNewline) {
                let range = editor.selectedRange()
                editor.string = editor.string.map { $0.isNewline ? " " : String($0) }.joined()
                editor.setSelectedRange(range)
            }
            if parent.wraps { field.invalidateIntrinsicContentSize() }
            parent.onTextChange?(field.currentEditor()?.string ?? field.stringValue)
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.onEndEditing?(field)
        }
    }
}

/// Tells its owner when it lands in a window, so focus can be set then,
/// and fits its placeholder to its width with "…" in the middle.
final class FittingTitleField: NSTextField {
    var onWindow: ((NSTextField) -> Void)?
    /// The whole placeholder; `placeholderString` holds what fits.
    var fullPlaceholder = "" {
        didSet { if fullPlaceholder != oldValue { fitPlaceholder() } }
    }
    private var fittedWidth: CGFloat = -1

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { onWindow?(self) }
    }

    override func layout() {
        super.layout()
        if bounds.width != fittedWidth { fitPlaceholder() }
    }

    private func fitPlaceholder() {
        fittedWidth = bounds.width
        // The text area, less the caret's margin on each side.
        let available = (cell?.titleRect(forBounds: bounds).width ?? bounds.width) - 4
        let attributes: [NSAttributedString.Key: Any] = [.font: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)]
        func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: attributes).width }
        var fitted = fullPlaceholder
        if available > 0, width(fitted) > available {
            let characters = Array(fullPlaceholder)
            var keep = characters.count - 1
            repeat {
                let head = String(characters.prefix(keep - keep / 2))
                let tail = String(characters.suffix(keep / 2))
                fitted = head + "…" + tail
                keep -= 1
            } while keep > 1 && width(fitted) > available
        }
        if placeholderString != fitted { placeholderString = fitted }
    }
}
