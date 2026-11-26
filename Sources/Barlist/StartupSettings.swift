import SwiftUI

/// Settings > Основные > «Запуск»: open Barlist at login (S-042).
struct StartupSettings: View {
    @Bindable private var loginItem = LoginItem.shared

    var body: some View {
        Section("Запуск") {
            Toggle("Открывать при входе", isOn: Binding(get: { loginItem.isOn }, set: { loginItem.set($0) }))
                .controlSize(.mini)
                // macOS does not call back when the person approves in System
                // Settings: read the status while the window is open.
                .task {
                    while !Task.isCancelled {
                        loginItem.refresh()
                        try? await Task.sleep(for: .seconds(2))
                    }
                }
            if loginItem.needsApproval {
                LabeledContent {
                    Button("Открыть Объекты входа…") { loginItem.openSystemSettings() }
                } label: {
                    Text("Включите Barlist в Системных настройках > Основные > Объекты входа и расширения.")
                        .foregroundStyle(.secondary)
                }
            }
            if let error = loginItem.error {
                Text(error)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
