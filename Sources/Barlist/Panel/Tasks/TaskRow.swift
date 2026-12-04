import BarlistKit
import SwiftUI

/// One task: the circle (S-004), the title or the rename field (S-005), and
/// the due date at the right (S-061).
/// Takes plain values and closures, so the outline view (TaskTreeView) can
/// host it in its cells; the outline draws the selection behind it.
struct TaskRow: View {
    static let height: CGFloat = 28
    /// With «Введите название…» under the field.
    static let heightWithMessage: CGFloat = 48
    /// The circle and the folder take the same width, so titles line up across levels.
    static let iconWidth: CGFloat = 20

    let title: String
    let isDone: Bool
    /// The due date as the row shows it; hidden while renaming.
    var due: DueLabel? = nil
    let isSelected: Bool
    let isEditing: Bool
    let renameIsEmpty: Bool
    var renameRequest = 0
    var onToggle: () -> Void
    var onRenameCommand: (TitleField.Command, NSTextField) -> Bool = { _, _ in false }
    var onRenameEnd: (NSTextField) -> Void = { _ in }
    var onRenameAppear: (NSTextField) -> Void = { _ in }
    var onRenameChange: (String) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // S-053: the title wraps; the circle stays on its first line.
            HStack(alignment: .top, spacing: Space.sm) {
                CompletionCircle(isDone: isDone, onSelectedRow: isSelected && !isEditing, action: onToggle)
                    .frame(height: TitleMetrics.lineHeight)
                if isEditing {
                    TitleField(text: title, accessibilityLabel: "Название задачи", bordered: false, wraps: true,
                               onCommand: onRenameCommand, onEndEditing: onRenameEnd, onAppear: onRenameAppear,
                               onTextChange: onRenameChange, focusRequest: renameRequest)
                } else {
                    TaskTitleLabel(title: title, maxLines: isSelected ? nil : TitleMetrics.collapsedLines,
                                   isDone: isDone, color: titleColor)
                    if let due {
                        // S-061: on the first line, at the right; the title wraps beside it.
                        Text(due.text)
                            .font(Font(TitleMetrics.dueFont))
                            .foregroundStyle(dueStyle(due))
                            .lineLimit(1)
                            .frame(width: TitleMetrics.dueWidth(due.text), height: TitleMetrics.lineHeight, alignment: .trailing)
                            .accessibilityLabel(isDone ? due.spoken : due.accessibility)
                    }
                }
            }
            .padding(.vertical, TitleMetrics.inset)
            if isEditing && renameIsEmpty {
                Text("Введите название задачи")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.leading, TaskRow.iconWidth + Space.sm)
                    .padding(.bottom, Space.xs)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Red for a passed day, the accent for today, grey otherwise; grey for
    /// a done task; the text color on the selection.
    private func dueStyle(_ due: DueLabel) -> AnyShapeStyle {
        if isSelected { return AnyShapeStyle(Palette.onAccent) }
        if isDone { return AnyShapeStyle(.secondary) }
        return switch due.state {
        case .overdue: AnyShapeStyle(Color(nsColor: .systemRed))
        case .today: AnyShapeStyle(Palette.accentText)
        case .future: AnyShapeStyle(.secondary)
        }
    }

    private var titleColor: NSColor {
        if isSelected && !isEditing { return NSColor(Palette.onAccent) }
        return isDone ? .secondaryLabelColor : .labelColor
    }
}

/// How a task title wraps (S-053): up to 2 lines, cut with "…" at the end;
/// the selected task and the rename field show it all. One AppKit text
/// field measures every title, the same kind that draws it, so the outline's
/// row heights match what the rows show.
@MainActor
enum TitleMetrics {
    static let collapsedLines = 2
    /// The body size as a plain system font: the text-style font makes
    /// AppKit hyphenate Russian words, which the rename field would not.
    static let font = NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize)
    private static let sizer = TitleLabelField()
    /// One line of the body font.
    static let lineHeight: CGFloat = textHeight("Ag", width: .greatestFiniteMagnitude, maxLines: 1)
    /// Above and below the text, so one line sits in the middle of a 28 pt row.
    static var inset: CGFloat { (TaskRow.height - lineHeight) / 2 }

    /// The text's height at `width`; nil lines: all of it.
    /// Whole words only, as the rename field wraps: no hyphens.
    static let paragraph: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        style.hyphenationFactor = 0
        style.usesDefaultHyphenation = false
        return style
    }()

    static func textHeight(_ text: String, width: CGFloat, maxLines: Int?) -> CGFloat {
        sizer.attributedStringValue = NSAttributedString(string: text.isEmpty ? " " : text,
                                                         attributes: [.font: font, .paragraphStyle: paragraph])
        sizer.maximumNumberOfLines = maxLines ?? 0
        sizer.preferredMaxLayoutWidth = max(width, 1)
        return ceil(sizer.intrinsicContentSize.height)
    }

    /// A task row's height; never less than the one-line 28 pt.
    static func rowHeight(_ text: String, width: CGFloat, maxLines: Int?) -> CGFloat {
        max(TaskRow.height, textHeight(text, width: width, maxLines: maxLines) + 2 * inset)
    }

    /// The title's width in a task row whose cell is `cellWidth` wide
    /// (TreeRowContent's padding, the circle and the gap after it, and the
    /// due date with its gap when the row shows one).
    static func titleWidth(cellWidth: CGFloat, due: String? = nil) -> CGFloat {
        cellWidth - Space.xs - Space.lg - TaskRow.iconWidth - Space.sm - (due.map { dueWidth($0) + Space.sm } ?? 0)
    }

    /// The due date's font (S-061): a step smaller than the title, digits all one width.
    static let dueFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .regular)

    /// The due date's width; the row and the outline's height measure agree on it.
    static func dueWidth(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: dueFont]).width)
    }
}

/// A wrapping label that never takes the mouse: clicks go to the outline (S-050).
final class TitleLabelField: NSTextField {
    convenience init() {
        self.init(frame: .zero)
        isEditable = false
        isSelectable = false
        isBordered = false
        drawsBackground = false
        font = TitleMetrics.font
        cell?.wraps = true
        cell?.isScrollable = false
        cell?.truncatesLastVisibleLine = true
        lineBreakMode = .byWordWrapping
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A task's title: up to `maxLines` lines (nil: all), "…" at the end of the last.
struct TaskTitleLabel: NSViewRepresentable {
    let title: String
    let maxLines: Int?
    let isDone: Bool
    let color: NSColor

    func makeNSView(context: Context) -> TitleLabelField { TitleLabelField() }

    func updateNSView(_ label: TitleLabelField, context: Context) {
        var attributes: [NSAttributedString.Key: Any] = [.font: TitleMetrics.font, .foregroundColor: color,
                                                         .paragraphStyle: TitleMetrics.paragraph]
        if isDone { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        let text = NSAttributedString(string: title, attributes: attributes)
        if label.attributedStringValue != text { label.attributedStringValue = text }
        label.maximumNumberOfLines = maxLines ?? 0
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TitleLabelField, context: Context) -> CGSize? {
        let width = proposal.width ?? TitleMetrics.textHeight(title, width: .greatestFiniteMagnitude, maxLines: 1)
        return CGSize(width: width, height: TitleMetrics.textHeight(title, width: width, maxLines: maxLines))
    }
}

/// A row's title on one line, cut in the middle when long. When it is cut,
/// hovering shows the whole title (and only then, as in Finder). In the
/// tree the row view shows it (`showsHelp` false): clicks pass the cells.
struct RowTitle: View {
    let title: String
    var showsHelp = true
    var onTruncation: (Bool) -> Void = { _ in }
    @State private var shownWidth: CGFloat = 0
    @State private var fullWidth: CGFloat = 0

    private var isTruncated: Bool { fullWidth > shownWidth + 0.5 }

    var body: some View {
        Text(title)
            .lineLimit(1)
            .truncationMode(.middle)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { shownWidth = $0 }
            .background {
                // The width the whole title wants, with the same font.
                Text(title)
                    .lineLimit(1)
                    .fixedSize()
                    .hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fullWidth = $0 }
            }
            .help(showsHelp && isTruncated ? title : "")
            .onChange(of: isTruncated, initial: true) { onTruncation(isTruncated) }
    }
}

/// The circle: empty, or filled with the accent and a checkmark when done
/// (shape and color, not color alone).
private struct CompletionCircle: View {
    let isDone: Bool
    let onSelectedRow: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                .font(.body)
                .foregroundStyle(color)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: TaskRow.iconWidth)
        }
        .buttonStyle(.plain)
        .help("Выполнить задачу (Пробел)")
        .accessibilityLabel("Выполнить")
        .accessibilityValue(isDone ? "выполнена" : "не выполнена")
    }

    private var color: AnyShapeStyle {
        if onSelectedRow { return AnyShapeStyle(Palette.onAccent) }
        return isDone ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.secondary)
    }
}
