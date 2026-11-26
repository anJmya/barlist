import BarlistKit
import SwiftUI

/// The History page (S-020): done and deleted tasks by day, newest first.
struct HistoryView: View {
    let controller: TaskListController
    private var history: HistoryController { controller.history }

    var body: some View {
        VStack(spacing: 0) {
            HistoryList(controller: controller)
                .overlay {
                    if history.rows.isEmpty {
                        ContentUnavailableView("История пуста", systemImage: "clock",
                                               description: Text("Здесь появятся выполненные и удалённые задачи"))
                            .allowsHitTesting(false)
                    }
                }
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
                                HistoryRow(entry: entry, isSelected: history.selection == entry.id)
                                    .id(entry.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture { history.select(entry.id) }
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
                RowTitle(title: History.shownPath(entry.projectPath))
                    .font(.caption)
                    .foregroundStyle(isSelected ? AnyShapeStyle(Palette.onAccent.opacity(0.8)) : AnyShapeStyle(.secondary))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.isDeleted ? "Удалена" : "Выполнена"): \(entry.title), \(History.shownPath(entry.projectPath)), \(History.time(entry.date))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var markStyle: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(Palette.onAccent) }
        return entry.isDeleted ? AnyShapeStyle(.secondary) : AnyShapeStyle(Palette.accent)
    }
}
