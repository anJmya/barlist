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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.sm) {
                CompletionCircle(isDone: isDone, onSelectedRow: isSelected && !isEditing, action: onToggle)
                if isEditing {
                    TitleField(text: title, accessibilityLabel: "Название задачи", bordered: false,
                               onCommand: onRenameCommand, onEndEditing: onRenameEnd, onAppear: onRenameAppear,
                               focusRequest: renameRequest)
                } else {
                    Text(title)
                        .strikethrough(isDone)
                        .foregroundStyle(titleStyle)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(title)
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
        .help("Выполнить задачу (Space)")
        .accessibilityLabel("Выполнить")
        .accessibilityValue(isDone ? "выполнена" : "не выполнена")
    }

    private var color: AnyShapeStyle {
        if onSelectedRow { return AnyShapeStyle(Palette.onAccent) }
        return isDone ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.secondary)
    }
}
