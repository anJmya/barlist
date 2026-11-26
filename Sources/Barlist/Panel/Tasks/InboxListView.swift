import BarlistKit
import SwiftUI

/// «Новая задача» over the open tasks of «Входящие». A plain stack of
/// `TaskRow`s driven by `TaskListController`, not a SwiftUI List, so the
/// NSOutlineView tree (S-010) can take its place with the same rows and actions.
struct AddTaskField: View {
    let controller: TaskListController

    var body: some View {
        TitleField(placeholder: "Новая задача", accessibilityLabel: "Новая задача", onCommand: { command, field in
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
                controller.moveSelection(by: 1)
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

struct InboxListView: View {
    let controller: TaskListController

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(controller.rows, id: \.uid) { task in
                        row(task)
                            .id(task.uid)
                    }
                }
                .padding(.horizontal, Space.sm)
                .padding(.bottom, Space.sm)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: controller.selection) { _, uid in
                guard let uid else { return }
                proxy.scrollTo(uid)
            }
        }
        .overlay {
            if controller.rows.isEmpty {
                ContentUnavailableView("Задач нет", systemImage: "checkmark.circle",
                                       description: Text("Напишите задачу в поле выше и нажмите Return"))
            }
        }
        .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : Motion.rowChange, value: controller.rows.map(\.uid))
    }

    private func row(_ task: TaskItem) -> some View {
        let uid = task.uid
        return TaskRow(
            title: task.title,
            isDone: task.completedAt != nil,
            isSelected: controller.selection == uid,
            isEditing: controller.editing == uid,
            renameIsEmpty: controller.renameIsEmpty,
            renameRequest: controller.renameRequest,
            onToggle: { controller.toggleComplete(uid) },
            onRenameCommand: { command, field in
                switch command {
                case .submit: controller.commitRename(field.stringValue)
                case .cancel: controller.cancelRename()
                case .up, .down: return false
                }
                return true
            },
            onRenameEnd: { _ in controller.finishRename() },
            onRenameAppear: { field in controller.renameFieldAppeared(field) }
        )
        .transition(.opacity)
        .onTapGesture(count: 2) { controller.beginRename(uid) }
        .simultaneousGesture(TapGesture().onEnded { controller.select(uid) })
    }
}
