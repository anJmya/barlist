import BarlistKit
import SwiftUI

/// The add field over the tree (S-003, S-013). Its placeholder names where
/// the task goes: «Новая задача» for «Входящие», «Добавить в Работа › Сайт»
/// when a project or a task in it is selected.
struct AddTaskField: View {
    let controller: TaskListController

    var body: some View {
        TitleField(placeholder: controller.addPlaceholder, accessibilityLabel: "Новая задача", onCommand: { command, field in
            switch command {
            case .submit:
                // An empty field: Return does nothing and shows no error.
                if controller.add(field.stringValue) { field.stringValue = "" }
                return true
            case .cancel:
                // Esc clears the field; on an empty field the next Esc closes the panel.
                if field.stringValue.isEmpty { return false }
                field.stringValue = ""
                return true
            case .down:
                if controller.selection == nil { controller.moveSelection(by: 1) } else { controller.focusList() }
                return true
            case .up:
                return false
            }
        }, onAppear: { field in
            controller.addField = field
            controller.addFieldAppeared()
        })
    }
}

/// One row of the tree, in an outline cell. Reads the controller, so it
/// redraws by itself when the row's task, selection or editing changes.
struct TreeRowContent: View {
    let controller: TaskListController
    let item: TreeItem

    var body: some View {
        content
            .padding(.leading, Space.xs)
            .padding(.trailing, Space.lg)
            .frame(maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { doubleClicked() }
            .simultaneousGesture(TapGesture().onEnded { controller.select(item) })
    }

    @ViewBuilder private var content: some View {
        let isSelected = controller.selection == item
        let isEditing = controller.editing == item
        switch item {
        case .task(let uid):
            if let task = controller.tree.task(uid) {
                TaskRow(
                    title: task.title,
                    isDone: task.completedAt != nil,
                    isSelected: isSelected,
                    isEditing: isEditing,
                    renameIsEmpty: controller.renameIsEmpty,
                    renameRequest: controller.renameRequest,
                    onToggle: { controller.toggleComplete(uid) },
                    onRenameCommand: renameCommand,
                    onRenameEnd: { _ in controller.finishRename() },
                    onRenameAppear: { field in controller.renameFieldAppeared(field) },
                    onTruncation: { controller.setTruncated(item, $0) }
                )
            }
        case .inbox, .project:
            ContainerRow(
                title: controller.title(of: item),
                isInbox: item == .inbox,
                count: controller.tree.openCount(item),
                isSelected: isSelected,
                isEditing: isEditing,
                renameIsEmpty: controller.renameIsEmpty,
                renameRequest: controller.renameRequest,
                onRenameCommand: renameCommand,
                onRenameEnd: { _ in controller.finishRename() },
                onRenameAppear: { field in controller.renameFieldAppeared(field) },
                onTruncation: { controller.setTruncated(item, $0) }
            )
        }
    }

    private func renameCommand(_ command: TitleField.Command, _ field: NSTextField) -> Bool {
        switch command {
        case .submit: controller.commitRename(field.stringValue)
        case .cancel: controller.cancelRename()
        case .up, .down: return false
        }
        return true
    }

    /// A task or project opens its title for renaming (S-005, S-015);
    /// «Входящие», which has no name to change, opens or closes.
    private func doubleClicked() {
        switch item {
        case .inbox: controller.setExpanded(item, !controller.isExpanded(item))
        default: controller.beginRename(item)
        }
    }
}

/// «Входящие» or a project: an icon, the name (cut in the middle when long)
/// and the number of open tasks inside, on the right.
struct ContainerRow: View {
    let title: String
    let isInbox: Bool
    let count: Int
    let isSelected: Bool
    let isEditing: Bool
    let renameIsEmpty: Bool
    var renameRequest = 0
    var onRenameCommand: (TitleField.Command, NSTextField) -> Bool = { _, _ in false }
    var onRenameEnd: (NSTextField) -> Void = { _ in }
    var onRenameAppear: (NSTextField) -> Void = { _ in }
    var onTruncation: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.sm) {
                Image(systemName: isInbox ? "tray" : "folder")
                    .font(.body)
                    .foregroundStyle(isSelected && !isEditing ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(Palette.accentText))
                    .frame(width: TaskRow.iconWidth)
                    .accessibilityHidden(true)
                if isEditing {
                    TitleField(text: title, accessibilityLabel: "Название проекта", bordered: false,
                               onCommand: onRenameCommand, onEndEditing: onRenameEnd, onAppear: onRenameAppear,
                               focusRequest: renameRequest)
                } else {
                    RowTitle(title: title, onTruncation: onTruncation)
                        .fontWeight(isInbox ? .semibold : .regular)
                        .foregroundStyle(isSelected ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(.primary))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if count > 0 {
                        Text(count, format: .number)
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(.secondary))
                            .accessibilityLabel(Self.countLabel(count))
                    }
                }
            }
            .frame(height: TaskRow.height)
            if isEditing && renameIsEmpty {
                Text("Введите название проекта")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.leading, TaskRow.iconWidth + Space.sm)
                    .padding(.bottom, Space.xs)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// «3 открытые задачи», with the Russian plural.
    static func countLabel(_ count: Int) -> String {
        let tens = count % 100, ones = count % 10
        if (11...14).contains(tens) { return "\(count) открытых задач" }
        switch ones {
        case 1: return "\(count) открытая задача"
        case 2...4: return "\(count) открытые задачи"
        default: return "\(count) открытых задач"
        }
    }
}
