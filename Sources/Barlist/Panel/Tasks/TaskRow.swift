import BarlistKit
import SwiftUI

/// One task: the circle (S-004) and the title, or the rename field (S-005).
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
    let isSelected: Bool
    let isEditing: Bool
    let renameIsEmpty: Bool
    var renameRequest = 0
    var onToggle: () -> Void
    var onRenameCommand: (TitleField.Command, NSTextField) -> Bool = { _, _ in false }
    var onRenameEnd: (NSTextField) -> Void = { _ in }
    var onRenameAppear: (NSTextField) -> Void = { _ in }
    var onTruncation: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.sm) {
                CompletionCircle(isDone: isDone, onSelectedRow: isSelected && !isEditing, action: onToggle)
                if isEditing {
                    TitleField(text: title, accessibilityLabel: "Название задачи", bordered: false,
                               onCommand: onRenameCommand, onEndEditing: onRenameEnd, onAppear: onRenameAppear,
                               focusRequest: renameRequest)
                } else {
                    RowTitle(title: title, showsHelp: false, onTruncation: onTruncation)
                        .strikethrough(isDone)
                        .foregroundStyle(titleStyle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(height: Self.height)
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

    private var titleStyle: AnyShapeStyle {
        if isSelected && !isEditing { return AnyShapeStyle(Palette.onAccent) }
        return isDone ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)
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
