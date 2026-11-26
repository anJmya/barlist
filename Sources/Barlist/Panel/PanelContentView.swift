import BarlistKit
import SwiftData
import SwiftUI

/// What the panel shows. For now the «Входящие» header and its open tasks;
/// the add field (S-003), completing (S-004) and the tree (S-010) come next.
struct PanelContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.loadError != nil {
                LoadErrorView()
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Входящие")
                        .font(.headline)
                        .gridProbe("title", area: "panel")
                        .padding(.horizontal, Space.lg)
                        .padding(.vertical, Space.md)
                    Divider()
                    InboxList()
                }
            }
        }
        .frame(width: BarlistPanel.width, height: BarlistPanel.height)
        .gridArea("panel", inset: Space.lg)
    }
}

/// Open tasks in «Входящие», in `sortIndex` order.
private struct InboxList: View {
    @Query(filter: #Predicate<TaskItem> { $0.project == nil }, sort: Queries.taskOrder)
    private var tasks: [TaskItem]

    private var open: [TaskItem] { tasks.filter(\.isOpen) }

    var body: some View {
        List(open) { task in
            // A plain row until S-004 makes the circle a button.
            HStack(spacing: Space.sm) {
                Image(systemName: "circle")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(task.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(task.title)
            }
        }
        .scrollContentBackground(.hidden)
        .overlay {
            if open.isEmpty {
                ContentUnavailableView("Задач нет", systemImage: "checkmark.circle")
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
