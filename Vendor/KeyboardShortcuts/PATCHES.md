# KeyboardShortcuts, vendored

Upstream: https://github.com/sindresorhus/KeyboardShortcuts, tag 3.1.0. MIT, see `license`.
Copied: `Sources/`, `Package.swift`, `license`, `readme.md`. Left out: `Tests/`, `Example/`, images.

## Changes

1. `Sources/KeyboardShortcuts/Utilities.swift`: `String.localized` reads its strings from
   `Bundle.keyboardShortcutsResources` instead of `Bundle.module`. The new bundle is
   `Contents/Resources/KeyboardShortcuts_KeyboardShortcuts.bundle` in the running app. It falls
   back to `Bundle.module` only when that bundle is missing.
   Why: SwiftPM's generated `Bundle.module` looks only at the .app's root and at the absolute
   build folder. codesign refuses a bundle at the .app's root ("unsealed contents present in the
   bundle root"), and the sandbox cannot read the build folder. So the Recorder's first localized
   string would call `fatalError`. Barlist's `build.sh` copies the bundle into `Contents/Resources`.
2. `Package.swift`: removed the `KeyboardShortcutsTests` test target, because `Tests/` is not copied.

## Going back to upstream

When SwiftPM or KeyboardShortcuts finds bundles in `Contents/Resources`, point Barlist's
`Package.swift` at the GitHub URL again and delete this folder. The `build.sh` copy step can stay.
