# Barlist

A native macOS menu-bar-only app (LSUIElement: no Dock icon, no main window)
in SwiftUI and AppKit. A status item opens a non-activating NSPanel. Local
SwiftData database, no server. Sandboxed (`Barlist.entitlements`), signed ad hoc.
Product decisions: `docs/BRIEF.md`; backlog: `docs/STORIES.md`; words: `docs/GLOSSARY.md`.

## Layout

- `Sources/Barlist/` the app. `App.swift` has the app delegate, the database location, and Settings.
- `Sources/Barlist/Panel/` the status item (`StatusItemController`), the panel window (`BarlistPanel`),
  who opens it and where (`PanelController`, the seam for the global shortcut), and its SwiftUI content.
  Never MenuBarExtra or NSPopover (BRIEF, Architecture decisions).
- `Sources/BarlistKit/` the SwiftData models and data logic, with no SwiftUI. Tests in `Tests/BarlistKitTests/`.
- `Package.swift` a Swift package. There is no Xcode project.
- `Vendor/KeyboardShortcuts/` KeyboardShortcuts 3.1.0 (global shortcut and its recorder), vendored with patches listed in its `PATCHES.md`: its strings load from `Contents/Resources`, and it builds for macOS 26 like the app (a lower target there makes the release build crash in `Task.sleep`). Keep both patches when updating. `build.sh` copies SwiftPM's `*.bundle` folders into `Contents/Resources`.
- `build.sh` builds, signs, and installs `~/Applications/Barlist.app`.
- `Info.plist.in` declares Russian (`ru`) as the app's only language, so system strings and KeyboardShortcuts' recorder are Russian too.
- `Icon/AppIcon.icon` the app icon, an Icon Composer file (JSON plus SVG layers). `build.sh` compiles it with `tools/make_icon.sh`; `tools/icon_review.sh` renders every look into one PNG.
- `docs/` the brief, the screen index, and the user stories, when they exist.

## Build and check

- Build and install: `./build.sh`. Add `--open` to restart the app with the new build. The build shows warnings; fix them.
- Unit tests: `swift test --scratch-path ~/Library/Developer/Barlist/test-build`.
- Self-test (the app's real functions on a test store): `tools/selftest.sh`. Exit 0 when every check passes. Add a check for every story with logic in `SelfTest.swift`.
  It drives the real panel and takes the keyboard, so while working on a story run only its checks: `tools/selftest.sh S-050` (several ids allowed; or `SELFTEST_ONLY="S-050,S-053"`). Each check group in `SelfTest.runIfRequested` is keyed by its story ids (`runs("S-050")`); a new group needs its ids there. Checks are reported only for the named stories (undo checks, S-007, go with their group). The last line gives the run time. Wait with `waitUntil { condition }`, not fixed sleeps, except for the app's own timers.
- After every UI change, take snapshots with sample data and look at them: `tools/snap.sh`.
  It writes `/tmp/Barlist-shots/<page>-light.png` and `-dark.png` for every page in `Snapshot.pages`
  (`panel-tasks`, `panel-tasks-empty`, `panel-tasks-deep`, `panel-tasks-search`, `panel-tasks-done`, `panel-tasks-due`, `panel-edit`, `panel-edit-project`, `panel-tasks-long`, `panel-edit-long`, `panel-footer-menu`, `panel-menu`, `panel-menu-task`, `panel-shortcuts`, `panel-icon-hidden`, `status-item`, the History pages in `SnapshotHistory.swift`: `panel-history`, `panel-history-search`, `panel-history-clear`, and the Settings window pages in `SettingsSnapshot.swift`: `settings`, `settings-login-approval`, `settings-done-never`), plus `status-item-menubar.png` (the real menu bar, captured by the script), then quits.
  `APP_SNAPSHOT_PAGES=panel-tasks tools/snap.sh` limits the pages. Page names come from "Screens:" in `docs/STORIES.md`.
- The sandbox keeps the app out of /tmp. Test stores and raw shots live in
  `~/Library/Containers/com.anton.barlist/Data/tmp/`; the scripts pass those paths and copy the PNGs to /tmp.
- Snapshots, seed data, and the self-test refuse to run without `APP_STORE`.
- The self-test and the snapshots use the app's real UserDefaults: the S-041 checks change the global shortcut and put it back; the S-043 checks change «Уходят из списка» and put it back (snapshots keep it at «Через 2 секунды» in memory). The login item is only simulated.
- Never test against the real database in `~/Library/Containers/com.anton.barlist/Data/Library/Application Support/Barlist/`.
- Then check the grid: `tools/grid-lint.sh` and `swift tools/check-layout.swift /tmp/Barlist-shots/*-layout.json`. Both print PASS.
- A change is done when the build has no errors, the grid checks pass, and you looked at the light and dark snapshots.

## Design rules

- Use Apple's controls and system styles. Only the accent color is custom: `UI/Theme.swift` (`ThemeStore.defaultID`). People change it, and light or dark mode, in Settings > Appearance.
- Views use `.tint`, `Palette.accent`, `Palette.accentText` (accent-colored text), and `Palette.onAccent` (text on an accent fill). Never hard-code colors, radii, or durations in views.
- Compare accents: add `APP_ACCENT=<id>` to the snapshot command.
- Spacing comes from `Space` in `UI/Grid.swift`, on a 4 pt grid. Mark custom pages and cards with `.gridArea` and `.gridProbe`.
- Windows open calm: `.noInitialFocus()` on every window and sheet (no focus ring or selected text on open), `.fitsContent()` on sheets and Settings tabs (no scroll bar with nothing to scroll). System scroll bars. Both in `UI/WindowBehavior.swift`.
- Settings: one tab per topic in `SettingsView.swift`, one grouped Form per tab. Add a case to `SettingsTab` for a new tab.
- Window chrome (title bar, toolbar, sidebar, menus, sheets) stays system. Buttons use system styles, like `.borderedProminent`.
- Colors: `.primary`, `.secondary`, `.tint`, and system colors. Never fixed grays or white for text.
- Every action has a keyboard shortcut and a place in the panel's "…" menu (S-008); the app has no menu bar of its own.
- `Label` for icon and text pairs. SF Symbols for icons.
- `ContentUnavailableView` for empty states.
- Liquid Glass belongs to floating controls only, never to content.

## Skills

The bama plugin has a skill for each step: `mac-design` (design rules),
`design-system` (accent and tokens), `layout-grid`, `ux-design`,
`swift-swiftui`, `os-integrations`, `performance`, `build-and-verify`,
`test-mac-app`, `app-icon`, `user-stories`, and `improve-loop`. Use them.

## Git

- Commit after each working change, with a message that says what the user can now do.
- One commit per story, always (the user asked for this). The message names the story id (S-0xx) and holds that story's code, tests, self-test steps, snapshots and STORIES.md status. Do not group stories, even when they share files: finish and commit one story before starting the next.
