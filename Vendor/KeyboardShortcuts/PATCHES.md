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
3. `Package.swift`: the platform is `.macOS(.v26)`, Barlist's own, instead of upstream's `.macOS(.v10_15)`.
   Why: SwiftPM compiles each package for its own deployment target. Both modules then emit the
   generic specialization `Clock.sleep(for:tolerance:)` for `ContinuousClock` (behind every
   `Task.sleep(for:)`) under the same weak symbol name, but the 10.15 copy has a 0x70-byte async
   context and the 26 copy a 0x80-byte one. The linker kept Barlist's function body and
   KeyboardShortcuts' async function pointer, so each `Task.sleep(for:)` in the release app wrote
   8 bytes past its task allocation and aborted with "freed pointer was not the last allocation".
   With one deployment target the copies are identical. Keep this patch when updating.

## Going back to upstream

When SwiftPM or KeyboardShortcuts finds bundles in `Contents/Resources`, point Barlist's
`Package.swift` at the GitHub URL again and delete this folder. The `build.sh` copy step can stay.
