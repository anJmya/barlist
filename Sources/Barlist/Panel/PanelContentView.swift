import BarlistKit
import SwiftData
import SwiftUI

/// What the panel shows: «Новая задача», the tree of «Входящие» and
/// projects with their open tasks (S-010), and the footer with the "…" menu.
struct PanelContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    let controller: TaskListController

    var body: some View {
        Group {
            if model.loadError != nil {
                LoadErrorView()
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    AddTaskField(controller: controller)
                        .gridProbe("new-task", area: "panel", edge: nil)
                        .padding(.horizontal, Space.lg)
                        .padding(.top, Space.md)
                        .padding(.bottom, Space.sm)
                    TaskTreeView(controller: controller)
                        .overlay {
                            if controller.isEmpty {
                                ContentUnavailableView("Задач нет", systemImage: "checkmark.circle",
                                                       description: Text("Напишите задачу в поле выше и нажмите Return"))
                                    .padding(.top, TaskRow.height)
                                    .allowsHitTesting(false)
                            }
                        }
                    Divider()
                    HStack {
                        Spacer()
                        FooterMenuButton(controller: controller)
                            .frame(width: Space.section - Space.xs, height: Space.section - Space.xs)
                    }
                    .padding(.horizontal, Space.sm)
                    .padding(.vertical, Space.xs)
                }
            }
        }
        .frame(width: BarlistPanel.width, height: BarlistPanel.height)
        .gridArea("panel", inset: Space.lg)
        .onAppear {
            controller.openSettings = { [openSettings] in
                NSApp.activate()
                openSettings()
            }
        }
    }
}

/// S-001 States: the database did not open.
private struct LoadErrorView: View {
    var body: some View {
        ContentUnavailableView {
            Label("Не удалось загрузить задачи", systemImage: "exclamationmark.triangle")
        } description: {
            Text("Не удалось загрузить задачи. Перезапустите Barlist.")
        } actions: {
            Button("Завершить Barlist") { NSApp.terminate(nil) }
        }
    }
}
