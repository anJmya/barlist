import SwiftUI

/// The Settings window (Command-Comma, «Настройки…» in the panel's "…"
/// menu; `SettingsWindow` brings it in front of other apps, S-040). One tab
/// per topic, at most about six. Each tab is a grouped Form that sizes to its content, so the
/// window grows to fit and shows no scroll bar it does not need.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
        .reportsSettingsWindow()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .appearance: AppearanceSettings()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, appearance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "Основные"
        case .appearance: "Оформление"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        }
    }
}

/// Settings > Основные: everything Barlist has to set, on one screen (S-040).
struct GeneralSettings: View {
    var body: some View {
        ShortcutSettings()
        StartupSettings()
        CompletedTasksSettings()
        Section {
            AboutRow()
        }
    }
}

/// The app's icon, name and version, at the foot of «Основные» (S-052):
/// the one place inside Barlist where its icon shows.
struct AboutRow: View {
    static let iconSize = Space.section

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        LabeledContent {
            Text("Версия \(version)")
                .foregroundStyle(.secondary)
        } label: {
            Label {
                Text("Barlist")
            } icon: {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: Self.iconSize, height: Self.iconSize)
                    .accessibilityHidden(true)
            }
            .labelStyle(.titleAndIcon)
        }
    }
}
