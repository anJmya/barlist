import BarlistKit
import SwiftData
import SwiftUI

/// What the panel shows: «Новая задача», the open tasks of «Входящие», and
/// the footer with the "…" menu. The tree (S-010) replaces the list later.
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
                    Text("Входящие")
                        .font(.headline)
                        .gridProbe("title", area: "panel")
                        .padding(.horizontal, Space.lg)
                        .padding(.vertical, Space.sm)
                    InboxListView(controller: controller)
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
