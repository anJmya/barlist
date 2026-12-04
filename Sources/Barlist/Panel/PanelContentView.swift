import BarlistKit
import SwiftData
import SwiftUI

/// What the panel shows: the «Задачи / История» switcher (S-020), then
/// «Новая задача» and the tree of «Входящие» and projects with their open
/// tasks (S-010), or the History page; and the footer with the "…" menu.
struct PanelContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @Environment(PanelState.self) private var panelState
    let controller: TaskListController

    var body: some View {
        Group {
            if model.loadError != nil {
                LoadErrorView()
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    if controller.showsShortcuts {
                        // S-033: read-only, in place of the page.
                        ShortcutsView(controller: controller)
                    } else {
                        PageSwitcher(controller: controller)
                            .frame(maxWidth: .infinity)
                            .gridProbe("page-switcher", area: "panel", edge: nil)
                            .padding(.horizontal, Space.lg)
                            .padding(.top, Space.md)
                        switch controller.page {
                        case .tasks: tasksPage
                        case .history: HistoryView(controller: controller)
                        }
                    }
                    if panelState.showsIconHiddenHint {
                        Divider()
                        IconHiddenHint()  // S-030: the icon is hidden in the menu bar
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
            controller.openSettings = { [openSettings] in SettingsWindow.open(openSettings) }
        }
    }
}

extension PanelContentView {
    /// «Задачи»: «Новая задача» over the tree.
    @ViewBuilder fileprivate var tasksPage: some View {
        Group {
            // S-032: «Поиск в задачах» in the same place, so nothing below moves.
            if controller.isSearching {
                TaskSearchField(controller: controller)
                    .gridProbe("task-search", area: "panel", edge: nil)
            } else {
                AddTaskField(controller: controller)
                    .gridProbe("new-task", area: "panel", edge: nil)
            }
        }
        .padding(.horizontal, Space.lg)
        .padding(.top, Space.sm)
        .padding(.bottom, Space.sm)
        TaskTreeView(controller: controller)
            .overlay {
                if controller.isFiltering && controller.visible.isEmpty {
                    ContentUnavailableView("Ничего не найдено", systemImage: "magnifyingglass",
                                           description: Text("Нет задач по запросу «\(controller.searchQuery.trimmingCharacters(in: .whitespaces))»"))
                        .allowsHitTesting(false)
                } else if let notice = controller.notice {
                    // S-062: «Номер скопирован», for a moment, under the rows.
                    VStack {
                        Spacer()
                        Label(notice, systemImage: "checkmark.circle.fill")
                            .font(.callout)
                            .padding(.horizontal, Space.md)
                            .padding(.vertical, Space.xs)
                            .background(.regularMaterial, in: Capsule())
                            .padding(.bottom, Space.sm)
                            .transition(.opacity)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                } else if controller.isEmpty {
                    ContentUnavailableView("Задач нет", systemImage: "checkmark.circle",
                                           description: Text("Напишите задачу в поле выше и нажмите Return"))
                        .padding(.top, TaskRow.height)
                        .allowsHitTesting(false)
                }
            }
    }
}

/// «Задачи / История» (S-020), a system segmented control; ⌘1 and ⌘2 do the same.
struct PageSwitcher: View {
    let controller: TaskListController

    var body: some View {
        Picker("Страница", selection: Binding(get: { controller.page }, set: { controller.show($0) })) {
            ForEach(PanelPage.allCases) { page in
                Text(page.title).tag(page).help(page.help)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .accessibilityLabel("Задачи / История")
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
