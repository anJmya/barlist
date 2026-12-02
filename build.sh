#!/bin/zsh
# Builds Barlist and installs it to ~/Applications/Barlist.app.
# Build products live in ~/Library/Developer/Barlist, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: ./build.sh            release build, install
#        ./build.sh --debug    debug build, install
#        ./build.sh --open     install, then quit the running copy and open the new one
set -euo pipefail
here=${0:A:h}
name="Barlist"
scratch="$HOME/Library/Developer/$name/build"
config=release
[[ " $* " == *" --debug "* ]] && config=debug

# Sign with your Apple Development certificate when you have one (Xcode >
# Settings > Accounts). Otherwise sign ad hoc, which is fine for your own Mac.
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
[[ -n "$identity" ]] || identity=-

swift build -c $config --package-path "$here" --scratch-path "$scratch" 2>&1 | grep -E "error|warning|Build complete" | grep -v "^\[" || true
bin="$scratch/$config/$name"
[[ -x "$bin" ]] || { echo "build failed"; exit 1; }
# swift build can report success while an edited file failed to compile. Catch that.
stale=$(find "$here/Sources" -name '*.swift' -newer "$bin" | head -1)
if [[ -n "$stale" ]]; then
  # The linker skips rewriting the binary when its output would be identical, so an
  # older binary is not proof of a failure. Build again and trust only real errors.
  errors=$(swift build -c $config --package-path "$here" --scratch-path "$scratch" 2>&1 | grep -E "error:" | head -20 || true)
  if [[ -n "$errors" ]]; then
    echo "build failed: binary is older than $stale"
    echo "$errors"
    exit 1
  fi
  touch "$bin"
fi

app="$HOME/Applications/$name.app"
mkdir -p "$HOME/Applications"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
sed -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" "$here/Info.plist.in" > "$app/Contents/Info.plist"
# SwiftPM resource bundles (KeyboardShortcuts' strings) go to Contents/Resources.
# The vendored KeyboardShortcuts looks for its bundle there (Vendor/KeyboardShortcuts/PATCHES.md);
# without it the shortcut recorder in Settings would crash.
for bundle in "$scratch/$config"/*.bundle(N); do
  cp -R "$bundle" "$app/Contents/Resources/"
done
# Copies of read-only package files stay read-only; xattr -cr below needs to write them.
chmod -R u+w "$app/Contents/Resources"
[[ -d "$app/Contents/Resources/KeyboardShortcuts_KeyboardShortcuts.bundle" ]] || { echo "build failed: KeyboardShortcuts_KeyboardShortcuts.bundle is missing"; exit 1; }
# The icon: Icon/AppIcon.icon -> Resources/Assets.car + AppIcon.icns, rebuilt when it changed.
if [[ -d "$here/Icon/AppIcon.icon" ]]; then
  car="$here/Resources/Assets.car"
  if [[ ! -f "$car" || -n "$(find "$here/Icon/AppIcon.icon" -newer "$car" | head -1)" ]]; then
    "$here/tools/make_icon.sh"
  fi
  cp -X "$car" "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
fi
xattr -cr "$app"
codesign --force --sign "$identity" --entitlements "$here/$name.entitlements" "$app" 2>&1 | grep -v "replacing existing signature" || true
echo "installed $app (signed: ${identity})"

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
