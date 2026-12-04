import BarlistKit
import SwiftUI

/// The History page (S-020): done and deleted tasks by day, newest first.
struct HistoryView: View {
    let controller: TaskListController
    private var history: HistoryController { controller.history }

    var body: some View {
        VStack(spacing: 0) {
            HistorySearchField(history: history)
                .gridProbe("history-search", area: "panel", edge: nil)
                .padding(.horizontal, Space.lg)
                .padding(.top, Space.sm)
            HistoryFilterPicker(history: history)
                .frame(maxWidth: .infinity)
                .gridProbe("history-filter", area: "panel", edge: nil)
                .padding(.horizontal, Space.lg)
                .padding(.top, Space.sm)
            HistoryList(controller: controller)
                .overlay {
                    if history.rows.isEmpty {
                        let empty = history.emptyState
                        ContentUnavailableView(empty.title, systemImage: empty.symbol,
                                               description: empty.text.map { Text($0) })
                            .allowsHitTesting(false)
                    }
                }
        }
    }
}

/// «Все / Выполненные / Удалённые» (S-021).
private struct HistoryFilterPicker: View {
    @Bindable var history: HistoryController

    var body: some View {
        Picker("Фильтр Истории", selection: $history.filter) {
            ForEach(HistoryFilter.allCases) { filter in
                Text(filter.title).tag(filter).help(Self.help(filter))
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        .accessibilityLabel("Фильтр Истории")
    }

    static func help(_ filter: HistoryFilter) -> String {
        switch filter {
        case .all: "Показать всё"
        case .completed: "Показать только выполненные"
        case .deleted: "Показать только удалённые"
        }
    }
}

/// The lines under day headers. A plain scroll view: the panel sends
/// keys to `HistoryController`, so the list never takes focus.
private struct HistoryList: View {
    let controller: TaskListController
    private var history: HistoryController { controller.history }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(history.days) { day in
                        Section {
                            ForEach(day.entries) { entry in
                                HistoryRow(entry: entry, isSelected: history.selection == entry.id,
                                           onRestore: { controller.restore(entry) })
                                    .id(entry.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture { history.select(entry.id) }
                                    .contextMenu {
                                        Button("Восстановить") { controller.restore(entry) }
                                    }
                            }
                        } header: {
                            HistoryDayHeader(title: day.title)
                        }
                    }
                }
                .padding(.bottom, Space.sm)
            }
            .onChange(of: history.scrollRequest) {
                guard let id = history.selection else { return }
                proxy.scrollTo(id)
            }
        }
        .accessibilityLabel("История")
    }
}

/// «Сегодня», «Вчера» or a date.
private struct HistoryDayHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.lg)
            .padding(.top, Space.sm)
            .padding(.bottom, Space.xs)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One line: the mark (a filled circle for done, a trash can for deleted),
/// the title, the project path in grey and the time.
struct HistoryRow: View {
    static let height: CGFloat = 40

    let entry: HistoryEntry
    let isSelected: Bool
    var onRestore: () -> Void = {}
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: entry.isDeleted ? "trash" : "checkmark.circle.fill")
                .font(.body)
                .foregroundStyle(markStyle)
                .frame(width: TaskRow.iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                RowTitle(title: entry.title)
                    .foregroundStyle(isSelected ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(.primary))
                HStack(spacing: Space.xs) {
                    RowTitle(title: History.shownPath(entry.projectPath))
                    // S-061: the due date it had, grey, never red: the task is out of the list.
                    if let due {
                        Text("· \(due.inSentence)")
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .font(.caption)
                .foregroundStyle(isSelected ? AnyShapeStyle(Palette.onAccent.opacity(0.8)) : AnyShapeStyle(.secondary))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isHovered {
                // S-022: the row's one action, under the mouse; also ⌘R and the menus.
                Button("Восстановить", action: onRestore)
                    .controlSize(.small)
                    .help("Вернуть задачу в её проект (⌘R)")
            }
            Text(History.time(entry.date))
                .font(.caption.monospacedDigit())
                .foregroundStyle(isSelected ? AnyShapeStyle(Palette.onAccent.opacity(0.8)) : AnyShapeStyle(.secondary))
        }
        .padding(.horizontal, Space.sm)
        .frame(height: Self.height)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.accent)
            }
        }
        .padding(.horizontal, Space.sm)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityAction(named: "Восстановить", onRestore)
        .accessibilityLabel("\(entry.isDeleted ? "Удалена" : "Выполнена"): \(entry.title), \(History.shownPath(entry.projectPath)), \(due.map { "\($0.spoken), " } ?? "")\(History.time(entry.date))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var due: DueLabel? {
        entry.dueDate.map { DueLabel(due: $0, today: .now) }
    }

    private var markStyle: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(Palette.onAccent) }
        return entry.isDeleted ? AnyShapeStyle(.secondary) : AnyShapeStyle(Palette.accent)
    }
}
