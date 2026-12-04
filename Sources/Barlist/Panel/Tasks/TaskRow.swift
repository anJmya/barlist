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
    /// A click on a phone number in the title (S-062).
    var onPhoneClick: ((String) -> Void)? = nil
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
                                   isDone: isDone, color: titleColor, isSelected: isSelected, onPhoneClick: onPhoneClick)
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

/// A wrapping label that never takes the mouse: clicks go to the outline
/// (S-050), except on a phone number, which a click copies (S-062).
final class TitleLabelField: NSTextField {
    /// The phone numbers in the title, as the label shows them.
    var phones: [PhoneNumbers.Match] = [] {
        didSet { if phones != oldValue { window?.invalidateCursorRects(for: self) } }
    }
    /// A click on a phone number: the number as typed.
    var onPhoneClick: ((String) -> Void)?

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

    /// AppKit turns vibrancy off for a whole text field once one run has a
    /// non-label color, which draws that title lighter than its neighbors;
    /// forced on, the accent run turns pale. So the title draws vibrant with
    /// its numbers clear, and `accentRun`, a twin beside it (not inside:
    /// vibrancy passes to subviews) with no vibrancy, draws only the
    /// numbers, in the accent color, on the same layout (TitleLabelView).
    private var forcesVibrancy = false
    fileprivate var isAccentRun = false
    fileprivate(set) weak var accentRun: TitleLabelField?

    override var allowsVibrancy: Bool { isAccentRun ? false : forcesVibrancy || super.allowsVibrancy }

    /// Shows `text`; the runs at `ranges` in `accent` (nil: as they are in `text`).
    func show(_ text: NSAttributedString, accent: NSColor?, in ranges: [NSRange], maxLines: Int?) {
        maximumNumberOfLines = maxLines ?? 0
        guard let accent, !ranges.isEmpty, let run = accentRun else {
            forcesVibrancy = false
            accentRun?.isHidden = true
            if attributedStringValue != text { attributedStringValue = text }
            return
        }
        let base = NSMutableAttributedString(attributedString: text)
        let top = NSMutableAttributedString(attributedString: text)
        top.addAttribute(.foregroundColor, value: NSColor.clear, range: NSRange(location: 0, length: top.length))
        for range in ranges {
            base.addAttribute(.foregroundColor, value: NSColor.clear, range: range)
            top.addAttribute(.foregroundColor, value: accent, range: range)
        }
        forcesVibrancy = true
        if attributedStringValue != base { attributedStringValue = base }
        run.isHidden = false
        run.maximumNumberOfLines = maximumNumberOfLines
        if run.attributedStringValue != top { run.attributedStringValue = top }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !phones.isEmpty, let superview else { return nil }
        return phone(at: convert(point, from: superview)) != nil ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        // No selection, no rename: the number goes to the clipboard.
        if let phone = phone(at: convert(event.locationInWindow, from: nil)) { onPhoneClick?(phone.text) }
    }

    override func resetCursorRects() {
        for phone in phones {
            for rect in rects(of: phone) { addCursorRect(rect, cursor: .pointingHand) }
        }
    }

    /// The number under `point` (in this view), if the label shows it there.
    func phone(at point: NSPoint) -> PhoneNumbers.Match? {
        phones.first { phone in rects(of: phone).contains { $0.contains(point) } }
    }

    /// Where a number is drawn: one rect per line it takes, only on the
    /// lines the label shows. The cell lays text out with a 2 pt line
    /// fragment padding inside its drawing rect, as here.
    func rects(of phone: PhoneNumbers.Match) -> [NSRect] {
        guard let cell, phone.range.upperBound <= attributedStringValue.length else { return [] }
        let area = cell.drawingRect(forBounds: bounds)
        let storage = NSTextStorage(attributedString: attributedStringValue)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: area.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 2
        layout.addTextContainer(container)
        let glyphs = layout.glyphRange(forCharacterRange: phone.range, actualCharacterRange: nil)
        var rects: [NSRect] = []
        layout.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                       in: container) { rect, _ in
            var shown = rect.offsetBy(dx: area.minX, dy: area.minY)
            if !self.isFlipped { shown.origin.y = self.bounds.height - shown.maxY }
            // A line cut off by the 2-line limit is not on screen.
            if shown.maxY <= self.bounds.maxY + 0.5 && shown.minY >= self.bounds.minY - 0.5 { rects.append(shown) }
        }
        // The last shown line ends in "…" when cut: the number may be hidden under it.
        return rects
    }
}

/// A task's title: up to `maxLines` lines (nil: all), "…" at the end of the last.
/// The title and, beside it in the same frame, its accent run (S-062).
/// The mouse reaches the title only over a phone number.
final class TitleLabelView: NSView {
    let label = TitleLabelField()
    private let accentRun = TitleLabelField()

    override init(frame: NSRect) {
        super.init(frame: frame)
        accentRun.isAccentRun = true
        accentRun.isHidden = true
        label.accentRun = accentRun
        for field in [label, accentRun] {
            field.frame = bounds
            field.autoresizingMask = [.width, .height]
            addSubview(field)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The field's own insets, so SwiftUI places the text where it placed the field alone.
    override var alignmentRectInsets: NSEdgeInsets { label.alignmentRectInsets }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        return label.hitTest(convert(point, from: superview))
    }
}

/// Phone numbers in it are in the accent color (underlined on the
/// selection, where all text is white) and copy on a click (S-062).
struct TaskTitleLabel: NSViewRepresentable {
    let title: String
    let maxLines: Int?
    let isDone: Bool
    let color: NSColor
    var isSelected = false
    var onPhoneClick: ((String) -> Void)? = nil

    func makeNSView(context: Context) -> TitleLabelView { TitleLabelView() }

    func updateNSView(_ view: TitleLabelView, context: Context) {
        let label = view.label
        var attributes: [NSAttributedString.Key: Any] = [.font: TitleMetrics.font, .foregroundColor: color,
                                                         .paragraphStyle: TitleMetrics.paragraph]
        if isDone { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        let text = NSMutableAttributedString(string: title, attributes: attributes)
        let phones = PhoneNumbers.find(in: title)
        if isSelected {
            for phone in phones { text.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: phone.range) }
        }
        label.show(text, accent: isSelected ? nil : NSColor(Palette.accentText), in: phones.map(\.range), maxLines: maxLines)
        label.phones = phones
        label.onPhoneClick = onPhoneClick
        label.window?.invalidateCursorRects(for: label)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TitleLabelView, context: Context) -> CGSize? {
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
