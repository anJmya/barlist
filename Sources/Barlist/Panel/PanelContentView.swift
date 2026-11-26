import SwiftUI

/// What the panel shows. For now the «Входящие» header and an empty list;
/// the add field (S-003) and the tree (S-010) come next.
struct PanelContentView: View {
    @Environment(PanelState.self) private var panel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Входящие")
                .font(.headline)
                .gridProbe("title", area: "panel")
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.md)
            Divider()
            ContentUnavailableView("Задач нет", systemImage: "checkmark.circle")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: BarlistPanel.width, height: BarlistPanel.height)
        .gridArea("panel", inset: Space.lg)
    }
}
