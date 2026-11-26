import Foundation
import SwiftUI

/// When a done task leaves the list (S-043).
enum CompletedTaskMode: String, CaseIterable, Identifiable {
    case immediately, afterDelay, never

    var id: String { rawValue }

    var title: String {
        switch self {
        case .immediately: "Сразу"
        case .afterDelay: "Через 2 секунды"
        case .never: "Никогда (вниз списка)"
        }
    }
}

/// The S-043 setting and, for «Никогда», the date from which done tasks stay
/// in the list (`TaskStore.keepsDoneSince`). Both live in UserDefaults. Test
/// and snapshot stores keep the date in memory; snapshots also keep the mode
/// at its default, so every Mac takes the same pictures. The self-test
/// changes the real mode and puts it back, as it does with the shortcut.
@Observable
final class CompletedTasks {
    static let shared = CompletedTasks()
    static let modeKey = "tasks.completedLeave"
    static let sinceKey = "tasks.doneKeptSince"

    var mode: CompletedTaskMode {
        didSet {
            guard mode != oldValue else { return }
            if !Self.isSnapshot { UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey) }
            onChange?()
        }
    }

    /// Set by the Tasks page (TaskListController) to follow the setting.
    @ObservationIgnored var onChange: (() -> Void)?

    /// Since when done tasks stay in the list; nil unless the mode is «Никогда».
    @ObservationIgnored var keptSince: Date? {
        didSet {
            guard !Store.isOverridden else { return }
            if let keptSince { UserDefaults.standard.set(keptSince, forKey: Self.sinceKey) } else {
                UserDefaults.standard.removeObject(forKey: Self.sinceKey)
            }
        }
    }

    private static var isSnapshot: Bool { !(ProcessInfo.processInfo.environment["APP_SNAPSHOT"] ?? "").isEmpty }

    private init() {
        mode = Self.isSnapshot ? .afterDelay
            : CompletedTaskMode(rawValue: UserDefaults.standard.string(forKey: Self.modeKey) ?? "") ?? .afterDelay
        keptSince = Store.isOverridden ? nil : UserDefaults.standard.object(forKey: Self.sinceKey) as? Date
    }
}

/// Settings > Основные > «Выполненные задачи» (S-043).
struct CompletedTasksSettings: View {
    @Bindable private var setting = CompletedTasks.shared

    var body: some View {
        Section {
            Picker("Уходят из списка", selection: $setting.mode) {
                ForEach(CompletedTaskMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
        } header: {
            Text("Выполненные задачи")
        } footer: {
            if setting.mode == .never {
                Text("Выполненные остаются внизу проекта, пока вы не выберете «Убрать выполненные» в меню «…» (⌘K).")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
