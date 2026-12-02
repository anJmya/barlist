import AppKit
import SwiftUI

/// One line over the footer when the global shortcut opened the panel while
/// macOS hides the Barlist icon (S-030): «Значок Barlist скрыт» and
/// «Настройки строки меню…». It goes away once the icon is back, or with ✕.
struct IconHiddenHint: View {
    @Environment(PanelState.self) private var state

    var body: some View {
        HStack(spacing: Space.sm) {
            Text("Значок Barlist скрыт.")
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Button("Настройки строки меню…") { MenuBarSettings.open() }
                .buttonStyle(.link)
                .lineLimit(1)
                .help("Открыть Системные настройки > Строка меню, где можно вернуть значок")
            Spacer(minLength: 0)
            Button {
                state.dismissIconHiddenHint()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Скрыть подсказку")
            .accessibilityLabel("Скрыть подсказку")
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .gridProbe("icon-hidden-hint", area: "panel", edge: nil)
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Значок Barlist скрыт в строке меню")
    }
}

/// System Settings > Menu Bar («Строка меню»), where macOS lists the items
/// it may show under «Разрешить в строке меню». On macOS 26 that pane is the
/// Control Center settings extension; checked by opening the URL.
enum MenuBarSettings {
    static let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!
    static let fallback = URL(string: "x-apple.systempreferences:")!

    static func open() {
        if !NSWorkspace.shared.open(url) { NSWorkspace.shared.open(fallback) }
    }
}
