import AppKit
import BarlistKit
import SwiftData
import SwiftUI

// Barlist lives only in the menu bar (LSUIElement): no Dock icon, no main window.
//   Barlist                      the app
//   APP_STORE=<file> Barlist     use another database (tests, experiments)
//   APP_SNAPSHOT=<dir> Barlist   save PNGs of the panel and the status item in light and dark, then quit
//   APP_SEED=1 Barlist           fill an empty test store with sample tasks (tools/snap.sh)
//   Barlist --selftest           run the self-test on a test store and quit with 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> Barlist      run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 Barlist           draw the grid and the layout probes over the panel
// The app is sandboxed, so test stores and snapshots live in its container's
// tmp folder (tools/*.sh pass the path); /tmp is out of reach.

@main
struct BarlistApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // The only scene. It opens from the panel later (S-040), never on launch.
        Settings {
            SettingsView()
                .environment(delegate.model)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    /// The actions on tasks and their undo stack. Lives as long as the app,
    /// so ⌘Z still works after the panel closes and opens again (S-007).
    private(set) lazy var tasks = TaskListController(
        store: TaskStore(context: (model.container ?? Store.emptyContainer).mainContext))
    private(set) var panel: PanelController!
    private(set) var statusItem: StatusItemController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Info.plist says LSUIElement; a binary started from a terminal still needs telling.
        NSApp.setActivationPolicy(.accessory)
        SeedData.insertIfRequested(into: model)
        let content = PanelContentView(controller: tasks)
            .environment(model)
            .modelContainer(model.container ?? Store.emptyContainer)
            .themed()
            .overlay { if GridOverlay.enabled { GridOverlay() } }
        panel = PanelController(content: content)
        statusItem = StatusItemController(panel: panel)
        GlobalShortcut.start { [statusItem] in statusItem?.shortcutPressed() }  // S-030
        panel.panel.listKeyHandler = { [tasks] in tasks.handleListKey($0) }
        panel.panel.keyEquivalentHandler = { [tasks] in tasks.handleKeyEquivalent($0) }
        panel.onContentVisibilityChange = { [tasks] open in
            if open { tasks.panelDidOpen() } else { tasks.panelDidClose() }
        }

        SelfTest.runIfRequested(delegate: self)
        Snapshot.runIfRequested(delegate: self)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}

/// App-wide state that the panel and Settings share.
@Observable
final class AppModel {
    /// nil when the database failed to open; the panel then says so (S-001 States).
    let container: ModelContainer?
    let loadError: String?

    init() {
        switch Store.makeContainer() {
        case .success(let container): (self.container, loadError) = (container, nil)
        case .failure(let error): (container, loadError) = (nil, "\(error)")
        }
    }

    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }
}

/// Where the data lives: ~/Library/Application Support/Barlist/Barlist.store
/// (inside the sandbox container).
enum Store {
    /// True when APP_STORE points somewhere else (tests, snapshots, seed data).
    static var isOverridden: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }

    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        let dir = URL.applicationSupportDirectory.appending(path: "Barlist", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "Barlist.store")
    }

    static func makeContainer() -> Result<ModelContainer, Error> {
        Result { try BarlistSchema.container(url: url) }
    }

    /// An in-memory stand-in so the panel can still show its error state.
    static let emptyContainer: ModelContainer = {
        do { return try BarlistSchema.container() } catch { fatalError("In-memory store failed: \(error)") }
    }()
}
